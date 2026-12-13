#!/bin/sh
# build.sh [OUTDIR]: GNOME Software "next" (atoll-os/gnome-software, Atoll's fork of gnome-software-next) as Debian
# packages, built from a pinned commit with the fork's own packaging (build-aux/debian, via its
# .gitlab-ci/build-deb.sh) against Debian sid. Runs as root INSIDE a debian:sid container, for the container's
# architecture (arm64 or amd64); see README.md. OUTDIR (./out by default) gets the .debs and the source tarball (the
# GPL asks for the corresponding source).
# Settings: JOBS (the container's cores).
set -eu

# the fork's `atoll-51` branch (gnome-software-next's `next` plus the commits in its PATCHES.md) at COMMIT (committed
# COMMIT_DATE); VERSION is what its build-deb.sh then makes of it: Debian's version from build-aux/debian/changelog
# plus +next<commit time>
URL=https://github.com/atoll-os/gnome-software.git
COMMIT=5b2ad676f755ad657d98471cacc13aaa62e25e95
COMMIT_DATE=2026-12-13
VERSION=51.1-1+next202612130119

here=$(cd "$(dirname "$0")" && pwd)
[ "$(id -u)" = 0 ] || { echo "build.sh: run as root, in a debian:sid container" >&2; exit 1; }
mkdir -p "${1:-out}"
out=$(cd "${1:-out}" && pwd)
arch=$(dpkg --print-architecture)
export DEB_BUILD_OPTIONS="parallel=${JOBS:-$(nproc)} nocheck"
log() { echo "build.sh: $*"; }
t0=$(date +%s)

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends build-essential ca-certificates git patch xz-utils dpkg-dev debhelper \
	meson python3

W=$(mktemp -d /var/tmp/atoll-software-next.XXXXXX)
src=$W/src
git init -q "$src"
git -C "$src" fetch -q --depth 1 "$URL" "$COMMIT"
git -C "$src" -c advice.detachedHead=false checkout -q FETCH_HEAD
[ "$(git -C "$src" rev-parse HEAD)" = "$COMMIT" ] || { echo "$URL: not $COMMIT" >&2; exit 1; }
git -C "$src" config --global --add safe.directory '*'
git -C "$src" submodule update --init --depth 1

# the source tarball, before any patch touches the tree: git archive of the commit and of each submodule
s=$W/tar/gnome-software-next-$VERSION
mkdir -p "$s"
git -C "$src" archive HEAD | tar -x -C "$s"
git -C "$src" submodule --quiet foreach --recursive 'mkdir -p "'"$s"'/$sm_path" && git archive HEAD | tar -x -C "'"$s"'/$sm_path"'
if [ -s "$here/patches/series" ]; then
	mkdir -p "$s/atoll-patches" && cp "$here"/patches/* "$s/atoll-patches/"
fi
sde=$(git -C "$src" log -1 --format=%ct)
tar -C "$W/tar" --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$sde" -cf - "gnome-software-next-$VERSION" |
	xz -T0 > "$out/gnome-software-next_$VERSION.orig.tar.xz"

# the patch series, if any (atoll/software-next/patches/series: one file name per line)
if [ -s "$here/patches/series" ]; then
	while read -r p _; do
		case $p in '' | '#'*) continue ;; esac
		patch -d "$src" -p1 -N --no-backup-if-mismatch < "$here/patches/$p" || { echo "patch $p does not apply" >&2; exit 1; }
	done < "$here/patches/series"
fi

# build dependencies from the fork's own control file, then its own build script
cd "$src"
rm -rf debian && cp -r build-aux/debian debian
apt-get build-dep -y -qq --no-install-recommends ./
log "build dependencies installed ($(( $(date +%s) - t0 )) s)"
s=$(date +%s)
bash .gitlab-ci/build-deb.sh > "$W/build.txt" 2>&1 || { tail -60 "$W/build.txt" >&2; exit 1; }
log "built in $(( ($(date +%s) - s) / 60 )) min"

built=$(sed -n 's/^gnome-software (\(.*\)) unstable.*/\1/p;q' debian/changelog)
[ "$built" = "$VERSION" ] || { echo "built $built, VERSION says $VERSION" >&2; exit 1; }
for p in gnome-software gnome-software-common gnome-software-plugin-flatpak; do
	ls _debs/"${p}_${VERSION}_"*.deb > /dev/null || { echo "no $p in _debs" >&2; exit 1; }
done
cp _debs/*.deb "$out/"
log "$(ls _debs | wc -l) debs ($arch) in $(( ($(date +%s) - t0) / 60 )) min"
ls -l "$out"
rm -rf "$W"
