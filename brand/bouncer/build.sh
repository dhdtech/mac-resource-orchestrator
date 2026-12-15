#!/usr/bin/env bash
# Rebuilds every raster asset and the macOS .icns from the SVG masters.
# Requires: macOS (sips, iconutil) + Google Chrome (headless rendering). Override CHROME=... if needed.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SVG="$ROOT/svg"
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"

if [[ ! -x "$CHROME" ]]; then
  echo "Chrome not found at: $CHROME (set CHROME=/path/to/chrome)" >&2
  exit 1
fi

# render <svg-path> <out-png> <width> <height> [device-scale-factor]
render() {
  local src="$1" out="$2" w="$3" h="$4" scale="${5:-1}"
  local tmp
  tmp="$(mktemp -d)"
  cat > "$tmp/r.html" <<HTML
<!doctype html><html><head><meta charset="utf-8">
<style>html,body{margin:0;padding:0;background:transparent;overflow:hidden}
img{display:block;width:${w}px;height:${h}px}</style></head>
<body><img src="file://${src}"></body></html>
HTML
  mkdir -p "$(dirname "$out")"
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars \
    --default-background-color=00000000 --force-device-scale-factor="$scale" \
    --window-size="$w,$h" --screenshot="$out" "file://$tmp/r.html" >/dev/null 2>&1
  rm -rf "$tmp"
  echo "  built ${out#$ROOT/}"
}

echo "▸ App icon"
render "$SVG/bouncer-icon.svg" "$ROOT/app-icon/icon-1024.png" 1024 1024

ICONSET="$ROOT/app-icon/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for entry in \
  "16 icon_16x16.png" "32 icon_16x16@2x.png" \
  "32 icon_32x32.png" "64 icon_32x32@2x.png" \
  "128 icon_128x128.png" "256 icon_128x128@2x.png" \
  "256 icon_256x256.png" "512 icon_256x256@2x.png" \
  "512 icon_512x512.png" "1024 icon_512x512@2x.png"; do
  set -- $entry
  sips -z "$1" "$1" "$ROOT/app-icon/icon-1024.png" --out "$ICONSET/$2" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$ROOT/app-icon/AppIcon.icns"
echo "  built app-icon/AppIcon.icns"

echo "▸ Menu bar glyphs (18pt @1x/@2x/@3x)"
for s in 1 2 3; do
  render "$SVG/bouncer-menubar-template.svg" "$ROOT/menubar/bouncer-template-18@${s}x.png" 18 18 "$s"
  render "$SVG/bouncer-menubar-color.svg" "$ROOT/menubar/bouncer-color-18@${s}x.png" 18 18 "$s"
done

echo "▸ Lockup"
render "$SVG/bouncer-lockup-horizontal.svg" "$ROOT/lockup-horizontal.png" 760 160

echo "▸ GitHub"
render "$SVG/github-avatar.svg" "$ROOT/github/avatar-1024.png" 1024 1024
render "$SVG/github-social-preview.svg" "$ROOT/github/social-preview-1280x640.png" 1280 640
render "$SVG/readme-banner.svg" "$ROOT/github/readme-banner-1280x320.png" 1280 320

echo "▸ Advertising"
render "$SVG/ad-square.svg" "$ROOT/ads/square-1080x1080.png" 1080 1080
render "$SVG/ad-story.svg" "$ROOT/ads/story-1080x1920.png" 1080 1920
render "$SVG/ad-wide.svg" "$ROOT/ads/wide-1200x628.png" 1200 628

echo "Done."
