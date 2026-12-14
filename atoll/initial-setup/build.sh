#!/bin/sh
# build.sh [OUTDIR]: GNOME Initial Setup (the atoll-os/gnome-initial-setup fork) as a Debian package, built from a
# pinned commit with Debian's own packaging of the same upstream release, against Debian sid. Runs as root INSIDE a
# debian:sid container, for the container's architecture (arm64 or amd64); see README.md. OUTDIR (./out by default)
# gets the .deb and the source tarball (the GPL asks for the corresponding source).
# Settings: JOBS (the container's cores).
set -eu

# the fork's atoll-51 branch at COMMIT: upstream 51.1 plus PATCHES.md's commits. DEBIAN is the Debian version of that
# upstream release, whose debian/ directory (sha256 DEBIAN_SHA) is used; VERSION is DEBIAN plus +atollN
URL=https://github.com/atoll-os/gnome-initial-setup.git
COMMIT=a56df0f4457812314c6bce1fd29f3d7f37e39a73
DEBIAN=51.1-2
DEBIAN_SHA=63f5d6c2915029ea1ad874970c51a13f71c071cb8d3cd95919c7964f22269b29
VERSION=51.1-2+atoll4

[ "$(id -u)" = 0 ] || { echo "build.sh: run as root, in a debian:sid container" >&2; exit 1; }
mkdir -p "${1:-out}"
out=$(cd "${1:-out}" && pwd)
arch=$(dpkg --print-architecture)
# nocheck: Debian's build runs no test of the fork's; CI runs tests/existing-user-mode.sh on the installed deb
export DEB_BUILD_OPTIONS="parallel=${JOBS:-$(nproc)} nocheck"
log() { echo "build.sh: $*"; }
t0=$(date +%s)

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends build-essential ca-certificates git curl xz-utils dpkg-dev debhelper

W=$(mktemp -d /var/tmp/atoll-initial-setup.XXXXXX)
src=$W/src
git init -q "$src"
git -C "$src" fetch -q --depth 1 "$URL" "$COMMIT"
git -C "$src" -c advice.detachedHead=false checkout -q FETCH_HEAD
[ "$(git -C "$src" rev-parse HEAD)" = "$COMMIT" ] || { echo "$URL: not $COMMIT" >&2; exit 1; }

# the source tarball: git archive of the commit
s=$W/tar/gnome-initial-setup-$VERSION
mkdir -p "$s"
git -C "$src" archive HEAD | tar -x -C "$s"
sde=$(git -C "$src" log -1 --format=%ct)
tar -C "$W/tar" --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$sde" -cf - "gnome-initial-setup-$VERSION" |
	xz -T0 > "$out/gnome-initial-setup_$VERSION.orig.tar.xz"

# Debian's packaging of the same release
curl -fsSL -o "$W/debian.tar.xz" \
	"https://deb.debian.org/debian/pool/main/g/gnome-initial-setup/gnome-initial-setup_$DEBIAN.debian.tar.xz"
echo "$DEBIAN_SHA  $W/debian.tar.xz" | sha256sum -c -
cd "$src"
rm -rf debian
tar -xf "$W/debian.tar.xz" -C "$src"
# Debian's two quilt patches apply to the fork and stay; any other series is a new Debian revision: look at it first
want=$(printf '%s\n' debian/keyboard-Set-debian-keyboard-config.patch \
	debian/Revert-data-Explicitly-pull-the-secret-service-into-the-s.patch)
[ "$(cat debian/patches/series 2> /dev/null)" = "$want" ] ||
	{ echo "Debian patches $DEBIAN differ from the two this build expects: look" >&2; exit 1; }

# the fork's mobile network page needs mm-glib, which Debian's packaging does not build with: add it, and turn the
# page on so a missing library fails the build instead of dropping the page
sed -i 's/^ libnm-dev,$/&\n libmm-glib-dev,/' debian/control
grep -q '^ libmm-glib-dev,$' debian/control || { echo "debian/control: no libnm-dev line" >&2; exit 1; }
sed -i 's/^\t\t\$(PARENTAL_CONTROL)$/\t\t-Dmobile_network=enabled \$(PARENTAL_CONTROL)/' debian/rules
grep -q -- '-Dmobile_network=enabled' debian/rules || { echo "debian/rules: no configure line" >&2; exit 1; }

# Atoll's changelog entry
{
	printf 'gnome-initial-setup (%s) unstable; urgency=medium\n\n' "$VERSION"
	printf '  * Atoll: built from atoll-os/gnome-initial-setup (PATCHES.md): vendor.conf\n'
	printf '    can turn existing-user mode back on, with a stamp of its own, new-user\n'
	printf '    pages and a vendor password program; a mobile network page (SIM PIN,\n'
	printf '    mobile data), built with mm-glib.\n\n'
	printf ' -- Pascal Garber <pascal@artandcode.studio>  %s\n\n' "$(date -u -R -d "@$sde")"
	cat debian/changelog
} > debian/changelog.new
mv debian/changelog.new debian/changelog

# build dependencies from Debian's control file
apt-get build-dep -y -qq --no-install-recommends ./
log "build dependencies installed ($(( $(date +%s) - t0 )) s)"
s=$(date +%s)
dpkg-buildpackage -b -uc -us > "$W/build.txt" 2>&1 || { tail -60 "$W/build.txt" >&2; exit 1; }
log "built in $(( ($(date +%s) - s) / 60 )) min"

ls "$W"/gnome-initial-setup_"${VERSION}"_*.deb > /dev/null ||
	{ echo "no gnome-initial-setup_$VERSION deb" >&2; exit 1; }
dpkg-deb -c "$W"/gnome-initial-setup_"${VERSION}"_*.deb | grep ' ./usr/libexec/gnome-initial-setup$' > /dev/null ||
	{ echo "usr/libexec/gnome-initial-setup is not in the deb" >&2; exit 1; }
dpkg-deb -f "$W"/gnome-initial-setup_"${VERSION}"_*.deb Depends | grep -q 'libmm-glib0' ||
	{ echo "the deb does not depend on libmm-glib0: no mobile network page" >&2; exit 1; }
cp "$W"/gnome-initial-setup_"${VERSION}"_*.deb "$out/"
log "deb ($arch) in $(( ($(date +%s) - t0) / 60 )) min"
ls -l "$out"
rm -rf "$W"
