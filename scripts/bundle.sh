#!/usr/bin/env bash
# Build tuggler and assemble a signed dist/tuggler.app.
#
# Usage: scripts/bundle.sh [--install] [--universal] [--zip]
#   --install     also copy the bundle to ~/Applications/tuggler.app
#   --universal   build arm64 and x86_64 separately and merge them with lipo (default: this Mac's arch)
#   --zip         also write dist/tuggler-<version>.zip and its .sha256 for a release
#
# Environment:
#   TUGGLER_BUNDLE_ID       bundle identifier (default io.github.xvzc.tuggler.dev, so a local build
#                           keeps its own TCC grants apart from a release's io.github.xvzc.tuggler)
#   TUGGLER_SIGN_IDENTITY   keychain code-signing identity (default tuggler-dev; create it with
#                           scripts/make-signing-cert.sh). Ad-hoc signing ('-') is refused because
#                           it changes the designated requirement on every build and resets TCC grants.
#   TUGGLER_VERSION         CFBundleShortVersionString and the zip's name (default: version.txt,
#                           which release-please updates on each release)
#   TUGGLER_BUILD           CFBundleVersion (default 1)
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE_ID="${TUGGLER_BUNDLE_ID:-io.github.xvzc.tuggler.dev}"
IDENTITY="${TUGGLER_SIGN_IDENTITY:-tuggler-dev}"
VERSION="${TUGGLER_VERSION:-$(<version.txt)}"
BUILD="${TUGGLER_BUILD:-1}"
COPYRIGHT="${TUGGLER_COPYRIGHT:-Copyright (c) tuggler contributors}"

INSTALL=0
UNIVERSAL=0
ZIP=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --universal) UNIVERSAL=1 ;;
    --zip) ZIP=1 ;;
    *) echo "usage: $0 [--install] [--universal] [--zip]" >&2; exit 2 ;;
  esac
done

if [[ "$IDENTITY" == "-" ]]; then
  echo "error: ad-hoc signing ('-') is not allowed; use a stable identity." >&2
  exit 1
fi
if ! /usr/bin/security find-identity -v -p codesigning | grep -qF "\"$IDENTITY\""; then
  echo "error: code-signing identity '$IDENTITY' not found in the keychain." >&2
  echo "       Run scripts/make-signing-cert.sh first." >&2
  exit 1
fi

APP="dist/tuggler.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [[ "$UNIVERSAL" == 1 ]]; then
  # One build per arch: a multi-arch `swift build` needs Xcode's build system, which the Command Line
  # Tools lack.
  SLICES=()
  for ARCH in arm64 x86_64; do
    swift build -c release --product tuggler --arch "$ARCH"
    SLICES+=("$(swift build -c release --product tuggler --arch "$ARCH" --show-bin-path)/tuggler")
  done
  /usr/bin/lipo -create "${SLICES[@]}" -output "$APP/Contents/MacOS/tuggler"
else
  swift build -c release --product tuggler
  cp "$(swift build -c release --product tuggler --show-bin-path)/tuggler" "$APP/Contents/MacOS/tuggler"
fi
/usr/bin/lipo -info "$APP/Contents/MacOS/tuggler"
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

if [[ "$ZIP" == 1 ]]; then
  ZIP_PATH="dist/tuggler-$VERSION.zip"
  rm -f "$ZIP_PATH" "$ZIP_PATH.sha256"
  # ditto keeps the bundle's symlinks, extended attributes and signature intact.
  /usr/bin/ditto -c -k --keepParent "$APP" "$ZIP_PATH"
  (cd dist && /usr/bin/shasum -a 256 "tuggler-$VERSION.zip" > "tuggler-$VERSION.zip.sha256")
  echo "Packaged $ZIP_PATH"
fi

if [[ "$INSTALL" == 1 ]]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/tuggler.app"
  cp -R "$APP" "$HOME/Applications/tuggler.app"
  echo "Installed to $HOME/Applications/tuggler.app"
fi
echo "Built $APP ($BUNDLE_ID)"
