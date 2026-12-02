#!/bin/bash
# Draw the pictures in docs/ again: the wheel (a GIF, dark and light) and the setup panel.
# Everything in them is made up; no real agent is read. Needs ffmpeg.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
BIN="$(swift build --show-bin-path)/AgentWheel"
FRAMES="$(mktemp -d)"
trap 'rm -rf "$FRAMES"' EXIT
# The wheel is 1400 points square, with its middle at 700, 700. This keeps the question above it,
# the caption below and the answer's note to the right.
CROP="crop=1080:1080:160:10,scale=720:-1:flags=lanczos"
PALETTE="split[a][b];[a]palettegen=max_colors=256[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle"
for look in dark light; do
  rm -f "$FRAMES"/*.png
  if [ "$look" = light ]; then "$BIN" --demo-frames "$FRAMES" --light; out=docs/wheel-light.gif
  else "$BIN" --demo-frames "$FRAMES"; out=docs/wheel.gif; fi
  ffmpeg -loglevel error -y -framerate 20 -i "$FRAMES/f%04d.png" -vf "$CROP,$PALETTE" -loop 0 "$out"
done
"$BIN" --snapshot-setup docs/setup.png
ls -la docs
