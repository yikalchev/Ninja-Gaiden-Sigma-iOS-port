# [AS] Ninja Gaiden Sigma IPA build support

This folder contains the native-port source snapshot, this game's captured runtime shader pairs, the app icon, environment settings, the current IPA, and a rebuild command.

## Rebuild

1. Put the base NSP, matching update NSP, and your own `prod.keys` file in `source/`.
2. From Terminal, run `./rebuild-ipa.command` from this game folder.
3. The IPA is written to `IPAs/AS-Ninja-Gaiden-Sigma.ipa`. The existing `0100E2F014F46000_build/` work/cache folder stays at the product root and is reused through a temporary link during the build.

`source/` is intentionally empty right now. No NSP, XCI, keys, extracted RomFS, or full build folder was copied into this support package. The small per-game profile is copied to `0100E2F014F46000_build/profile/`. The large extracted/build caches were not copied; a new `0100E2F014F46000_build/` cache will be generated here when you build.

The current IPA is unsigned for sideloading and contains the runtime and shader libraries; the game files stay external. This build uses update `v131072` and the local shader dump under `build-support/shader-dump/`.
