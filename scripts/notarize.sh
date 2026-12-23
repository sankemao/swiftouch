#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DMG="${1:-$ROOT/build/Swiftouch.dmg}"
PROFILE="${NOTARY_PROFILE:-swiftouch-notary}"

if [ ! -f "$DMG" ]; then
  echo "找不到 $DMG，请先运行 scripts/make-dmg.sh" >&2
  exit 1
fi

xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
xcrun spctl -a -vv "$DMG"
