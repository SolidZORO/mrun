#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

SOURCE_PNG="$ROOT_DIR/Support/AppIcon.png"
ICONSDIR="$ROOT_DIR/Support/AppIcon.iconset"
OUTPUT_ICNS="$ROOT_DIR/Support/AppIcon.icns"

swift "$ROOT_DIR/scripts/gen-icon.swift" "$SOURCE_PNG"

rm -rf "$ICONSDIR"
mkdir -p "$ICONSDIR"

function resize_icon() {
    local size="$1"
    local name="$2"
    sips -z "$size" "$size" "$SOURCE_PNG" --out "$ICONSDIR/$name" >/dev/null
}

resize_icon 16 icon_16x16.png
resize_icon 32 icon_16x16@2x.png
resize_icon 32 icon_32x32.png
resize_icon 64 icon_32x32@2x.png
resize_icon 128 icon_128x128.png
resize_icon 256 icon_128x128@2x.png
resize_icon 256 icon_256x256.png
resize_icon 512 icon_256x256@2x.png
resize_icon 512 icon_512x512.png
resize_icon 1024 icon_512x512@2x.png

iconutil -c icns "$ICONSDIR" -o "$OUTPUT_ICNS"
rm -rf "$ICONSDIR"

echo "Generated: $OUTPUT_ICNS"
