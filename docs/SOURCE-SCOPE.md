# Source scope: Ninja Gaiden and inherited projects

This inventory distinguishes the Ninja Gaiden project from other-game material in the preserved runtime snapshot. Paths below are relative to `build-support/native-port-source/` unless stated otherwise. The inventory is a file/path and text-reference audit, not a proof that a file has no runtime dependency.

## Ninja Gaiden-specific material

- Root `rebuild-ipa.command`: selects Ninja Gaiden title ID `0100E2F014F46000`, update `v131072`, icon, environment, and output filename.
- Root `0100E2F014F46000_build/profile/0100E2F014F46000/`: provisional Ninja Gaiden identity, modules, memory settings, build IDs, and shader compatibility tables.
- Root `build-support/app-icon.png`, `build-info.json`, and `env.txt`: settings/assets used by this project's wrapper.
- Root `IPAs/` and `build-support/shader-dump/`: local generated artifacts and captured inputs, excluded from Git.

## Explicit other-game or inherited product files

These filenames or directories identify FIFA 23 / Touchline 23 or Dragon's Dogma. They remain in the source snapshot to preserve its original structure and provenance. Do not use them as Ninja Gaiden build instructions or compatibility evidence.

- `assets/app-icon/dragons-dogma-anubisoft.png`
- `assets/app-icon/touchline23-mac.png`
- `assets/app-icon/touchline23.png`
- `dm/apple/AboutTouchline.swift`
- `dm/games/01001C8016B4E000/bf_want.tsv`
- `dm/games/01001C8016B4E000/game.tsv`
- `dm/games/01001C8016B4E000/pso_manifest.tsv`
- `dm/games/01001C8016B4E000/shader_facts.tsv`
- `dm/games/01001C8016B4E000/shader_map.tsv`
- `dm/games/01001C8016B4E000/shader_map.tsv.conflicts.tsv`
- `dm/games/01001C8016B4E000/shader_pairs.tsv`
- `dm/games/01001C8016B4E000/shader_pairs_extra.tsv`
- `dm/resource/tests/test_fifa_shader_image.py`
- `docs/fifa23/README.md`
- `docs/fifa23/audio-fix.md`
- `docs/fifa23/bindless-hud-fix.md`
- `docs/fifa23/build.md`
- `docs/fifa23/compatibility.md`
- `docs/fifa23/migration.md`
- `docs/fifa23/public-audit.md`
- `docs/fifa23/research-index.md`
- `docs/fifa23/shader-fixes.md`
- `docs/fifa23/shadow-investigation.md`
- `docs/fifa23/validation.md`
- `scripts/build-dragon-dogma-ios.sh`
- `scripts/build_fifa23.py`
- `scripts/check_fifa23_public.py`
- `scripts/requirements-fifa23.txt`
- `scripts/run_fifa23.py`
- `scripts/tests/test_fifa23_public.py`
- `scripts/touchline_build.py`

## Inherited project entry documentation

The snapshot's `README.md`, `README.zh-CN.md`, and `AGENTS.md` describe Touchline 23 and its FIFA-specific workflow. Read the root Ninja Gaiden README first. Original licensing and attribution files remain authoritative for their respective source materials.

## Shared infrastructure with inherited game references

The following files contain FIFA, Touchline, or Dragon's Dogma references despite having more general filenames. Some are shared tools, runtime code, tests, UI catalogs, or provenance records. A reference alone is not grounds to delete them. Extracting a minimal Ninja Gaiden-only engine would require dependency analysis and build validation.

