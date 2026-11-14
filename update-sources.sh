#!/bin/sh
# Rebuild src/ from the upstream checkouts and apply patches/ on top.
#
#   ./update-sources.sh            copy upstream files, then apply patches
#   ./update-sources.sh --pristine copy upstream files only (to refresh patches)
#
# Upstream checkouts (sparse clones are enough, see README.md):
#   ../linux-saa716x  s-moch/linux-saa716x, branch saa716x-<kernel series>
#   ../linux_media    tbsdtv/linux_media, branch latest
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
SAA="${SAA716X_SRC:-$HERE/../linux-saa716x}"
TBS="${TBS_SRC:-$HERE/../linux_media}"
OUT="$HERE/src"

# saa716x bridge (core + budget) from s-moch, plus the in-kernel-only
# frontend headers saa716x_budget.c includes for its other boards.
saa_files="drivers/media/pci/saa716x/*.c drivers/media/pci/saa716x/*.h
drivers/media/dvb-frontends/stv6110x.h
drivers/media/dvb-frontends/stv090x.h
drivers/media/dvb-frontends/si2168.h
drivers/media/dvb-frontends/tda1004x.h
drivers/media/dvb-frontends/isl6423.h
drivers/media/tuners/si2157.h
drivers/media/tuners/tda827x.h"

# TBS 6985 frontends from TBS
tbs_files="drivers/media/dvb-frontends/tas2101.c
drivers/media/dvb-frontends/tas2101.h
drivers/media/dvb-frontends/tas2101_priv.h
drivers/media/tuners/av201x.c
drivers/media/tuners/av201x.h
drivers/media/tuners/av201x_priv.h"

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
