#!/usr/bin/env bash
# Compress every *.mp4 in a folder (default: .) to 720p H.264 as <name>.compressed.mp4.
# Skips files already compressed and ones whose output exists. Usage: compress_videos [dir]
set -u
dir=${1:-.}
find "$dir" -maxdepth 1 -type f -name '*.mp4' ! -name '*.compressed.mp4' -print0 |
while IFS= read -r -d '' f; do
    out="${f%.mp4}.compressed.mp4"
    [[ -e $out ]] && continue
    ffmpeg -nostdin -i "$f" -vf "scale=-2:720" -c:v libx264 -crf 24 -preset fast -c:a aac -b:a 128k "$out"
done
