// Launcher: the settings screen shown before the game starts (front_ios.m dm_show_launcher). Its settings come from the app's dm/launcher.json, which build_ipa.sh writes for this game
// from dm/games/settings.tsv (dm/games/settings.py): each sets an environment variable the host reads when the game starts. A variable an env file set (Documents/env.txt, the bundle's
// dm/env.txt; main.m lists them in DM_ENV_FILE_KEYS) is shown but kept. The choices are kept in UserDefaults. DM_LAUNCHER=0 in Documents/env.txt starts the game at once, as an app
// without launcher.json does.
//
// Game files: the App's own Documents is the scan root, searched at every depth by the shared module (dm/apple/ResourceDiscovery.swift, the same code the Mac launcher runs). The
// player drops the files in through the Files app - no picker, no copy - and the launcher shows what was identified and checks it against this App's prepared modules before Play.
import SwiftUI
import UIKit
import os
import Combine

private let defaults = UserDefaults.standard

/// The title this App was packed for: main.m sets it from the game profile (DM_GAME_ID) during
/// boot; Info.plist's NXTitleID is the fallback, as on the Mac.
private var titleID: UInt64 {
    if let text = ProcessInfo.processInfo.environment["DM_TITLE_ID"], let value = UInt64(text, radix: 16) { return value }
    return UInt64(Bundle.main.object(forInfoDictionaryKey: "NXTitleID") as? String ?? "", radix: 16) ?? 0
}

private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

/// Scan, verify and hand the result to the host. Everything expensive runs off the main thread.
private final class ResourceScan: ObservableObject {
    @Published var busy = false
    @Published var message = "Looking for this game's files…"
    @Published var report: DiscoveryReport?
    @Published var chosen: ResourceCombination?
    @Published var checked = false
    private var revision = 0
    private var modules: [ModuleBuild] { ResourceDiscovery.preparedBuilds(bundle: .main) }
    var ready: Bool { checked && chosen != nil }
    var external: Bool { ProcessInfo.processInfo.environment["DM_RESOURCE_BACKEND"] == "nsp" }

    /// `note` replaces the report's own message (used after Play finds a changed file).
    func rescan(note: String? = nil) {
        revision += 1; let token = revision
        busy = true; checked = false; chosen = nil; report = nil; message = note ?? "Looking for this game's files…"
        let root = documents, title = titleID, modules = self.modules
        DispatchQueue.global(qos: .userInitiated).async {
            let report = ResourceDiscovery.scan(root: root, titleID: title, modules: modules)
            DispatchQueue.main.async {
                guard token == self.revision else { return }
                self.busy = false
                self.report = report
                self.message = note ?? report.message
                guard report.ready else { self.chosen = nil; return }
                report.applyEnvironment()
                report.excludeResourcesFromBackup()
                self.chosen = report.selection
                self.checked = true
            }
        }
    }

    /// A conflict, or an update this App cannot use: the player decides here.
    func choose(_ combination: ResourceCombination) {
        chosen = combination
        checked = true
        report = report?.selecting(combination)
        _ = report?.applyEnvironment()
        message = "Using " + combination.summary + "."
        fputs("launcher: using \(combination.summary)\n", stderr)
    }

    /// Read the selection once more before the game mounts: a file that changed or a
    /// drive that went away is reported here, not inside the game.
    func verify(_ play: @escaping () -> Void) {
        guard let chosen, let report else { return }
        busy = true; message = "Checking the selected files…"
        let modules = self.modules, title = report.titleID
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = ResourceDiscovery.verify(base: chosen.base, update: chosen.update,
                                                   keys: chosen.keys, titleID: title, modules: modules)
                ?? ResourceDiscovery.verifyAddons(chosen, titleID: title)
            DispatchQueue.main.async {
                self.busy = false
                if let problem { self.checked = false; self.message = problem; return }
                self.report?.selecting(chosen).applyEnvironment()
                self.checked = true
                play()
            }
        }
    }

    /// The path as the player sees it in the Files app (Documents is "On My iPhone → <App>").
    func shown(_ file: ResourceFile?) -> String {
        guard let file else { return "Not found" }
        let relative = file.path.hasPrefix(documents.path) ? String(file.path.dropFirst(documents.path.count)) : file.path
        return file.detail + " · " + (relative.hasPrefix("/") ? String(relative.dropFirst()) : relative)
    }
}

