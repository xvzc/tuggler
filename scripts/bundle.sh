#!/usr/bin/env bash
# Build tile and assemble a signed dist/tile.app.
#
# Usage: scripts/bundle.sh [--install]
#   --install   also copy the bundle to ~/Applications/tile.app
#
# Environment:
#   TILE_BUNDLE_ID       bundle identifier (default io.github.xvzc.tile)
#   TILE_SIGN_IDENTITY   keychain code-signing identity (default tile-dev; create it with
#                        scripts/make-signing-cert.sh). Ad-hoc signing ('-') is refused because
#                        it changes the designated requirement on every build and resets TCC grants.
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE_ID="${TILE_BUNDLE_ID:-io.github.xvzc.tile}"
IDENTITY="${TILE_SIGN_IDENTITY:-tile-dev}"
VERSION="${TILE_VERSION:-0.1.0}"
BUILD="${TILE_BUILD:-1}"
COPYRIGHT="${TILE_COPYRIGHT:-Copyright (c) tile contributors}"

INSTALL=0
case "${1:-}" in
  "") ;;
  --install) INSTALL=1 ;;
  *) echo "usage: $0 [--install]" >&2; exit 2 ;;
esac

if [[ "$IDENTITY" == "-" ]]; then
  echo "error: ad-hoc signing ('-') is not allowed; use a stable identity." >&2
  exit 1
fi
if ! /usr/bin/security find-identity -v -p codesigning | grep -qF "\"$IDENTITY\""; then
  echo "error: code-signing identity '$IDENTITY' not found in the keychain." >&2
  echo "       Run scripts/make-signing-cert.sh first." >&2
  exit 1
fi

swift build -c release --product tile
BIN_DIR="$(swift build -c release --product tile --show-bin-path)"

APP="dist/tile.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN_DIR/tile" "$APP/Contents/MacOS/tile"

sed \
  -e "s|@BUNDLE_ID@|$BUNDLE_ID|g" \
  -e "s|@VERSION@|$VERSION|g" \
  -e "s|@BUILD@|$BUILD|g" \
  -e "s|@COPYRIGHT@|$COPYRIGHT|g" \
  Resources/Info.plist.template > "$APP/Contents/Info.plist"
/usr/bin/plutil -lint "$APP/Contents/Info.plist"

# No hardened runtime and no timestamp: the app is not notarized.
/usr/bin/codesign --force --sign "$IDENTITY" "$APP"
/usr/bin/codesign --verify --strict --verbose=2 "$APP"

REQUIREMENT="$(/usr/bin/codesign -d -r- "$APP" 2>&1)"
echo "$REQUIREMENT"
if grep -q 'cdhash' <<<"$REQUIREMENT" || ! grep -q 'certificate leaf = H"' <<<"$REQUIREMENT"; then
  echo "error: designated requirement is not bound to the certificate (expected 'certificate leaf = H\"...\"', no cdhash)." >&2
  exit 1
fi

if [[ "$INSTALL" == 1 ]]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/tile.app"
  cp -R "$APP" "$HOME/Applications/tile.app"
  echo "Installed to $HOME/Applications/tile.app"
fi
echo "Built $APP ($BUNDLE_ID)"
