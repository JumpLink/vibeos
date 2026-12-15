#!/bin/sh
# build.sh [OUTDIR]: GNOME Calls (the atoll-os/calls fork) as a Debian package,
# built from a pinned commit with Debian's own packaging of the same upstream release, against Debian sid. Runs as root
# INSIDE a debian:sid container, for the container's architecture (arm64 or amd64); see README.md. OUTDIR (./out by
# default) gets the .deb and the source tarball (the GPL asks for the corresponding source).
# Settings: JOBS (the container's cores).
set -eu

# the fork's atoll-51 branch at COMMIT: upstream 51.1 plus PATCHES.md's commits. DEBIAN is the Debian version of that
# upstream release, whose debian/ directory (sha256 DEBIAN_SHA) is used; VERSION is DEBIAN plus +atollN
URL=https://github.com/atoll-os/calls.git
COMMIT=bf6a8ce108c623899d8b7c441db7b7354fe9b13a
DEBIAN=51.1-1
DEBIAN_SHA=ebfe915ed093c917f70b5dbb8bf3cb7a41664ed98d109b900c48bf73dcefe6f9
VERSION=51.1-1+atoll1

here=$(cd "$(dirname "$0")" && pwd)
[ "$(id -u)" = 0 ] || { echo "build.sh: run as root, in a debian:sid container" >&2; exit 1; }
mkdir -p "${1:-out}"
out=$(cd "${1:-out}" && pwd)
arch=$(dpkg --print-architecture)
# nocheck: the tests need a session bus, which the container has not; the workflow only runs gnome-calls --version
export DEB_BUILD_OPTIONS="parallel=${JOBS:-$(nproc)} nocheck"
log() { echo "build.sh: $*"; }
t0=$(date +%s)

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends build-essential ca-certificates git curl xz-utils dpkg-dev debhelper

W=$(mktemp -d /var/tmp/atoll-calls.XXXXXX)
src=$W/src
git init -q "$src"
git -C "$src" fetch -q --depth 1 "$URL" "$COMMIT"
git -C "$src" -c advice.detachedHead=false checkout -q FETCH_HEAD
[ "$(git -C "$src" rev-parse HEAD)" = "$COMMIT" ] || { echo "$URL: not $COMMIT" >&2; exit 1; }

# upstream builds libcall-ui as a meson wrap-git subproject, and the build has no network (--wrap-mode=nodownload):
# fetch the wrap's pinned revision into subprojects/ here, so the source tarball carries it too
wrap=$src/subprojects/libcall-ui.wrap
wurl=$(sed -n 's/^url=//p' "$wrap")
wrev=$(sed -n 's/^revision=//p' "$wrap")
git init -q "$W/libcall-ui"
git -C "$W/libcall-ui" fetch -q --depth 1 "$wurl" "$wrev"
git -C "$W/libcall-ui" -c advice.detachedHead=false checkout -q FETCH_HEAD
[ "$(git -C "$W/libcall-ui" rev-parse HEAD)" = "$wrev" ] || { echo "$wurl: not $wrev" >&2; exit 1; }

# the source tarball: git archive of the commit
s=$W/tar/gnome-calls-$VERSION
mkdir -p "$s"
git -C "$src" archive HEAD | tar -x -C "$s"
mkdir "$s/subprojects/libcall-ui"
git -C "$W/libcall-ui" archive HEAD | tar -x -C "$s/subprojects/libcall-ui"
sde=$(git -C "$src" log -1 --format=%ct)
tar -C "$W/tar" --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$sde" -cf - "gnome-calls-$VERSION" |
	xz -T0 > "$out/gnome-calls_$VERSION.orig.tar.xz"

# Debian's packaging of the same release
curl -fsSL -o "$W/debian.tar.xz" "https://deb.debian.org/debian/pool/main/g/gnome-calls/gnome-calls_$DEBIAN.debian.tar.xz"
echo "$DEBIAN_SHA  $W/debian.tar.xz" | sha256sum -c -
cd "$src"
rm -rf debian
cp -r "$s/subprojects/libcall-ui" subprojects/libcall-ui
rm -rf subprojects/libcall-ui/.git
tar -xf "$W/debian.tar.xz" -C "$src"
# Debian's patches (tests disabled) stay: dpkg-buildpackage applies them as quilt patches; check now that they do
# apply on the fork, so a clash fails here and not in the middle of the build
[ -s debian/patches/series ] || { echo "Debian $DEBIAN has no patch series: build.sh is out of date" >&2; exit 1; }
while read -r p; do
	patch -p1 --dry-run -s < "debian/patches/$p" || { echo "Debian patch $p does not apply on $COMMIT" >&2; exit 1; }
done < debian/patches/series

# Atoll's changelog entry
{
	printf 'gnome-calls (%s) unstable; urgency=medium\n\n' "$VERSION"
	printf '  * Built from the atoll-os/calls fork (PATCHES.md).\n\n'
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

ls "$W"/gnome-calls_"${VERSION}"_*.deb > /dev/null || { echo "no gnome-calls_$VERSION deb" >&2; exit 1; }
cp "$W"/gnome-calls_"${VERSION}"_*.deb "$out/"
log "deb ($arch) in $(( ($(date +%s) - t0) / 60 )) min"
ls -l "$out"
rm -rf "$W"
