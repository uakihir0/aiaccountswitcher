#!/bin/bash
# Usage: make-dmg.sh <path/to/App.app> <output.dmg>
# Signing/notarization (Phase 6) — set SIGN_IDENTITY / NOTARY_PROFILE to enable:
#   SIGN_IDENTITY="Developer ID Application: ..." NOTARY_PROFILE=<notarytool keychain profile>
set -euo pipefail
APP="$1"
OUT="$2"
[ -d "$APP" ] || { echo "app not found: $APP" >&2; exit 1; }

if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$OUT"
hdiutil create -volname "Codex Provider Switcher" -srcfolder "$STAGE" -ov -format UDZO "$OUT"

if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --sign "$SIGN_IDENTITY" --timestamp "$OUT"
fi
if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$OUT" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$OUT"
fi
echo "→ $OUT"
