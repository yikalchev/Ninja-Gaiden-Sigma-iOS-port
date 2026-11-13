#!/bin/zsh
set -euo pipefail
GAME_DIR="${0:A:h}"
SOURCE_DIR="$GAME_DIR/source"
SUPPORT_DIR="$GAME_DIR/build-support"
PORT_DIR="$SUPPORT_DIR/native-port-source"
TITLE_ID="0100E2F014F46000"
BUILD_LINK="$SOURCE_DIR/${TITLE_ID}_build"
BUILD_TARGET="$GAME_DIR/${TITLE_ID}_build"

if [[ ! -f "$SOURCE_DIR/prod.keys" ]]; then
  print -u2 "Put your prod.keys file in: $SOURCE_DIR"
  exit 2
fi
typeset -a NSP_FILES
NSP_FILES=("$SOURCE_DIR"/*.nsp(N))
if (( ${#NSP_FILES} == 0 )); then
  print -u2 "Put the base NSP and update NSP in: $SOURCE_DIR"
  exit 2
fi
if [[ -e "$BUILD_LINK" || -L "$BUILD_LINK" ]]; then
  print -u2 "Build link already exists; remove only this link after checking it: $BUILD_LINK"
  exit 2
fi
mkdir -p "$BUILD_TARGET" "$GAME_DIR/IPAs"
ln -s "$BUILD_TARGET" "$BUILD_LINK"
cleanup() {
  if [[ -L "$BUILD_LINK" ]]; then rm -f "$BUILD_LINK"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
export DM_NVN_SHADER_DUMP="$SUPPORT_DIR/shader-dump"
python3 "$PORT_DIR/scripts/build_ipa_from_nsp.py" "$SOURCE_DIR" \
  --keys "$SOURCE_DIR/prod.keys" \
  --package v131072 \
  --profile-out "$BUILD_TARGET/profile" \
  --app-name "[AS] Ninja Gaiden Sigma" \
  --icon "$SUPPORT_DIR/app-icon.png" \
  --resource-backend nsp \
  --out "$GAME_DIR/IPAs/AS-Ninja-Gaiden-Sigma.ipa" \
  --env-file "$SUPPORT_DIR/env.txt" \
  --progress lines
