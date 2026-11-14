<div align="center">

# Ninja Gaiden Sigma · iOS

**An unofficial native iOS port in active development**

<img src="assets/art-sigma.png" alt="Ninja Gaiden Sigma concept artwork showing iPhone, iPad, and Mac gameplay mockups" width="100%">

*Unofficial project · Concept artwork*

[Releases](https://github.com/yikalchev/ninja-gaiden-sigma-ios/releases) · [Issues](https://github.com/yikalchev/ninja-gaiden-sigma-ios/issues)

</div>

> This repository is an informative project page. It is not a guide for making personal builds. Updated IPA packages will be posted in **Releases** when available.

## About the project

This project is a native Apple-platform port of **NINJA GAIDEN Σ (Ninja Gaiden Sigma)**, based on the Nintendo Switch release. It uses an Apple-platform runtime and Metal graphics translation; it is not a conventional console emulator app. The project is unofficial and is not affiliated with Koei Tecmo, Team NINJA, Nintendo, or Apple.

The included concept artwork is promotional illustration and is not a captured gameplay screenshot.

## Features

- Native iPhone and iPad app package distributed as an IPA; no JIT activation is intended.
- On-screen controls with editable placement and size, saved layouts, and reset-to-default controls.
- Xbox, PlayStation, and Nintendo Switch button-label presets, plus support for external controllers.
- Automatic touch-control visibility behavior when an external controller connects or disconnects.
- In-game touch layout switching, button remapping, and controller settings menu.
- Graphics and performance settings, including available frame-rate and resolution choices, screen-fit modes, and an FPS display.
- In-game screenshot capture.
- Game language selection where supported by the selected game data.

Feature availability and stability can vary by device and game state. This is an experimental port; a feature being listed does not imply a verified full playthrough.

## Requirements and compatibility

- **iPhone or iPad with iOS/iPadOS 26 or later** for the current graphics runtime. The Xcode app target is set to iOS 16 for development and compatibility testing, but that deployment setting alone does not make the Metal 4 renderer usable on older systems.
- **Metal 4 capable Apple hardware.** Apple documents Metal 4 support on A14 Bionic and later iPhone/iPad chips and Apple M1 and later Mac chips. Actual game performance and compatibility are device-specific. [Apple: Discover Metal 4](https://developer.apple.com/videos/play/wwdc2025/205/)
- Sufficient free storage for the app, game data, update, and generated runtime files.
- A legally obtained compatible copy of the game and matching update. Game content and console keys are not included in this repository or IPA. The app uses the supported in-app import flow for external game data.

**macOS port:** in progress; there is no macOS release yet.

## Downloads

Use the latest package in [GitHub Releases](https://github.com/yikalchev/ninja-gaiden-sigma-ios/releases). The IPA is a test build and may require signing and sideloading with your own trusted tools. Release notes will identify the build and known limitations.

## Project files and attribution

This private repository keeps the port implementation and build tooling out of the published project page. It retains the project overview, concept artwork, app icon, and third-party notices to document the work and its upstream lineage. Game data, keys, shader captures, generated build folders, and IPA binaries are not committed to the repository.

See [third-party notices](docs/THIRD_PARTY_NOTICES.md) for retained license texts. The inherited runtime is credited to nxnative and its contributors; the port does not claim that upstream engine as original work.

Ninja Gaiden and its characters, trademarks, and game content belong to their respective rights holders.
