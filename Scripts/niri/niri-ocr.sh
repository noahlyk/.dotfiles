#!/bin/bash
# Select a region, read its text, put the text on the clipboard.
#
# With a file argument (niri's `screenshot-then`) it reads that image. Without one
# it asks niri for a screenshot itself and waits for that file to be complete.

set -u -o pipefail

fail() {
    notify-send "OCR failed" "$1"
    exit 1
}

work=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/ocr.XXXXXX") || fail "no temp folder"
trap 'rm -rf -- "$work"' EXIT

if [ $# -ge 1 ]; then
    shot=$1
else
    shot=$work/shot.png
    niri msg action screenshot --path "$shot" || fail "niri screenshot failed"
    # A finished PNG ends in an IEND chunk. Give up quietly if the selection was cancelled.
    for _ in $(seq 1200); do
        tail -c 12 "$shot" 2>/dev/null | grep -q IEND && break
        sleep 0.05
    done
    tail -c 12 "$shot" 2>/dev/null | grep -q IEND || exit 0
fi

# A selection of one flat colour has nothing to read (and tesseract invents letters for it).
spread=$(magick "$shot" -colorspace Gray -format '%[fx:standard_deviation]' info:) || fail "cannot read the screenshot"
awk -v s="$spread" 'BEGIN { exit !(s < 0.01) }' && fail "no text found in that selection"

# Tesseract wants large dark text on a light background with a little margin.
mean=$(magick "$shot" -colorspace Gray -format '%[fx:mean]' info:) || fail "cannot read the screenshot"
invert=()
awk -v m="$mean" 'BEGIN { exit !(m < 0.5) }' && invert=(-negate)
magick "$shot" -colorspace Gray "${invert[@]}" -resize 300% -contrast-stretch 0% \
    -sharpen 0x1.0 -bordercolor white -border 30 "$work/clean.png" || fail "image clean-up failed"

# Page layout first; a single block or line catches the small selections it misses.
text=""
for mode in 3 6 7; do
    text=$(tesseract "$work/clean.png" stdout -l eng --oem 1 --psm "$mode" --dpi 300 2>/dev/null)
    [[ "$text" =~ [[:alnum:]] ]] && break
done
[[ "$text" =~ [^[:space:]] ]] || fail "no text found in that selection"

printf '%s' "$text" | dms cl copy || fail "could not copy to the clipboard"