- `AGENTS.md`
- `README.md`
- `README.zh-CN.md`
- `THIRD_PARTY_NOTICES.md`
- `assets/app-icon/ANUBISOFT_BADGE_REFERENCE.md`
- `assets/app-icon/make_icon.swift`
- `dm/games/README.md`
- `dm/gfx/README.md`
- `dm/gfx/nvn/nvn_mtl.m`
- `dm/gfx/tests/t_geometry.m`
- `dm/gfx/tests/test_shader_slots.py`
- `dm/gfx/tools/dmsh_build.py`
- `dm/gfx/tools/dmsh_ptrfix.py`
- `dm/gfx/tools/dmsh_slots.py`
- `dm/gfx/tools/easf/chunkzip.py`
- `dm/gfx/tools/easf/export.py`
- `dm/gfx/tools/easf/fxo.py`
- `dm/gfx/tools/easf/nximage.py`
- `dm/gfx/tools/shader_split.py`
- `dm/host/hle_audio.c`
- `dm/host/hle_oe.c`
- `dm/host/tests/t_audio_compat.c`
- `dm/ios/DmIOS.xcodeproj/project.pbxproj`
- `dm/ios/Gen/src/gfx__nvn__nvn_mtl.m`
- `dm/ios/Gen/src/host__hle_audio.c`
- `dm/ios/Gen/src/host__hle_oe.c`
- `dm/ios/Sources/Launcher.swift`
- `dm/ios/project.yml`
- `dm/ios/tests/test_xcode_workflow.py`
- `dm/ios/tools/build_ipa.sh`
- `dm/ios/tools/compile_check.py`
- `dm/macos/Launcher.swift`
- `dm/resource/nxrom.c`
- `dm/resource/tests/Makefile`
- `dm/resource/tests/fixture.py`
- `dm/resource/tests/malformed.py`
- `dm/resource/tests/test_nxrom.py`
- `dm/resource/tests/test_resource_discovery.py`
- `dm/resource/tests/test_smoke_runner.py`
- `dm/third_party/translator-runtime/README.md`
- `dm/third_party/translator-runtime/binaries.tsv`
- `dm/third_party/translator-runtime/binary-provenance.json`
- `dm/third_party/translator-runtime/metadata/original-license-verification.json`
- `docs/UPSTREAM.md`
- `docs/agents/01-extract.md`
- `docs/agents/05-debugging.md`
- `docs/development/external-nsp.md`
- `docs/development/xci-external-reader.md`
- `docs/launcher-and-packaging-ui.md`
- `docs/packaging-gui.md`
- `docs/packaging-gui.zh-CN.md`
- `docs/project-maintenance.md`
- `docs/resource-auto-discovery.md`
- `gui/Sources/NXPackagingGUI/App.swift`
- `gui/Sources/NXPackagingGUI/MenuLocalization.swift`
- `gui/Sources/NXPackagingGUI/TaskController.swift`
- `gui/Sources/PackagingModel/Configuration.swift`
- `gui/Sources/PackagingModel/GameCatalog.swift`
- `gui/Sources/PackagingModel/Localization.swift`
- `gui/Sources/PackagingModel/MenuPresentation.swift`
- `gui/Tests/PackagingModelTests/ApprovalTests.swift`
- `gui/Tests/PackagingModelTests/ConfigurationTests.swift`
- `gui/Tests/PackagingModelTests/GameCatalogTests.swift`
- `gui/Tests/PackagingModelTests/GameIdentityTests.swift`
- `gui/Tests/PackagingModelTests/LocalizationTests.swift`
- `gui/Tests/PackagingModelTests/MenuPresentationTests.swift`
- `gui/Tests/PackagingModelTests/StageProgressTests.swift`
- `scripts/build-ios.sh`
- `scripts/build-mac.sh`
- `scripts/build_mac_app.py`
- `scripts/build_packaging_gui.py`
- `scripts/packaging_gui.py`
- `scripts/tests/test_build_scripts.py`
- `scripts/tests/test_gui_localization.py`
- `scripts/tests/test_packaging_automatic.py`
- `scripts/tests/test_packaging_games.py`
- `scripts/tests/test_packaging_gui.py`
- `scripts/tests/test_packaging_registry.py`
- `scripts/tests/test_packaging_workflow.py`
- `scripts/tests/test_patched_build_id.py`
- `scripts/tests/test_translator_provenance.py`
- `tools/packaging_gui/automatic.py`
- `tools/packaging_gui/cache.py`
- `tools/packaging_gui/data/evidence.tsv`
- `tools/packaging_gui/data/game_names.zh-Hans.json`
- `tools/packaging_gui/engine.py`
- `tools/packaging_gui/shader_sources.py`
- `tools/packaging_gui/workflow.py`

## Other game references

Game catalogs, fixtures, comments, example profiles, and shared compatibility code may refer to additional titles. Those references describe inherited infrastructure or examples; they do not add supported games to this Ninja Gaiden repository. A filename/text audit cannot certify that every game-specific branch has been isolated.

## Maintenance rule

Keep new Ninja Gaiden instructions at the repository root or under root `docs/`. Preserve the source snapshot's licenses and history. Before removing other-game files, trace imports and shared build dependencies, then validate the Ninja Gaiden build with local inputs. No engine files were removed or relabeled by this documentation pass.