private func info(_ key: String) -> Any? { Bundle.main.object(forInfoDictionaryKey: key) }

/// The embedded-mode answer, computed once (a file-scope `let` initializes lazily) and logged so a player's log.txt
/// says which of the host's roots was used or what was missing. See BundledResources for why the roots are the host's.
private let bundledProblem: String? = {
    let problem = BundledResources.problem(environment: ProcessInfo.processInfo.environment,
                                           documents: documents.path,
                                           bundle: Bundle.main.resourcePath ?? "")
    fputs("launcher: embedded resources: \(problem ?? "ok")\n", stderr)
    return problem
}()

private final class LauncherTransientState: ObservableObject {
    @Published var memory = os_proc_available_memory()
    @Published var about = false
    @Published var touchLayoutEditor = false
    @Published var buttonMappingEditor = false
}

private struct LauncherView: View {
    @ObservedObject var m: LauncherModel
    let play: () -> Void
    @StateObject private var language = LanguagePreferences(key: "launcher.interface-language.v1")
    private func l(_ text: String) -> String { GUIText.launcher(text, language: language.language) }
    private var gameDisplayName: String {
        let name = (info("CFBundleDisplayName") as? String) ?? (info("CFBundleName") as? String) ?? "Game"
        return name.hasPrefix("[AS] ") ? String(name.dropFirst(5)) : name
    }
    private var touchSettingsIcon: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(systemName: "gamecontroller.fill").font(.system(size: 18))
            Image(systemName: "gearshape.fill").font(.system(size: 10)).background(Color(uiColor: .secondarySystemBackground), in: Circle()).offset(x: 3, y: 3)
        }
        .frame(width: 25, height: 24)
    }
    @StateObject private var transient = LauncherTransientState()
    @StateObject private var resources = ResourceScan()

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 16) {
                if let icon = appIcon() {
                    Image(uiImage: icon).resizable().frame(width: 96, height: 96).clipShape(RoundedRectangle(cornerRadius: 22))
                }
                Text(l((info("CFBundleDisplayName") as? String) ?? "Game")).font(.title.weight(.bold)).multilineTextAlignment(.center)
                Text(l("Version \((info("CFBundleShortVersionString") as? String) ?? "")")).font(.callout).foregroundStyle(.secondary)
                playButton
                Text(l("Sound follows Silent Mode. Turn Silent Mode off and raise the media volume if the game is quiet."))
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            Form {
                if resources.external {
                    Section(l("Game files")) {
                        ForEach(ResourceRole.allCases, id: \.self) { role in
                            resourceRow(role)
                        }
                        if resources.busy { ProgressView() }
                        Button(l("Look again")) { resources.rescan() }
                            .buttonStyle(.bordered).disabled(resources.busy)
                        Text(GUIText.filesHint(info("CFBundleDisplayName") as? String ?? "App").render(language.language))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if !choices.isEmpty {
                        Section(l(conflictTitle)) {
                            ForEach(choices) { combination in
                                Button {
                                    resources.choose(combination)
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(l(combination.update?.name ?? combination.base.name)).font(.body).lineLimit(1)
                                            Text(l(combination.update == nil ? "Base game only" : "with the update above")).font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if combination.id == resources.chosen?.id { Image(systemName: "checkmark").foregroundStyle(.green) }
                                    }
                                }.buttonStyle(.plain).disabled(resources.busy)
                            }
                        }
                    }
                }
                LauncherLanguageRow()
                // External mode: what was found in Documents, what it matched, and the diagnostics when it did not. Embedded mode:
                // the files are in the App, so there is nothing to find, choose or diagnose — only a real problem, if the App is
                // incomplete. Scanning and its checks are not disabled there: main.m verifies the RomFS marker before any UI.
                if resources.external {
                    Section {
                        ResourceStatusView(external: true, busy: resources.busy,
                            verified: resources.ready, count: resources.chosen?.dlcs.count,
                            message: resources.message, notes: resources.report?.notes ?? [])
                    }
                } else if let problem = bundledProblem {
                    Section {
                        Text(l(problem)).font(.footnote).foregroundStyle(Color.red)
                    }
                }
                SettingsList(m: m)
                Section(l("Touch layout")) {
                    Button { transient.touchLayoutEditor = true } label: {
                        Label { Text(l("Customize button size and position")) } icon: { touchSettingsIcon }
                    }
                    Button { transient.buttonMappingEditor = true } label: {
                        Label { Text(l("Remap touch controls")) } icon: { touchSettingsIcon }
                    }
                    Text(l("Changes save for the next start. In game, hold 2D/3D for 4 seconds to drag controls; hold the gamepad button for 4 seconds to map face inputs."))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Section {
                    HStack {
                        Text(l("Memory available"))
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: Int64(transient.memory), countStyle: .memory)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Button {
                        transient.about = true
                    } label: {
                        HStack {
                            Label("About \(gameDisplayName)", systemImage: "info.circle")
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .environmentObject(language)
        .environment(\.locale, Locale(identifier: language.language.resolved.rawValue))
        .preferredColorScheme(.dark)
        .sheet(isPresented: $transient.about) {
            AboutTouchlineView().environmentObject(language)
        }
        .sheet(isPresented: $transient.touchLayoutEditor) {
            TouchLayoutEditor().environmentObject(language)
        }
        .sheet(isPresented: $transient.buttonMappingEditor) {
            TouchButtonMappingEditor().environmentObject(language)
        }
        .task {
            if resources.external { resources.rescan() }
            while !Task.isCancelled {
                transient.memory = os_proc_available_memory()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private var choices: [ResourceCombination] {
        guard let report = resources.report else { return [] }
        return (report.state == .conflict || report.state == .updateMismatch) ? report.combinations : []
    }
    private var conflictTitle: String {
        resources.report?.state == .updateMismatch ? "The update here does not match this App" : "More than one match"
    }

    private func file(_ role: ResourceRole) -> ResourceFile? {
        if let chosen = resources.chosen {
            switch role {
            case .base: return chosen.base
            case .update: return chosen.update
            case .keys: return chosen.keys
            }
        }
        guard let report = resources.report else { return nil }
        switch role {
        case .base: return report.bases.first
        case .update: return report.updates.first
        case .keys: return report.keyFiles.first
        }
    }

    private func resourceRow(_ role: ResourceRole) -> some View {
        let found = file(role)
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: found == nil ? "circle.dashed" : "checkmark.circle.fill")
                .foregroundStyle(found == nil ? Color.secondary : (resources.ready ? Color.green : Color.blue))
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text(l(role.label)).font(.body.weight(.medium))
                Text(l(resources.shown(found)))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder var playButton: some View {
        let title = !resources.external ? "Play" : resources.busy ? "Checking…" : resources.ready ? "Play" : "Resources needed"
        let button = Button(action: { if resources.external { resources.verify(play) } else { play() } }) {
            Label(l(title), systemImage: resources.external && !resources.ready ? "lock.fill" : "play.fill")
                .font(.title3.weight(.semibold)).frame(maxWidth: 220)
        }.controlSize(.large).disabled(resources.busy || (resources.external && !resources.ready))
        if #available(iOS 26.0, *) { button.buttonStyle(.glassProminent) } else { button.buttonStyle(.borderedProminent) }
    }

    private func appIcon() -> UIImage? {
        if let i = UIImage(named: "AppIcon") { return i }
        guard let icons = info("CFBundleIcons") as? [String: Any], let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String], let last = files.last else { return nil }
        return UIImage(named: last)
    }
}

extension ResourceRole: CaseIterable {
    public static var allCases: [ResourceRole] { [.base, .update, .keys] }
    var label: String { self == .base ? "Base game" : self == .update ? "Update (optional)" : "Console keys" }
}

// Shows the launcher over the root view controller and calls done once the settings are in the environment; false (done is not called) when there is no launcher
@_cdecl("dm_show_launcher")
public func dmShowLauncher(_ viewController: UnsafeMutableRawPointer, _ done: @convention(c) () -> Void) -> Bool {
    if ProcessInfo.processInfo.environment["DM_LAUNCHER"] == "0" { fputs("launcher: off (DM_LAUNCHER=0)\n", stderr); return false }
    guard let url = Bundle.main.resourceURL?.appendingPathComponent("dm/launcher.json"), let data = try? Data(contentsOf: url) else { return false }
    guard let file = try? JSONDecoder().decode(SettingsFile.self, from: data), !file.settings.isEmpty else { fputs("[RED] launcher: dm/launcher.json cannot be read; starting the game\n", stderr); return false }
    let parent = Unmanaged<UIViewController>.fromOpaque(viewController).takeUnretainedValue()
    let model = LauncherModel(file.settings)
    var host: UIViewController?
    let view = LauncherView(m: model) {
        guard let h = host else { return }
        host = nil
        model.apply()
        h.dismiss(animated: false) { done() }
    }
    let h = UIHostingController(rootView: view)
    h.modalPresentationStyle = .fullScreen
    host = h
    parent.present(h, animated: false)
    fputs("launcher: \(file.settings.count) settings shown\n", stderr)
    return true
}


private struct ControllerLayoutPreviews: View {
    let scale: Double
    let offsetX: Double
    let offsetY: Double
    let revision: Int
    let onReset: () -> Void
    @StateObject private var session = TouchLayoutPreviewSession()
    var body: some View {
        VStack(spacing: 6) {
            preview.id(revision).frame(maxWidth: .infinity).aspectRatio(16 / 9, contentMode: .fit)
            HStack {
                Button(session.editing ? "Done moving" : "Move controls") { session.editing.toggle() }
                    .buttonStyle(.bordered)
                Spacer(minLength: 4)
                Button("Reset") {
                    session.editing = false; session.saved = false
                    onReset()
                }
                .buttonStyle(.bordered)
                Button(session.saved ? "Saved" : "Save layout") {
                    UserDefaults.standard.synchronize()
                    session.saved = true
                }
                .buttonStyle(.borderedProminent)
            }
            Text(session.editing ? "Drag any control to move it." : "Tap Move controls to edit; scrolling stays safe until then.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
    private var preview: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let u = min(h / 430, 1.3) * scale
            ZStack {
                RoundedRectangle(cornerRadius: 13).fill(Color.black.opacity(0.52)).overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.18)))
                // Positions and IDs match DmGamepad's normalized DmTouchPos offsets.
                // The top row is 2D/3D, L3, SELECT, START, R3, controller.
                control(15, 0.055, 0.10, w, h) { pill("2D / 3D", width: 52 * u, height: 28 * u) }
                control(7, 0.30, 0.10, w, h) { pill("L3", width: 34 * u, height: 24 * u) }
                control(13, 0.465, 0.10, w, h) { pill("SELECT", width: 50 * u, height: 28 * u) }
                control(14, 0.535, 0.10, w, h) { pill("START", width: 50 * u, height: 28 * u) }
                control(8, 0.70, 0.10, w, h) { pill("R3", width: 34 * u, height: 24 * u) }
                control(16, 0.945, 0.10, w, h) { Image(systemName: "gamecontroller.fill").font(.system(size: 18 * u)).frame(width: 34 * u, height: 30 * u).background(.black.opacity(0.65), in: Capsule()).overlay(Capsule().stroke(.white.opacity(0.72), lineWidth: 1)) }

                control(9, 0.10, 0.50, w, h) { pill("L2", width: 52 * u, height: 46 * u) }
                control(10, 0.21, 0.50, w, h) { pill("L1", width: 48 * u, height: 40 * u) }
                control(11, 0.90, 0.50, w, h) { pill("R2", width: 52 * u, height: 46 * u) }
                control(12, 0.79, 0.50, w, h) { pill("R1", width: 48 * u, height: 40 * u) }

                let d = 30 * u / h
                control(17, 0.16, 0.73 - d, w, h) { dpadArm("▲", unit: u, direction: 0) }
                control(18, 0.16 + d * h / w, 0.73, w, h) { dpadArm("▶", unit: u, direction: 1) }
                control(19, 0.16, 0.73 + d, w, h) { dpadArm("▼", unit: u, direction: 2) }
                control(20, 0.16 - d * h / w, 0.73, w, h) { dpadArm("◀", unit: u, direction: 3) }
                control(4, 0.34, 0.82, w, h) { stick(size: 154 * u, label: "L") }
                control(5, 0.67, 0.82, w, h) { stick(size: 154 * u, label: "R") }
                control(0, 0.85 + 38 * u / w, 0.73, w, h) { face("B", size: 44 * u) }
                control(1, 0.85, 0.73 + 38 * u / h, w, h) { face("A", size: 44 * u) }
                control(2, 0.85, 0.73 - 38 * u / h, w, h) { face("Y", size: 44 * u) }
                control(3, 0.85 - 38 * u / w, 0.73, w, h) { face("X", size: 44 * u) }
            }
            .offset(x: CGFloat(offsetX) * 0.18, y: CGFloat(offsetY) * 0.18)
            .clipped()
        }
    }
    private func control<Content: View>(_ id: Int, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        DraggableTouchPreviewControl(id: id, x: x, y: y, canvas: CGSize(width: w, height: h), editing: session.editing, onSave: { session.saved = false }, content: content())
    }
    private func pill(_ title: String, width: CGFloat, height: CGFloat) -> some View {
        Text(title).font(.system(size: max(7, height * 0.42), weight: .bold)).lineLimit(1).minimumScaleFactor(0.55)
            .frame(width: width, height: height).background(.black.opacity(0.65), in: Capsule()).overlay(Capsule().stroke(.white.opacity(0.72), lineWidth: 1))
    }
    private func stick(size: CGFloat, label: String) -> some View {
        Circle().stroke(.white.opacity(0.72), lineWidth: 1.2).frame(width: size, height: size)
            .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 1).frame(width: size * 0.48, height: size * 0.48).overlay(Text(label).font(.system(size: size * 0.2, weight: .bold))))
    }
    private func face(_ title: String, size: CGFloat) -> some View {
        Text(title).font(.system(size: max(6, size * 0.42), weight: .bold)).frame(width: size, height: size)
            .background(.black.opacity(0.65), in: Circle()).overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 1))
    }
    private func dpadArm(_ title: String, unit: CGFloat, direction: Int) -> some View {
        let rotation = Angle.degrees(Double(direction) * 90)
        return RoundedRectangle(cornerRadius: 5).fill(.black.opacity(0.72))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(.white.opacity(0.78), lineWidth: 1))
            .overlay(Text(title).font(.system(size: max(6, 10 * unit), weight: .bold)))
            .frame(width: 24 * unit, height: 40 * unit)
            .rotationEffect(rotation)
    }
}

