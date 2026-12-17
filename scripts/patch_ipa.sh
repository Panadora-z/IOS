#!/usr/bin/env bash
# mysupermarket_ios/scripts/patch_ipa.sh
set -euo pipefail

if [ "$#" -lt 2 ]; then
    echo "Usage: $0 <input.ipa> <mysupermarket_cheat.dylib> [output.ipa]"
    exit 1
fi

INPUT_IPA="$1"
DYLIB_PATH="$2"
OUTPUT_IPA="${3:-MySupermarket_1.6.3_mod.ipa}"

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

unzip -q "$INPUT_IPA" -d "$WORKDIR"

APP_DIR="$(find "$WORKDIR/Payload" -maxdepth 1 -name '*.app' | head -n 1)"
if [ -z "$APP_DIR" ]; then
    echo "Error: .app bundle not found inside IPA"
    exit 1
fi

APP_NAME="$(basename "$APP_DIR" .app)"
APP_BIN="$APP_DIR/$APP_NAME"
mkdir -p "$APP_DIR/Frameworks"
cp "$DYLIB_PATH" "$APP_DIR/Frameworks/mysupermarket_cheat.dylib"

if command -v install_name_tool >/dev/null 2>&1; then
    install_name_tool -id "@executable_path/Frameworks/mysupermarket_cheat.dylib" "$APP_DIR/Frameworks/mysupermarket_cheat.dylib"
fi

if ! command -v insert_dylib >/dev/null 2>&1; then
    echo "Error: insert_dylib not found in PATH"
    exit 1
fi

insert_dylib --strip-codesig --all-yes --inplace "@executable_path/Frameworks/mysupermarket_cheat.dylib" "$APP_BIN"

rm -rf "$APP_DIR/_CodeSignature"
if command -v ldid >/dev/null 2>&1; then
    ldid -S "$APP_DIR/Frameworks/mysupermarket_cheat.dylib"
    ldid -S "$APP_BIN"
fi

(cd "$WORKDIR" && zip -qry "$OLDPWD/$OUTPUT_IPA" Payload)
echo "Created: $OUTPUT_IPA"
