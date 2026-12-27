#!/bin/bash
# Makes the README's moving pictures: assets/art/loops/*.webp
#
#   tools/make_loops.sh <"Silicon Squad Installer.app", for its two pages>
#
# Every loop is 2.64 seconds long and ends where it begins. The still versions next to the folder are
# for people who asked their system for less motion. Needs img2webp (brew install webp).
set -euo pipefail
APP="$1"; HERE="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK:?}"' EXIT
clang -O2 -fno-objc-arc -w -framework Foundation -framework CoreGraphics -framework CoreText -framework ImageIO "$HERE/tools/readme_art.m" -o "$WORK/draw"
for x in banner tiles chart settings divider download; do "$WORK/draw" "$WORK/$x" $x 48 > /dev/null & done
"$APP/Contents/MacOS/Silicon Squad Installer" --loops "$WORK/a" 48 2.64 & "$APP/Contents/MacOS/Silicon Squad Installer" --loops "$WORK/b" 32 2.64 &
wait
mv "$WORK/a/installer-feed" "$WORK/b/installer-build" "$WORK/"
mkdir -p "$HERE/assets/art/loops"
for x in banner tiles chart settings divider download installer-feed installer-build; do
	n=$(ls "$WORK/$x" | wc -l)
	img2webp -loop 0 -min_size -lossless -m 6 -d $((2640 / n)) "$WORK/$x"/*/"$x.png" -o "$HERE/assets/art/loops/$x.webp" > /dev/null 2>&1 &
done
wait
ls -l "$HERE/assets/art/loops" | awk 'NR > 1 { print $5, $9 }'