private struct DraggableTouchPreviewControl<Content: View>: View {
    let id: Int
    let x: CGFloat
    let y: CGFloat
    let canvas: CGSize
    let editing: Bool
    let onSave: () -> Void
    let content: Content
    @StateObject private var position: DraggableTouchPosition

    init(id: Int, x: CGFloat, y: CGFloat, canvas: CGSize, editing: Bool, onSave: @escaping () -> Void, content: Content) {
        self.id = id; self.x = x; self.y = y; self.canvas = canvas; self.editing = editing; self.onSave = onSave; self.content = content
        _position = StateObject(wrappedValue: DraggableTouchPosition(id: id))
    }
    var body: some View {
        placedControl
            .position(x: canvas.width * (x + position.savedX) + position.drag.width, y: canvas.height * (y + position.savedY) + position.drag.height)
    }
    @ViewBuilder private var placedControl: some View {
        if editing {
            content
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 8)
                    .onChanged { value in position.drag = value.translation }
                    .onEnded { value in
                        guard canvas.width > 0, canvas.height > 0 else { return }
                        position.savedX += value.translation.width / canvas.width
                        position.savedY += value.translation.height / canvas.height
                        position.drag = .zero
                        UserDefaults.standard.set(Double(position.savedX), forKey: "DmTouchPos.\(id).x")
                        UserDefaults.standard.set(Double(position.savedY), forKey: "DmTouchPos.\(id).y")
                        onSave()
                    })
        } else {
            content
        }
    }
}

