#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

swift build -c release

BIN="$(swift build -c release --show-bin-path)/QuickAsk"
APP="dist/QuickAsk.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/QuickAsk"
cp Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# 本地开发使用 ad-hoc 签名；正式分发时替换成 Developer ID。
codesign --force --sign - --identifier com.quickask.app "$APP"

echo "Built: $(pwd)/$APP"
echo "Run:   open \"$(pwd)/$APP\""
