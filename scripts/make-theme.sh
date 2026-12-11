#!/usr/bin/env bash
# Regenerates Resources/theme/ (the boot-menu theme: PNGs and the Inter bitmap font) from scripts/theme/main.swift and
# the fonts in assets/theme/fonts/. The generated files are committed, so a normal build never runs this.
#
#   scripts/make-theme.sh                              Resources/theme/ only
#   scripts/make-theme.sh --preview assets/boot-menu.png --unifont <unicode.pf2>
#       also renders the README preview; the preview draws the info line with Ventoy's own bitmap font, which is
#       Ventoy's /grub/fonts/unicode.pf2 (xz-compressed in its package; decompress it first).
set -euo pipefail
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swiftc -O -o "$work/theme" scripts/theme/main.swift

rm -rf Resources/theme
mkdir -p Resources/theme/icons Resources/theme/fonts
"$work/theme" Resources/theme assets/theme/fonts "$@"
du -sh Resources/theme
