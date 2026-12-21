#!/usr/bin/env bash
# Build the app and install it into /Applications.
# Run again any time you change source code.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

"$ROOT/Scripts/make-app-bundle.sh"

TARGET="/Applications/WhisperLocal Fork.app"
if [[ -e "$TARGET" ]] && [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$TARGET/Contents/Info.plist")" != "io.github.kaspizzo.WhisperLocal" ]]; then
    echo "Another application occupies $TARGET. Installation stopped." >&2
    exit 1
fi

# Stop any running instance so we can replace the binary cleanly.
pkill -f "^/Applications/WhisperLocal Fork[.]app/Contents/MacOS/WhisperLocal( |$)" || true
sleep 0.3

echo "Installing to $TARGET"
if [[ -e "$TARGET" ]]; then /usr/bin/trash "$TARGET"; fi
cp -R "$ROOT/WhisperLocal.app" "$TARGET"

# Codesign survives the copy because the signature lives inside the bundle,
# but re-verify to make sure /Applications/WhisperLocal.app is well-formed.
codesign --verify --verbose=1 "$TARGET" 2>&1 | tail -3

echo ""
echo "Installed."
echo "Launch with open '$TARGET'"
echo "Enable Launch at login: open the app → menu bar icon → Settings → Startup."
