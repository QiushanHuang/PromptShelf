#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="build/prompt-tour"
mkdir -p "$root/module-cache" docs/images
swiftc -parse-as-library -module-cache-path "$PWD/$root/module-cache" \
  scripts/render-prompt-tour.swift -o "$root/draw"
magick -version | grep "ImageMagick 7" > /dev/null || { echo "Use ImageMagick 7." >&2; exit 1; }

render_tour() {
  local language="$1" filename="$2"
  local out="$root/$language"
  local frames="$out/frames"
  mkdir -p "$frames"
  "$root/draw" "$frames" "$language"
  cmp "$frames/000.png" "$frames/383.png"

  # One palette for the full loop keeps unchanged pixels stable across scenes.
  magick "$frames"/{000,065,121,148,249,303,325,337}.png +append \
    -alpha off -colorspace sRGB +dither -colors 255 -unique-colors "$out/palette.png"
  # Combine identical holds without dropping their duration. Each moving step is 40 ms.
  sequence=()
  previous=
  delay=0
  for ((i=0; i<384; i++)); do
    printf -v frame '%s/%03d.png' "$frames" "$i"
    if [[ -n "$previous" ]] && ! cmp -s "$previous" "$frame"; then
      sequence+=(-delay "$delay" "$previous")
      delay=0
    fi
    delay=$((delay+4))
    if (( i==0 || i==63 )); then delay=$((delay+60)); fi
    previous="$frame"
  done
  sequence+=(-delay "$delay" "$previous")
  magick "${sequence[@]}" -alpha off +dither -remap "$out/palette.png" \
    -layers OptimizeFrame -layers OptimizeTransparency -strip -loop 0 "$out/notch-tour.gif"
  magick "$out/notch-tour.gif" -coalesce -delete 1--2 -scene 0 "$out/end-%d.png"
  magick compare -metric AE "$out/end-0.png" "$out/end-1.png" null:
  echo " seam pixels changed"
  cp "$out/notch-tour.gif" "docs/images/$filename.gif"
  cp "$frames/000.png" "docs/images/$filename.png"
}
render_tour en notch-tour-en
render_tour zh notch-tour
