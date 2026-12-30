#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
APP_DIR="$ROOT_DIR/dist/mrun.app"
ICON_FILE="$ROOT_DIR/Support/AppIcon.icns"

if [[ ! -f "$ICON_FILE" ]]; then
    "$ROOT_DIR/scripts/gen-icon.sh"
fi

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/MRun" "$APP_DIR/Contents/MacOS/MRun"
cp "$ROOT_DIR/Support/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ICON_FILE" "$APP_DIR/Contents/Resources/AppIcon.icns"

if [[ -n "${MRUN_VERSION:-}" ]]; then
    VERSION="${MRUN_VERSION#v}"
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP_DIR/Contents/Info.plist"
fi
if [[ -n "${MRUN_BUILD_NUMBER:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $MRUN_BUILD_NUMBER" "$APP_DIR/Contents/Info.plist"
fi

THEME_DIR="$ROOT_DIR/themes"
if [[ -d "$THEME_DIR" ]]; then
    mkdir -p "$APP_DIR/Contents/Resources/Themes"
    for theme in "$THEME_DIR"/*.terminal(N); do
        cp "$theme" "$APP_DIR/Contents/Resources/Themes/"
    done
fi

/usr/bin/codesign --force --sign - "$APP_DIR"
/usr/bin/codesign --verify --deep --strict "$APP_DIR"

echo "Built: $APP_DIR"
echo "Open:  open \"$APP_DIR\""
