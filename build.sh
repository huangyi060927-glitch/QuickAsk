#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

APP="dist/QuickAsk.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# 默认构建 Universal（arm64 + x86_64）。只想快速构建本机架构时设置
# QUICKASK_FAST_BUILD=1。
if [ "${QUICKASK_FAST_BUILD:-0}" = "1" ]; then
  swift build -c release
  cp "$(swift build -c release --show-bin-path)/QuickAsk" "$APP/Contents/MacOS/QuickAsk"
else
  if swift build -c release --arch arm64 && swift build -c release --arch x86_64; then
    ARM64_BIN="$(swift build -c release --arch arm64 --show-bin-path)/QuickAsk"
    X86_64_BIN="$(swift build -c release --arch x86_64 --show-bin-path)/QuickAsk"
    lipo -create "$ARM64_BIN" "$X86_64_BIN" -output "$APP/Contents/MacOS/QuickAsk"
    chmod +x "$APP/Contents/MacOS/QuickAsk"
    echo "Created universal binary"
  else
    echo "warning: universal build failed; falling back to host architecture"
    swift build -c release
    cp "$(swift build -c release --show-bin-path)/QuickAsk" "$APP/Contents/MacOS/QuickAsk"
  fi
fi

cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE "$APP/Contents/Resources/LICENSE"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# 本机若存在自签名 Code Signing 证书 "QuickAsk Dev"，就用它固定 App 身份；
# 否则回退到 ad-hoc 签名（CI 或没有证书的机器）。
# 也可以用 QUICKASK_SIGN_IDENTITY=- 显式强制 ad-hoc 签名（发布流水线使用）。
SIGN_IDENTITY="${QUICKASK_SIGN_IDENTITY:-QuickAsk Dev}"
if [ "$SIGN_IDENTITY" = "-" ]; then
  codesign --force --sign - --identifier com.quickask.app "$APP"
  echo "Signed ad-hoc"
elif security find-identity -p codesigning 2>/dev/null | grep -q "\"$SIGN_IDENTITY\""; then
  codesign --force --sign "$SIGN_IDENTITY" --identifier com.quickask.app "$APP"
  echo "Signed with identity: $SIGN_IDENTITY"
else
  echo "warning: signing identity '$SIGN_IDENTITY' not found; falling back to ad-hoc"
  codesign --force --sign - --identifier com.quickask.app "$APP"
fi

codesign --verify --deep --strict --verbose=2 "$APP"

echo "Built: $(pwd)/$APP"
echo "Run:   open \"$(pwd)/$APP\""
