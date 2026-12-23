#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/Swiftouch.xcodeproj"
SCHEME="Swiftouch"
CONFIG="${CONFIG:-Release}"
BUILD_DIR="$ROOT/build"
ARCHIVE="$BUILD_DIR/Swiftouch.xcarchive"
EXPORT="$BUILD_DIR/export"

# 若 xcode-select 仍指向 CommandLineTools，自动改用已安装的 Xcode。
if ! xcodebuild -version >/dev/null 2>&1; then
  if [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  fi
fi

# 受限环境无法启动 Swift 编译器插件沙箱时，可用 OTHER_SWIFT_FLAGS=-disable-sandbox。
SWIFT_FLAGS_ARGS=()
if [ -n "${OTHER_SWIFT_FLAGS:-}" ]; then
  SWIFT_FLAGS_ARGS=(OTHER_SWIFT_FLAGS="$OTHER_SWIFT_FLAGS")
fi

mkdir -p "$BUILD_DIR"
rm -rf "$ARCHIVE" "$EXPORT"

SIGNING_COUNT="$(security find-identity -v -p codesigning 2>/dev/null | grep -c '"' || true)"

if [ "$SIGNING_COUNT" -eq 0 ]; then
  echo "未找到 Developer ID 证书，使用本地稳定自签名构建测试版（无法公证）。"
  # shellcheck source=local-signing.sh
  source "$ROOT/scripts/local-signing.sh"
  setup_local_signing
  xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIG" \
    -destination 'platform=macOS' build \
    CODE_SIGNING_ALLOWED=NO \
    CONFIGURATION_BUILD_DIR="$EXPORT" \
    "${SWIFT_FLAGS_ARGS[@]}"
  codesign --force --deep --sign "$LOCAL_SIGN_IDENTITY" \
    --keychain "$LOCAL_SIGN_KEYCHAIN" "$EXPORT/Swiftouch.app"
else
  xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIG" \
    -archivePath "$ARCHIVE" clean archive "${SWIFT_FLAGS_ARGS[@]}"

  xcodebuild -exportArchive \
    -archivePath "$ARCHIVE" \
    -exportPath "$EXPORT" \
    -exportOptionsPlist "$ROOT/exportOptions.plist"
fi

echo "导出完成：$EXPORT/Swiftouch.app"