private final class TouchLayoutPreviewSession: ObservableObject {
    @Published var editing = false
    @Published var saved = false
}

private final class DraggableTouchPosition: ObservableObject {
    @Published var savedX: CGFloat
    @Published var savedY: CGFloat
    @Published var drag = CGSize.zero
    init(id: Int) {
        savedX = CGFloat(UserDefaults.standard.double(forKey: "DmTouchPos.\(id).x"))
        savedY = CGFloat(UserDefaults.standard.double(forKey: "DmTouchPos.\(id).y"))
    }
}

private struct TouchLayoutEditor: View {
    @EnvironmentObject private var language: LanguagePreferences
    @Environment(\.dismiss) private var dismiss
    @AppStorage("DmPadScale") private var scale = 1.0
    @AppStorage("DmPadOffsetX") private var offsetX = 0.0
    @AppStorage("DmPadOffsetY") private var offsetY = 0.0
    @AppStorage("DmTouchLayoutRevision") private var layoutRevision = 0
    private func l(_ text: String) -> String { GUIText.launcher(text, language: language.language) }



    var body: some View {
        NavigationStack {
            Form {
                Section(l("Preview")) {
                    ControllerLayoutPreviews(scale: scale, offsetX: offsetX, offsetY: offsetY, revision: layoutRevision, onReset: {
                        scale = 1; offsetX = 0; offsetY = 0
                        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("DmTouchPos.") { UserDefaults.standard.removeObject(forKey: key) }
                        layoutRevision += 1
                    })
                }
                Section(l("Size")) {
                    Slider(value: $scale, in: 0.75...1.25, step: 0.05)
                    Text("\(Int(scale * 100))%").monospacedDigit().foregroundStyle(.secondary)
                }
                Section(l("Position")) {
                    VStack(alignment: .leading) { Text(l("Horizontal")); Slider(value: $offsetX, in: -60...60, step: 2) }
                    VStack(alignment: .leading) { Text(l("Vertical")); Slider(value: $offsetY, in: -40...40, step: 2) }
                }
            }
            .navigationTitle(l("Touch layout"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(l("Done")) { dismiss() } } }
        }.preferredColorScheme(.dark)
    }
}


