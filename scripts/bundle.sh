#!/usr/bin/env bash
# Build tuggler and assemble a signed dist/tuggler.app.
#
# Usage: scripts/bundle.sh [--install]
#   --install   also copy the bundle to ~/Applications/tuggler.app
#
# Environment:
#   TUGGLER_BUNDLE_ID       bundle identifier (default io.github.xvzc.tuggler.dev, so a local build
#                           keeps its own TCC grants apart from a release's io.github.xvzc.tuggler)
#   TUGGLER_SIGN_IDENTITY   keychain code-signing identity (default tuggler-dev; create it with
#                           scripts/make-signing-cert.sh). Ad-hoc signing ('-') is refused because
#                           it changes the designated requirement on every build and resets TCC grants.
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE_ID="${TUGGLER_BUNDLE_ID:-io.github.xvzc.tuggler.dev}"
IDENTITY="${TUGGLER_SIGN_IDENTITY:-tuggler-dev}"
VERSION="${TUGGLER_VERSION:-0.1.0}"
BUILD="${TUGGLER_BUILD:-1}"
COPYRIGHT="${TUGGLER_COPYRIGHT:-Copyright (c) tuggler contributors}"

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

swift build -c release --product tuggler
BIN_DIR="$(swift build -c release --product tuggler --show-bin-path)"

APP="dist/tuggler.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/tuggler" "$APP/Contents/MacOS/tuggler"
# Rendered from assets/icon/tuggler.icon by scripts/make-icon.sh.
cp assets/icon/tuggler.icns "$APP/Contents/Resources/AppIcon.icns"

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
  rm -rf "$HOME/Applications/tuggler.app"
  cp -R "$APP" "$HOME/Applications/tuggler.app"
  echo "Installed to $HOME/Applications/tuggler.app"
fi
echo "Built $APP ($BUNDLE_ID)"
