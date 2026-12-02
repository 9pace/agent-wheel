#!/bin/bash
# Record the GIFs in docs/ (dark and light desk) from the running app, and draw the setup panel.
#
# The app runs as usual with `--demo`: real wheel, glass and animations, opened by Control-Option-Space,
# with made-up agents from `--fake-hc` and `--fake-herdr-app` and a made-up desktop that covers the
# screen (the sharpest one, but for the menu bar and Dock). `--demo-drive` then moves the pointer and
# clicks while ffmpeg records that screen. Nothing of your own screen or agents is in it, but leave
# the mouse and keyboard alone while it runs (about 25 seconds a GIF).
#
# Needs ffmpeg, and Screen Recording and Accessibility for the terminal it runs in.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
BIN="$(swift build --show-bin-path)/AgentWheel"
# DEMO_WORK keeps the takes and logs in a folder of your choosing; LOOKS picks dark, light or both.
WORK="${DEMO_WORK:-$(mktemp -d)}"
APP_PID=""
cleanup() {
  [ -n "$APP_PID" ] && kill "$APP_PID" 2>/dev/null || true
  [ -n "${DEMO_WORK:-}" ] || rm -rf "$WORK"
}
trap cleanup EXIT

# 1512 pixels wide, 50 frames a second (a GIF counts time in hundredths, and 50 is the most that
# browsers play at full speed). The movie's noise is smoothed out over time first, or every frame
# of a GIF differs everywhere and the file grows tenfold.
FILTER="fps=50,scale=1512:-1:flags=lanczos,hqdn3d=0:0:4:4,split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle"

for look in ${LOOKS:-dark light}; do
  DEMO="$WORK/$look"
  rm -rf "$DEMO"; mkdir -p "$DEMO"
  printf '#!/bin/sh\nexec "%s" --fake-hc "$@"\n' "$BIN" > "$DEMO/hc"
  printf '#!/bin/sh\nexec "%s" --fake-herdr-app "$@"\n' "$BIN" > "$DEMO/herdr-app"
  chmod +x "$DEMO/hc" "$DEMO/herdr-app"
  export AGENTWHEEL_DEMO="$DEMO" MOUSEHERDR_HC="$DEMO/hc" MOUSEHERDR_HERDR_APP="$DEMO/herdr-app"
  # The first few times the wheel opens it says what a click does; show that, as a newcomer sees it.
  defaults delete AgentWheel wheelOpened 2>/dev/null || true

  if [ "$look" = light ]; then "$BIN" --demo --light & else "$BIN" --demo & fi
  APP_PID=$!
  for _ in $(seq 50); do [ -f "$DEMO/capture" ] && break; sleep 0.1; done
  sleep 1.5

  # ffmpeg records at 60 frames a second (screencapture manages about 25, unevenly), losslessly,
  # cropped to the desk. It stops cleanly on SIGTERM.
  read -r SCREEN CROP < "$DEMO/capture" || true
  ffmpeg -loglevel error -y -f avfoundation -capture_cursor 1 -framerate 60 -i "Capture screen $SCREEN" \
    -vf "crop=$CROP" -c:v libx264 -preset ultrafast -qp 0 "$DEMO/take.mkv" < /dev/null &
  CAPTURE=$!
  sleep 1
  "$BIN" --demo-drive
  kill -TERM "$CAPTURE"; wait "$CAPTURE" || true
  kill "$APP_PID"; wait "$APP_PID" 2>/dev/null || true; APP_PID=""

  out=docs/wheel.gif; [ "$look" = light ] && out=docs/wheel-light.gif
  ffmpeg -loglevel error -y -ss 0.8 -i "$DEMO/take.mkv" -t "$(cat "$DEMO/length")" -vf "$FILTER" -loop 0 "$out"
done
defaults delete AgentWheel wheelOpened 2>/dev/null || true
"$BIN" --snapshot-setup docs/setup.png
ls -la docs
