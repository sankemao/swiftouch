#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/export/Swiftouch.app"
STAGE="$ROOT/build/dmg"
DMG="$ROOT/build/Swiftouch.dmg"

if [ ! -d "$APP" ]; then
  echo "找不到 $APP，请先运行 scripts/build.sh" >&2
  exit 1
fi

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

hdiutil create -volname "Swiftouch" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
echo "DMG 完成：$DMG"
