#!/bin/sh
# Build and install the TBS 6985 driver with DKMS, without a .deb.
#
#   sudo ./install.sh            install / upgrade
#   sudo ./install.sh remove     remove every installed tbs6985 version
#
# Prefer the Debian package (see README.md); do not mix the two.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
NAME=tbs6985

if [ "$(id -u)" -ne 0 ]; then
	echo "run as root (sudo $0 $*)" >&2
	exit 1
fi

if dpkg-query -W -f '${Status}' tbs6985-dkms 2>/dev/null | grep -q installed; then
	echo "tbs6985-dkms .deb is installed; use apt to upgrade/remove it" >&2
	exit 1
fi

remove_all() {
	for v in $(dkms status -m "$NAME" 2>/dev/null |
		   sed -n "s|^$NAME/\([^,:]*\).*|\1|p" | sort -u); do
		dkms remove -m "$NAME" -v "$v" --all
		rm -rf "/usr/src/$NAME-$v"
	done
}

if [ "$1" = remove ]; then
	remove_all
	exit 0
fi

VERSION=$(dpkg-parsechangelog -l "$HERE/debian/changelog" -SVersion)
remove_all
"$HERE/dkms/stage.sh" "/usr/src/$NAME-$VERSION" "$VERSION"
dkms add -m "$NAME" -v "$VERSION"
dkms build -m "$NAME" -v "$VERSION"
dkms install -m "$NAME" -v "$VERSION"
echo
echo "Installed $NAME $VERSION. Load with: sudo modprobe saa716x_budget"
