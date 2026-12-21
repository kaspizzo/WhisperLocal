#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

swift build -c release

APP="$ROOT/WhisperLocal.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

cp "$ROOT/.build/release/WhisperLocal" "$APP/Contents/MacOS/WhisperLocal"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
# Classic Mac OS-era marker that some Gatekeeper heuristics still look for to
# distinguish "an .app bundle" from "a directory with a binary inside".
printf 'APPL????' > "$APP/Contents/PkgInfo"
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

ENTITLEMENTS="$ROOT/Resources/WhisperLocal.entitlements"

# Keep the local identity stable across rebuilds. Release builds require
# Developer ID. A failed signature must never silently become ad-hoc.
DEV_ID=$(security find-identity -v -p codesigning 2>/dev/null \
    | grep -o '"Developer ID Application: [^"]*"' \
    | head -1 | tr -d '"' || true)

if [[ -z "${SIGN_IDENTITY:-}" && "${RELEASE_BUILD:-0}" != 1 ]] &&
    security find-certificate -c "WhisperLocal Dev" "$HOME/Library/Keychains/login.keychain-db" >/dev/null 2>&1; then
    echo "Signing with local identity WhisperLocal Dev"
    codesign --force --sign "WhisperLocal Dev" --options runtime \
        --timestamp=none --entitlements "$ENTITLEMENTS" "$APP"
elif [[ -n "${SIGN_IDENTITY:-$DEV_ID}" ]]; then
    echo "Signing with ${SIGN_IDENTITY:-$DEV_ID}"
    codesign --force --sign "${SIGN_IDENTITY:-$DEV_ID}" --options runtime \
        --timestamp --entitlements "$ENTITLEMENTS" "$APP"
elif [[ "${RELEASE_BUILD:-0}" == 1 ]]; then
    echo "Release builds require a Developer ID Application identity." >&2
    exit 1
else
    echo "No signing identity found. Using ad-hoc signing."
    echo "Run ./Scripts/create-dev-cert.sh for stable TCC permissions."
    codesign --force --sign - "$APP"
fi

codesign --verify --strict --deep "$APP"
echo "Built $APP"
echo "Run: open '$APP'"
