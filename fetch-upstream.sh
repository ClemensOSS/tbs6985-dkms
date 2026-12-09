#!/bin/sh
# Fetch the upstream sources that update-sources.sh turns into src/: shallow,
# sparse checkouts of s-moch/linux-saa716x and tbsdtv/linux_media (a few MB).
#
#   ./fetch-upstream.sh            newest commit of each branch
#   ./fetch-upstream.sh --pinned   the commits recorded in src/SOURCES
#
# The branches are the ones in src/SOURCES. To move to a new kernel series:
#   SAA716X_BRANCH=saa716x-<series> ./fetch-upstream.sh && ./update-sources.sh
#
# Checkouts go to ../linux-saa716x and ../linux_media (or $SAA716X_SRC and
# $TBS_SRC) and are created on first use.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
SAA="${SAA716X_SRC:-$HERE/../linux-saa716x}"
TBS="${TBS_SRC:-$HERE/../linux_media}"

. "$HERE/upstream-files"

pinned=
case "${1:-}" in
	--pinned) pinned=1 ;;
	"") ;;
	*) echo "usage: $0 [--pinned]" >&2; exit 1 ;;
esac

# field N of the src/SOURCES line for upstream $1 (2 = branch, 3 = commit)
recorded() {
	awk -v u="$1" -v n="$2" '$1 == u { print $n }' "$HERE/src/SOURCES"
}

# fetch DIR URL BRANCH REV FILES: check out REV of URL as branch BRANCH in
# DIR, with only FILES (globs relative to the repository root) present
fetch() {
	dir=$1 url=$2 branch=$3 rev=$4 files=$5
	if [ ! -d "$dir/.git" ]; then
		git init -q "$dir"
		git -C "$dir" remote add origin "$url"
	fi
	git -C "$dir" config remote.origin.promisor true
	git -C "$dir" config remote.origin.partialclonefilter blob:none
	# sparse patterns: the file list split into words, globs kept as-is
	set -f
	# shellcheck disable=SC2046,SC2086
	set -- $(for f in $files; do echo "/$f"; done)
	set +f
	git -C "$dir" sparse-checkout set --no-cone "$@"
	git -C "$dir" fetch -q --depth 1 --filter=blob:none origin "$rev"
	git -C "$dir" checkout -q -B "$branch" FETCH_HEAD
	echo "$(basename "$dir"): $branch $(git -C "$dir" log -1 --format='%h %cs')"
}

saa_branch=${SAA716X_BRANCH:-$(recorded s-moch/linux-saa716x 2)}
tbs_branch=${TBS_BRANCH:-$(recorded tbsdtv/linux_media 2)}
if [ -n "$pinned" ]; then
	saa_rev=$(recorded s-moch/linux-saa716x 3)
	tbs_rev=$(recorded tbsdtv/linux_media 3)
else
	saa_rev=$saa_branch
	tbs_rev=$tbs_branch
fi

fetch "$SAA" https://github.com/s-moch/linux-saa716x.git \
	"$saa_branch" "$saa_rev" "$saa_files"
fetch "$TBS" https://github.com/tbsdtv/linux_media.git \
	"$tbs_branch" "$tbs_rev" "$tbs_files"
