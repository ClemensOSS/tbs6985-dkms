#!/bin/sh
# CI build. Run as root in a privileged Debian container with a tty (sbuild
# needs user namespaces and /dev/console), from a scratch checkout of the
# repository; see "CI and releases" in README.md:
#
#   docker run --rm -t --privileged -v "$PWD":/src -w /src \
#       -e DIST=trixie -e KERNEL_SUITE=trixie-backports -e UPSTREAM=pinned \
#       debian:trixie sh ci/build.sh
#
# Settings (environment), as in ci/targets.json:
#   DIST          release to build for: the sbuild chroot (default: the
#                 container's VERSION_CODENAME)
#   KERNEL_SUITE  apt suite for the kernel headers, e.g. trixie-backports
#                 (default: the container's own sources)
#   UPSTREAM      pinned: re-fetch the upstream commits in src/SOURCES and
#                 fail unless they reproduce the committed src/ (default);
#                 latest: rebuild src/ from the newest upstream commits;
#                 none: build the committed src/ as is
#
#  1. Fetch upstream and regenerate src/ (UPSTREAM).
#  2. Build the source and binary package with sbuild in a clean DIST chroot,
#     into out/, and run lintian on it.
#  3. Install the .deb and build the modules with DKMS against the newest
#     kernel headers, then once more with plain kbuild (the "without DKMS"
#     install in README.md).
set -eu

export DEBIAN_FRONTEND=noninteractive
. /etc/os-release
DIST=${DIST:-$VERSION_CODENAME}
KERNEL_SUITE=${KERNEL_SUITE:-}
UPSTREAM=${UPSTREAM:-pinned}

group() { echo "::group::$*"; }
endgroup() { echo "::endgroup::"; }

group "Install build tools and kernel headers"
if [ -n "$KERNEL_SUITE" ]; then
	cat > /etc/apt/sources.list.d/ci-kernel.sources <<EOF
Types: deb
URIs: http://deb.debian.org/debian
Suites: $KERNEL_SUITE
Components: main
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
fi
apt-get update -q
apt-get install -y -q --no-install-recommends \
	ca-certificates git patch dpkg-dev sbuild mmdebstrap uidmap iproute2 lintian \
	build-essential dkms kmod openssl
apt-get install -y -q --no-install-recommends \
	${KERNEL_SUITE:+-t "$KERNEL_SUITE"} linux-headers-amd64
endgroup

git config --global --add safe.directory "$PWD"
VERSION=$(dpkg-parsechangelog -SVersion)
KVER=$(ls /usr/src | sed -n 's/^linux-headers-\(.*-amd64\)$/\1/p' | sort -V | tail -n 1)
echo "tbs6985-dkms $VERSION for $DIST ($PRETTY_NAME), kernel headers $KVER, upstream $UPSTREAM"

group "Fetch upstream ($UPSTREAM) and regenerate src/"
case "$UPSTREAM" in
pinned)
	./fetch-upstream.sh --pinned
	./update-sources.sh
	if [ -n "$(git status --porcelain -- src)" ]; then
		git status --short -- src
		echo "::error::src/ is not the pinned upstream plus patches/" >&2
		exit 1
	fi
	;;
latest)
	./fetch-upstream.sh
	./update-sources.sh
	git diff --stat -- src
	;;
none)
	echo "building the committed src/"
	;;
*)
	echo "unknown upstream mode: $UPSTREAM" >&2
	exit 1
	;;
esac
endgroup

group "Build the package with sbuild ($DIST chroot)"
id builder > /dev/null 2>&1 || useradd -m builder
grep -q '^builder:' /etc/subuid ||
	usermod --add-subuids 100000-165535 --add-subgids 100000-165535 builder
work=/home/builder/build
rm -rf "$work"
mkdir -p "$work"
# The chroot is the container's release; label the .changes with the
# changelog's distribution, the package itself does not depend on it.
CHANGES_DIST=$(dpkg-parsechangelog -SDistribution)
dpkg-source -b . > /dev/null
mv "../tbs6985-dkms_$VERSION.dsc" "../tbs6985-dkms_$VERSION.tar.xz" "$work/"
chown -R builder: "$work"
runuser -u builder -- mmdebstrap -q --variant=buildd --mode=unshare \
	"$DIST" /home/builder/chroot.tar
runuser -u builder -- sh -c "cd '$work' && sbuild --nolog \
	--chroot-mode=unshare --chroot=/home/builder/chroot.tar --dist='$CHANGES_DIST' \
	--arch-all --no-run-lintian --no-run-piuparts --no-run-autopkgtest \
	tbs6985-dkms_$VERSION.dsc"
mkdir -p out
cp "$work"/tbs6985-dkms_"$VERSION"* out/
ls -l out
endgroup

group "lintian"
lintian --info --display-info out/tbs6985-dkms_"$VERSION"_*.changes || true
endgroup

# release notes: the newest debian/changelog entry
sed -n '3,/^ -- /p' debian/changelog | sed '$d' > out/release-notes.md

group "Install the package and build the modules with DKMS"
# The postinst builds for the running kernel only, which in a container is
# the CI host's; build for the installed headers explicitly.
apt-get install -y -q "./out/tbs6985-dkms_${VERSION}_all.deb"
dkms build -m tbs6985 -v "$VERSION" -k "$KVER" --force
endgroup

dir=/var/lib/dkms/tbs6985/$VERSION/$KVER/$(uname -m)/module
for m in saa716x_core saa716x_budget tas2101 av201x; do
	ko=$(ls "$dir/$m.ko"* 2> /dev/null | head -n 1)
	[ -n "$ko" ] || { echo "::error::DKMS did not build $m" >&2; exit 1; }
	echo "$(basename "$ko"): vermagic $(modinfo -F vermagic "$ko")"
done

group "Build the modules without DKMS"
build=$(mktemp -d)
dkms/stage.sh "$build" "$VERSION"
make -C "/usr/src/linux-headers-$KVER" M="$build" modules
ls "$build"/*.ko
endgroup
