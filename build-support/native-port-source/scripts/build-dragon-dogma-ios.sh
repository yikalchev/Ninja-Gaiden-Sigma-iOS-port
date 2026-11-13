#!/bin/sh
# Build a local unsigned iOS IPA from the Dragon's Dogma NSPs on the game drive.
# The IPA uses external-resource mode; the game containers and console keys stay
# outside the app and must also be supplied on the device at runtime.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
NSP_DIR="/Users/yosif/Desktop/Dragon Dogma - Dark Arisen"
PYTHON=${PYTHON:-python3}

exec "$PYTHON" "$ROOT/scripts/build_ipa_from_nsp.py" "$NSP_DIR" \
  --keys "$NSP_DIR/prod.keys" \
  --app-name "[AS] Dragon's Dogma - Dark Arisen" \
  --bundle-id "com.anubissoft.dragonsdogma.darkarisen" \
  --out "$NSP_DIR/[AS] Dragon's Dogma - Dark Arisen.ipa" \
  --icon "$ROOT/assets/app-icon/dragons-dogma-anubisoft.png" \
  --resource-backend nsp \
  "$@"
