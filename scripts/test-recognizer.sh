#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="${SDKROOT_PATH:-/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk}"
OUT="${TMPDIR:-/tmp}/swiftouch-recognizer-tests"

swiftc \
  -target arm64-apple-macosx13.0 \
  -sdk "$SDK" \
  "$ROOT/Swiftouch/Core/Gesture.swift" \
  "$ROOT/Swiftouch/Core/GestureAction.swift" \
  "$ROOT/Swiftouch/Core/MouseStroke.swift" \
  "$ROOT/Swiftouch/Core/MouseStrokeRecognizer.swift" \
  "$ROOT/Swiftouch/Core/TouchFrame.swift" \
  "$ROOT/Swiftouch/Core/GestureRecognizer.swift" \
  "$ROOT/Tests/main.swift" \
  -o "$OUT"

"$OUT"
