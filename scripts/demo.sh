#!/bin/bash
# Draw the pictures in docs/ again: the wheel (a GIF) and the setup panel.
# Everything in them is made up; no real agent is read. Needs ffmpeg.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
BIN="$(swift build --show-bin-path)/AgentWheel"
FRAMES="$(mktemp -d)"
trap 'rm -rf "$FRAMES"' EXIT
"$BIN" --snapshot-ring "$FRAMES/f01.png" --highlight none
"$BIN" --snapshot-ring "$FRAMES/f02.png" --highlight 1
"$BIN" --snapshot-ring "$FRAMES/f03.png" --highlight 3
"$BIN" --snapshot-ring "$FRAMES/f04.png" --highlight 4
"$BIN" --snapshot-ring "$FRAMES/f05.png" --highlight 0
"$BIN" --snapshot-ring "$FRAMES/f06.png" --highlight 0 --hover 0
"$BIN" --snapshot-ring "$FRAMES/f07.png" --highlight 0 --hover 0 --sent 0
cp "$FRAMES/f07.png" "$FRAMES/f08.png"
CROP="crop=920:1090:320:10,scale=720:-1:flags=lanczos"
ffmpeg -loglevel error -y -framerate 1/1.2 -i "$FRAMES/f%02d.png" \
  -vf "$CROP,split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=bayer:bayer_scale=4" -loop 0 docs/wheel.gif
"$BIN" --snapshot-setup docs/setup.png
ls -la docs
