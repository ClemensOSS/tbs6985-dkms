#!/bin/sh
# Stage the DKMS source tree: dkms/stage.sh DEST VERSION
# Used by install.sh (DEST=/usr/src/tbs6985-VERSION) and debian/rules.
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$1"
VERSION="$2"
[ -n "$DEST" ] && [ -n "$VERSION" ] || { echo "usage: $0 DEST VERSION" >&2; exit 1; }

mkdir -p "$DEST"
cp "$HERE"/src/*.c "$HERE"/src/*.h "$HERE"/src/SOURCES "$DEST/"
cp "$HERE/dkms/Kbuild" "$DEST/"
sed "s/@VERSION@/$VERSION/" "$HERE/dkms/dkms.conf.in" > "$DEST/dkms.conf"
