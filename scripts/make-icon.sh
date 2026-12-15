#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

swift scripts/make-icon.swift "$TMP_DIR/icon_1024.png"

ICONSET="$TMP_DIR/AppIcon.iconset"
mkdir -p "$ICONSET" Resources
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$TMP_DIR/icon_1024.png" \
    --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  doubled=$((size * 2))
  sips -z "$doubled" "$doubled" "$TMP_DIR/icon_1024.png" \
    --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns

echo "Generated Resources/AppIcon.icns"
