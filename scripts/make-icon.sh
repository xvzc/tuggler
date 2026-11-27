#!/usr/bin/env bash
# Render assets/icon/tuggler.icon (an Icon Composer document) into assets/icon/tuggler.icns.
#
# Needs Icon Composer in /Applications (it ships the ictool renderer). Run it after editing the icon and
# commit the .icns: scripts/bundle.sh only copies it, so builds do not need Icon Composer.
set -euo pipefail
cd "$(dirname "$0")/.."

ICTOOL="/Applications/Icon Composer.app/Contents/Executables/ictool"
SRC="assets/icon/tuggler.icon"
OUT="assets/icon/tuggler.icns"
[[ -x "$ICTOOL" ]] || { echo "error: Icon Composer not found at /Applications/Icon Composer.app." >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

"$ICTOOL" "$SRC" --export-image --output-file "$WORK/full.png" \
  --platform macOS --rendition Default --width 1024 --height 1024 --scale 1 >/dev/null
# A macOS app icon's shape is 824 points wide, centered on a transparent 1024-point canvas.
/usr/bin/sips -z 824 824 "$WORK/full.png" --out "$WORK/shape.png" >/dev/null
/usr/bin/sips -p 1024 1024 "$WORK/shape.png" --out "$WORK/padded.png" >/dev/null

SET="$WORK/tuggler.iconset"
mkdir "$SET"
for size in 16 32 128 256 512; do
  /usr/bin/sips -z "$size" "$size" "$WORK/padded.png" --out "$SET/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  /usr/bin/sips -z "$double" "$double" "$WORK/padded.png" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$SET" -o "$OUT"
echo "Wrote $OUT"
