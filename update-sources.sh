#!/bin/sh
# Rebuild src/ from the upstream checkouts and apply patches/ on top.
#
#   ./update-sources.sh            copy upstream files, then apply patches
#   ./update-sources.sh --pristine copy upstream files only (to refresh patches)
#
# Upstream checkouts, created and updated by fetch-upstream.sh:
#   ../linux-saa716x  s-moch/linux-saa716x, branch saa716x-<kernel series>
#   ../linux_media    tbsdtv/linux_media, branch latest
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
SAA="${SAA716X_SRC:-$HERE/../linux-saa716x}"
TBS="${TBS_SRC:-$HERE/../linux_media}"
OUT="$HERE/src"

. "$HERE/upstream-files"

copy() { # copy ROOT FILES...
	root=$1; shift
	for f in $(cd "$root" && echo $*); do
		[ -f "$root/$f" ] || { echo "missing $root/$f" >&2; exit 1; }
		cp "$root/$f" "$OUT/"
	done
}

rev() { git -C "$1" log -1 --format='%H %cs' 2>/dev/null || echo unknown; }

rm -rf "$OUT"
mkdir -p "$OUT"
copy "$SAA" $saa_files
copy "$TBS" $tbs_files
# Fullfeatured / hybrid cards are not built; drop their sources.
rm -f "$OUT"/saa716x_ff* "$OUT"/saa716x_hybrid.*

cat > "$OUT/SOURCES" <<EOF
s-moch/linux-saa716x $(git -C "$SAA" rev-parse --abbrev-ref HEAD 2>/dev/null) $(rev "$SAA")
tbsdtv/linux_media $(git -C "$TBS" rev-parse --abbrev-ref HEAD 2>/dev/null) $(rev "$TBS")
EOF

if [ "$1" != --pristine ]; then
	for p in "$HERE"/patches/*.patch; do
		[ -e "$p" ] || continue
		echo "applying $(basename "$p")"
		patch -d "$OUT" -p1 --no-backup-if-mismatch -s < "$p"
	done
fi
cat "$OUT/SOURCES"
