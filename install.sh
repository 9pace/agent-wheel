#!/bin/bash
# Build AgentWheel.app from this checkout, sign it, put it in ~/Applications and open it.
#
#   ./install.sh              build, sign, install and open
#   ./install.sh --build      build and sign dist/AgentWheel.app only
#   ./install.sh --uninstall  quit the app and remove it and its settings
#
# SIGNING=adhoc signs without a certificate. That is enough to try a build, but macOS then
# forgets the Accessibility permission at every rebuild.
set -euo pipefail
cd "$(dirname "$0")"

NAME=AgentWheel
# macOS ties the Accessibility permission to this identifier and the signing certificate.
BUNDLE_ID="${BUNDLE_ID:-io.github.9pace.agent-wheel}"
SIGNING="${SIGNING:-local}"
DEST="$HOME/Applications/$NAME.app"
APP="dist/$NAME.app"

# Ask the running copy to quit, the way the Dock would, and wait for it to go.
quit_running() {
  pgrep -x "$NAME" >/dev/null || return 0
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for ((i = 0; i < 50; i++)); do pgrep -x "$NAME" >/dev/null || return 0; sleep 0.2; done
  echo "$NAME has not quit. Quit it, then run this again." >&2
  exit 1
}

if [ "${1:-}" = "--uninstall" ]; then
  quit_running
  rm -rf "$DEST" "$HOME/.config/agent-wheel"
  echo "removed $DEST and ~/.config/agent-wheel"
  echo "To drop its Accessibility entry too: tccutil reset Accessibility $BUNDLE_ID"
  exit 0
fi

case "$SIGNING" in local|adhoc) ;; *) echo "SIGNING must be local or adhoc." >&2; exit 2 ;; esac
if [[ ! "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]]; then
  echo "BUNDLE_ID must be a reverse-domain identifier." >&2; exit 2
fi

swift build -c release
BIN="$(swift build -c release --show-bin-path)/$NAME"
[ -x "$BIN" ] || { echo "The build did not produce $NAME." >&2; exit 1; }

# Which build this is, for --version and the log: the commit, with a + when files had been changed since.
COMMIT="$(git rev-parse --short HEAD 2>/dev/null || true)"
BRANCH="$(git symbolic-ref --short -q HEAD 2>/dev/null || true)"
if [ -n "$COMMIT" ] && [ -n "$(git status --porcelain --untracked-files=no 2>/dev/null || true)" ]; then COMMIT="$COMMIT+"; fi
[[ "$COMMIT" =~ ^[0-9a-f]+\+?$ ]] || COMMIT=""
[[ "$BRANCH" =~ ^[A-Za-z0-9._/-]+$ ]] || BRANCH=""
VERSION="$(tr -d '[:space:]' < VERSION)"

ICON="Resources/AppIcon.png"
[ -s "$ICON" ] || { echo "Missing $ICON. Draw it again with: swift run $NAME --icon $ICON" >&2; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"

# The icon, in every size macOS asks for, from the one picture.
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$ICON" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$ICON" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET")"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>Agent Wheel</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>AgentWheelCommit</key><string>$COMMIT</string>
  <key>AgentWheelBranch</key><string>$BRANCH</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

if [ "$SIGNING" = adhoc ]; then
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
else
  # One certificate, made the first time and kept in signing/ (not committed), so that macOS
  # sees every rebuild as the same app and keeps its permission. It is not an Apple Developer ID.
  KC="$PWD/signing/agent-wheel.keychain-db"
  mkdir -p signing
  chmod 700 signing
  if [ ! -f "$KC" ]; then
    (
      umask 077
      cd signing
      trap 'rm -f key.pem id.p12' EXIT
      openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout key.pem -out cert.pem \
        -subj "/CN=AgentWheel Local Signing" \
        -addext "keyUsage=critical,digitalSignature" -addext "extendedKeyUsage=critical,codeSigning"
      openssl pkcs12 -export -inkey key.pem -in cert.pem -out id.p12 -passout pass:agentwheel \
        -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1
      security create-keychain -p agentwheel "$KC"
      security set-keychain-settings "$KC"
      security unlock-keychain -p agentwheel "$KC"
      security import id.p12 -k "$KC" -P agentwheel -T /usr/bin/codesign >/dev/null
      security set-key-partition-list -S apple-tool:,apple: -s -k agentwheel "$KC" >/dev/null
    )
  fi
  # codesign finds the certificate only while its keychain is on the search list. Left there,
  # the keychain is locked after a restart and macOS asks for its password whenever anything
  # reads the list. So it is listed only while signing, and the list is put back as it was.
  KEYCHAINS=()
  while IFS= read -r line; do
    keychain="${line#*\"}"; keychain="${keychain%\"*}"
    [ -n "$keychain" ] && [ "$keychain" != "$KC" ] && KEYCHAINS+=("$keychain")
  done <<< "$(security list-keychains -d user)"
  if [ "${#KEYCHAINS[@]}" -eq 0 ]; then
    keychain="$(security login-keychain)"; keychain="${keychain#*\"}"
    KEYCHAINS=("${keychain%\"*}")
  fi
  unlist_keychain() { security list-keychains -d user -s "${KEYCHAINS[@]}"; }
  trap unlist_keychain EXIT
  security list-keychains -d user -s "${KEYCHAINS[@]}" "$KC"
  security unlock-keychain -p agentwheel "$KC"
  CERT=$(security find-certificate -Z "$KC" | awk '/SHA-1 hash:/ {print $NF; exit}')
  [[ "$CERT" =~ ^[0-9A-Fa-f]{40}$ ]] || { echo "No signing certificate in $KC." >&2; exit 1; }
  codesign --force --keychain "$KC" --sign "$CERT" --identifier "$BUNDLE_ID" "$APP"
  unlist_keychain
  trap - EXIT
fi
codesign --verify --strict "$APP"
echo "built $APP"
[ "${1:-}" = "--build" ] && exit 0

quit_running
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
ditto "$APP" "$DEST"
open "$DEST"
echo "installed and started $DEST"
