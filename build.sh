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

# 本机若存在自签名 Code Signing 证书 "QuickAsk Dev"，就用它固定 App 身份；
# 否则回退到 ad-hoc 签名（CI 或没有证书的机器）。
SIGN_IDENTITY="${QUICKASK_SIGN_IDENTITY:-QuickAsk Dev}"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$SIGN_IDENTITY\""; then
  codesign --force --sign "$SIGN_IDENTITY" --identifier com.quickask.app "$APP"
  echo "Signed with identity: $SIGN_IDENTITY"
else
  echo "warning: signing identity '$SIGN_IDENTITY' not found; falling back to ad-hoc"
  codesign --force --sign - --identifier com.quickask.app "$APP"
fi

echo "Built: $(pwd)/$APP"
echo "Run:   open \"$(pwd)/$APP\""
