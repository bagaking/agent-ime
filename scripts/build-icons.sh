#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ASSETS_DIR="$ROOT/macos/AgentIME/Assets"
RESOURCES_DIR="$ROOT/macos/AgentIME/Resources"
APP_ICON_SVG="$ASSETS_DIR/AgentIME.svg"
MENU_ICON_SVG="$ASSETS_DIR/AgentIMEMenu.svg"
APP_ICONSET="$RESOURCES_DIR/AgentIME.iconset"
APP_ICNS="$RESOURCES_DIR/AgentIME.icns"
MENU_ICON_1X="$RESOURCES_DIR/AgentIMEMenu.png"
MENU_ICON_2X="$RESOURCES_DIR/AgentIMEMenu@2x.png"
MENU_TIFF="$RESOURCES_DIR/AgentIMEMenu.tiff"

usage() {
  cat <<'EOF'
Usage: ./scripts/build-icons.sh

Render AgentIME SVG icon sources into macOS app and input menu icon assets.
Requires rsvg-convert, iconutil, and tiffutil.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -ne 0 ]]; then
  usage >&2
  exit 64
fi

for tool in rsvg-convert iconutil tiffutil sips; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Missing required tool: $tool" >&2
    exit 1
  fi
done

if [[ ! -f "$APP_ICON_SVG" ]]; then
  echo "Missing app icon source: $APP_ICON_SVG" >&2
  exit 1
fi

if [[ ! -f "$MENU_ICON_SVG" ]]; then
  echo "Missing menu icon source: $MENU_ICON_SVG" >&2
  exit 1
fi

rm -rf "$APP_ICONSET"
mkdir -p "$APP_ICONSET" "$RESOURCES_DIR"

render_png() {
  local source="$1"
  local size="$2"
  local output="$3"

  rsvg-convert \
    --width "$size" \
    --height "$size" \
    --keep-aspect-ratio \
    --format png \
    --output "$output" \
    "$source"
}

render_png "$APP_ICON_SVG" 16 "$APP_ICONSET/icon_16x16.png"
render_png "$APP_ICON_SVG" 32 "$APP_ICONSET/icon_16x16@2x.png"
render_png "$APP_ICON_SVG" 32 "$APP_ICONSET/icon_32x32.png"
render_png "$APP_ICON_SVG" 64 "$APP_ICONSET/icon_32x32@2x.png"
render_png "$APP_ICON_SVG" 128 "$APP_ICONSET/icon_128x128.png"
render_png "$APP_ICON_SVG" 256 "$APP_ICONSET/icon_128x128@2x.png"
render_png "$APP_ICON_SVG" 256 "$APP_ICONSET/icon_256x256.png"
render_png "$APP_ICON_SVG" 512 "$APP_ICONSET/icon_256x256@2x.png"
render_png "$APP_ICON_SVG" 512 "$APP_ICONSET/icon_512x512.png"
render_png "$APP_ICON_SVG" 1024 "$APP_ICONSET/icon_512x512@2x.png"
iconutil -c icns "$APP_ICONSET" -o "$APP_ICNS"

render_png "$MENU_ICON_SVG" 16 "$MENU_ICON_1X"
render_png "$MENU_ICON_SVG" 32 "$MENU_ICON_2X"
tiffutil -cathidpicheck "$MENU_ICON_1X" "$MENU_ICON_2X" -out "$MENU_TIFF"

rm -rf "$APP_ICONSET" "$MENU_ICON_1X" "$MENU_ICON_2X"

sips -g pixelWidth -g pixelHeight "$APP_ICNS" "$MENU_TIFF" >/dev/null

echo "Built icons:"
echo "  $APP_ICNS"
echo "  $MENU_TIFF"
