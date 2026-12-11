#!/usr/bin/env bash
# Renders the app icon from the SVG master in assets/:
#   assets/icon-app.svg   -> Resources/AppIcon.icns   (macOS app icon, via iconutil)
#
# The result is committed, so a build never needs these tools: run this only after editing the SVG.
# Needs iconutil and sips (both ship with macOS) and one SVG renderer: rsvg-convert (brew install librsvg) or, failing
# that, Google Chrome (headless), which draws the SVG's filters (blur, shadow) too.
set -euo pipefail
cd "$(dirname "$0")/.."

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
SVG=assets/icon-app.svg
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# render_master <svg> <png>: a 1024x1024 PNG with a transparent background
render_master() {
  if command -v rsvg-convert >/dev/null; then
    rsvg-convert --width 1024 --height 1024 "$1" --output "$2"
  elif [[ -x "$CHROME" ]]; then
    "$CHROME" --headless=new --disable-gpu --hide-scrollbars --default-background-color=00000000 \
      --window-size=1024,1024 --screenshot="$2" "file://$PWD/$1" >/dev/null 2>&1
  else
    echo "error: neither rsvg-convert (brew install librsvg) nor Google Chrome was found" >&2
    exit 1
  fi
  [[ -s "$2" ]] || { echo "error: the SVG was not rendered" >&2; exit 1; }
}

master="$work/master.png"
render_master "$SVG" "$master"

iconset="$work/AppIcon.iconset"
mkdir -p "$iconset"
for base in 16 32 128 256 512; do
  sips --resampleHeightWidth "$base" "$base" "$master" --out "$iconset/icon_${base}x${base}.png" >/dev/null
  sips --resampleHeightWidth "$((base * 2))" "$((base * 2))" "$master" --out "$iconset/icon_${base}x${base}@2x.png" >/dev/null
done
mkdir -p Resources
iconutil --convert icns "$iconset" --output Resources/AppIcon.icns

echo "Icon written: Resources/AppIcon.icns"
