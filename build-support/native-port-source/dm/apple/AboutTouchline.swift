// SPDX-License-Identifier: MIT
import SwiftUI

/// Game-specific about page shared by the iPhone and Mac launchers.
struct AboutTouchlineView: View {
    @EnvironmentObject private var language: LanguagePreferences
    @Environment(\.dismiss) private var dismiss
    private func l(_ text: String) -> String { GUIText(key: text).render(language.language) }
    private var gameName: String {
        let displayName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String
        let name = displayName ?? (Bundle.main.infoDictionary?["CFBundleName"] as? String) ?? "Game"
        return name.hasPrefix("[AS] ") ? String(name.dropFirst(5)) : name
    }
    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }
    private let home = URL(string: "https://github.com/ohxiaoguang/touchline23")!
    private let issues = URL(string: "https://github.com/ohxiaoguang/touchline23/issues")!
    private var notes: [String] { [
        "This is an independent iOS port for \(gameName), not an official app from the game’s publisher or Nintendo.",
        "Game content is not included. Add your own base game, update, and prod.keys in the Files app before launching.",
        "You can move and resize the touchscreen controls or remap them from the launcher. A compatible external controller is also supported.",
    ] }

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            content.formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button(l("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(12)
        }
        .frame(width: 520, height: 430)
        #else
        NavigationStack {
            content
                .navigationTitle("About \(gameName)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(l("Done")) { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        #endif
    }

    // The same rows on both platforms: two links, then the disclaimer, in the reader's language.
    private var content: some View {
        Form {
            Section(gameName) {
                LabeledContent("App version", value: appVersion)
                ForEach(notes, id: \.self) { Text(l($0)).font(.callout) }
            }
            Section {
                Link(destination: home) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l("Runtime project"))
                            Text("github.com/ohxiaoguang/touchline23").font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "house") }
                }
                Link(destination: issues) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l("Report an app issue"))
                            Text("github.com/ohxiaoguang/touchline23/issues").font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "exclamationmark.bubble") }
                }
            }
        }
    }
}