private struct TouchButtonMappingEditor: View {
    @EnvironmentObject private var language: LanguagePreferences
    @Environment(\.dismiss) private var dismiss
    @AppStorage("DmPadFaceMap0") private var rightAction = 0
    @AppStorage("DmPadFaceMap1") private var bottomAction = 1
    @AppStorage("DmPadFaceMap2") private var topAction = 2
    @AppStorage("DmPadFaceMap3") private var leftAction = 3
    @AppStorage("DmTouchButtonMap") private var buttonMapRaw = ""
    private let actions = ["A", "B", "X", "Y", "L3", "R3", "L1", "R1", "L2", "R2", "START", "SELECT", "LEFT", "UP", "RIGHT", "DOWN"]
    private func l(_ text: String) -> String { GUIText.launcher(text, language: language.language) }
    private var buttonMap: [Int] {
        let values = buttonMapRaw.split(separator: ",").compactMap { Int($0) }
        return values.count == 16 ? values : Array(0..<16)
    }
    private func faceRow(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) { ForEach(actions.indices, id: \.self) { i in Text(actions[i]).tag(i) } }
    }
    private func buttonRow(_ index: Int) -> some View {
        Picker(l(actions[index]), selection: Binding(get: { buttonMap[index] }, set: { value in
            var values = buttonMap; values[index] = value; buttonMapRaw = values.map(String.init).joined(separator: ",")
        })) { ForEach(actions.indices, id: \.self) { i in Text(actions[i]).tag(i) } }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section(l("Face positions")) {
                    faceRow(l("Right position"), selection: $rightAction)
                    faceRow(l("Bottom position"), selection: $bottomAction)
                    faceRow(l("Top position"), selection: $topAction)
                    faceRow(l("Left position"), selection: $leftAction)
                }
                Section(l("Other touch controls")) {
                    ForEach(4..<16, id: \.self) { buttonRow($0) }
                }
                Button(l("Reset to default")) {
                    rightAction = 0; bottomAction = 1; topAction = 2; leftAction = 3
                    buttonMapRaw = Array(0..<16).map(String.init).joined(separator: ",")
                }
            }
            .navigationTitle(l("Remap touch controls"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(l("Done")) { dismiss() } } }
        }.preferredColorScheme(.dark)
    }
}
