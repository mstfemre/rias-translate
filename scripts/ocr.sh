#!/bin/bash
# Pick a screen area, read its text. Prints the pointer as "x, y", then the text.
# Exits 3 when the pick is cancelled.
set -o pipefail
export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}" PATH="${OMARCHY_PATH:-/usr/share/omarchy}/bin:$PATH"

picked=$(omarchy-capture-region region --keep-freeze)
freeze=${picked%%$'\n'*}
trap '[[ $freeze =~ ^[0-9]+$ ]] && kill "$freeze" 2>/dev/null' EXIT
[[ $picked == *$'\n'* ]] || exit 3
area=${picked#*$'\n'}
[[ $area =~ ^-?[0-9]+,-?[0-9]+\ ([0-9]+)x([0-9]+)$ ]] || exit 3
(( BASH_REMATCH[1] >= 8 && BASH_REMATCH[2] >= 8 )) || exit 3

hyprctl cursorpos
shot=$(mktemp -p "${XDG_RUNTIME_DIR:-/tmp}" rias-ocr-XXXXXX.png)
trap 'rm -f "$shot"; [[ $freeze =~ ^[0-9]+$ ]] && kill "$freeze" 2>/dev/null' EXIT
grim -g "$area" "$shot" || exit 1
kill "$freeze" 2>/dev/null
# Tesseract wants dark text on a light ground, about three times screen size.
dark=$(magick "$shot" -colorspace Gray -format '%[fx:mean<0.5]' info:)
args=(-colorspace Gray -resize 300%)
[[ $dark == 1 ]] && args+=(-negate)
magick "$shot" "${args[@]}" -normalize png:- |
  tesseract stdin stdout --oem 1 --psm 6 -l eng --dpi 300 2>/dev/null | tr -d '\f' |
  # Lines wrapped on screen are one sentence; a blank line stays a paragraph.
  awk 'BEGIN { RS=""; ORS="\n\n" } { gsub(/-\n/, "-"); gsub(/[ \t]*\n[ \t]*/, " "); print }' | head -c 20000
