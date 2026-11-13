# Ninja Gaiden Sigma · iOS

Private development workspace for an **unofficial native iOS port of NINJA GAIDEN Σ (Ninja Gaiden Sigma)** using the Nintendo Switch release and an Apple-platform native runtime.

This repository brings together the game-specific rebuild entry point, a provisional compatibility profile, build settings, and an attributed runtime source snapshot. The runtime executes rewritten ARM64 game code and supplies the platform services and NVN-to-Metal graphics translation needed on Apple devices.

> **Status: experimental.** An unsigned IPA and several touch-control variants exist locally. Their filenames do not establish which variant is best or confirm gameplay coverage. The supplied game profile is provisional; device compatibility, performance, and complete playthrough support are not established here.

## Project at a glance

| Item | Configuration |
| --- | --- |
| Target game | NINJA GAIDEN Σ / Ninja Gaiden Sigma, Nintendo Switch release |
| Target platform | iOS on Apple silicon |
| Title / program ID | `0100E2F014F46000` |
| Selected update | `v131072` / `1.0.2` |
| Rebuild entry point | [`rebuild-ipa.command`](rebuild-ipa.command) |
| Output | `IPAs/AS-Ninja-Gaiden-Sigma.ipa` |
| Resource mode | External NSP containers |
| Profile | Provisional; may require a fresh survey on a clean setup |

## Repository layout

```text
.
├── README.md
├── docs/
│   └── SOURCE-SCOPE.md          # Ninja Gaiden vs. shared and other-game material
├── rebuild-ipa.command         # Ninja Gaiden-specific rebuild wrapper
├── build-support/
│   ├── app-icon.png            # Icon used by this build
│   ├── build-info.json         # Snapshot metadata and selected update
│   ├── env.txt                 # Runtime environment overrides
│   ├── shader-dump/            # Local captured shaders; excluded from Git
│   └── native-port-source/     # Inherited runtime, tools, and original notices
├── 0100E2F014F46000_build/
│   └── profile/
│       └── 0100E2F014F46000/    # Ninja Gaiden profile and compatibility tables
├── source/                     # Local game inputs and keys; excluded from Git
└── IPAs/                       # Local unsigned build outputs; excluded from Git
```

The layout shows both tracked source/support files and local-only build inputs and outputs. A fresh clone does not contain game containers, console keys, captured shader dumps, or IPA binaries.

## Build the iOS package

### Prerequisites

Use an Apple silicon Mac with Xcode and the iOS/Metal toolchain, Python 3, and the dependencies required by the bundled native-port build tools. The inherited source documents .NET 10, SPIRV-Cross, and XcodeGen as part of its toolchain; those notes come from the original project and are not a clean-machine validation for this port.

Supply your own base game NSP, the matching `v131072` update NSP, and `prod.keys`. The local support package also expects its captured shader pairs in `build-support/shader-dump/`; those derived inputs are not versioned. A fresh clone alone is therefore not a complete, verified build environment.

### Rebuild

1. Put the base NSP, matching update NSP, and your `prod.keys` file in `source/`.
2. Restore the local captured shader inputs if you are working from a fresh clone.
3. Open Terminal in this repository and run:

   ```sh
   ./rebuild-ipa.command
   ```

4. Collect the unsigned package at:

   ```text
   IPAs/AS-Ninja-Gaiden-Sigma.ipa
   ```

The wrapper selects `v131072`, uses `build-support/app-icon.png` and `build-support/env.txt`, and reuses the root `0100E2F014F46000_build/` directory. It creates a temporary link inside `source/` and removes that link when the script exits. If a link or folder already occupies that location, the script stops so it can be inspected first.

The output is unsigned and requires your own signing and sideloading setup. External-resource mode keeps the game containers outside the IPA; do not assume an unsigned package is a standalone game installation.

## Touch-control builds

The local `IPAs/` folder currently contains the base package plus touch-control variants named `Touch-Controls`, `v2`, `v3`, and `v4`. These are historical local artifacts, not a verified release sequence. This repository does not yet map each binary to its exact source revision or describe the differences between those variants. Rebuilding with the wrapper writes the base package filename; it does not reproduce all variant filenames automatically.

## Ninja Gaiden scope and inherited material

**Use the root rebuild command and this README for Ninja Gaiden.** The bundled `build-support/native-port-source/` snapshot originated from a broader Apple-platform runtime and Touchline 23 work. It retains FIFA 23 documentation, a FIFA profile and launchers, a Dragon's Dogma build wrapper and artwork, and references to additional games.

Those files are preserved for provenance and dependency safety. They are not Ninja Gaiden features or compatibility evidence. In particular, FIFA-specific claims about devices, frame rates, shaders, memory, audio, and supported versions do not apply to this project.

See [`docs/SOURCE-SCOPE.md`](docs/SOURCE-SCOPE.md) for the file inventory and the distinction between game-specific material and shared infrastructure. Original licenses and attribution remain with the inherited source.

## Current limits and verification

- The Ninja Gaiden profile explicitly identifies itself as generated and not manually checked.
- The support metadata says the profile may need a fresh survey on a clean setup.
- No Ninja Gaiden device test matrix, performance benchmark, complete playthrough record, or verified build-to-binary mapping is supplied.
- Inherited FIFA and Dragon's Dogma launchers are not supported entry points for this game.
- Documentation and repository setup do not imply that the game was rebuilt or tested on a device.

When recording a test, include the device and iOS version, game update, source revision, build settings, scenario tested, and observed issues. Keep logs and game-derived diagnostic data local.

## Source control and local data

Git tracks source, documentation, build configuration, and the small Ninja Gaiden compatibility profile. The root ignore rules keep game containers, console keys, signing credentials, generated IPA packages, captured shader dumps, extracted resources, and bulky caches out of commits. Existing local files are left in place.

## Credits and licenses

The runtime snapshot credits **nxnative** and its contributors for the native execution, platform services, graphics translation, and related infrastructure. It also retains **Touchline 23** provenance and contributions. This repository does not claim authorship of that inherited engine or turn its other-game adaptations into original Ninja Gaiden work.

See the original [`LICENSE`](build-support/native-port-source/LICENSE), [`THIRD_PARTY_NOTICES.md`](build-support/native-port-source/THIRD_PARTY_NOTICES.md), and [`docs/UPSTREAM.md`](build-support/native-port-source/docs/UPSTREAM.md). Their terms and notices remain intact; no blanket license for game content or derived assets is granted by this repository.

Ninja Gaiden and related game assets belong to their respective rights holders. This is an unofficial project and is not affiliated with or endorsed by Koei Tecmo, Team NINJA, Nintendo, or Apple.
