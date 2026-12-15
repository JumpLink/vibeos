#!/bin/sh
# build.sh [OUTDIR]: atoll-mobile-shell, GNOME Shell Mobile (the mobile shell project's mutter-mobile and
# gnome-shell-mobile) built from pinned commits against Debian sid, as a .deb with /opt/gnome-mobile in it. Runs as root
# INSIDE a debian:sid container, for the container's architecture (arm64 or amd64); see README.md. OUTDIR (./out by
# default) gets the .deb and the two source tarballs (the GPL asks for the corresponding source).
#
# The sources are fetched by commit and checked: the shell is Atoll's branch atoll-51 of atoll-os/gnome-shell-mobile
# (upstream's tag plus the commits its PATCHES.md lists); patches/mutter/series lists the mutter patches.
# Settings: JOBS (the container's cores).
set -eu

VERSION=51.2.mobile.8-0+atoll11
TAG=51.2.mobile.8
MUTTER_URL=https://gitlab.gnome.org/World/MobileShell/mutter-mobile.git
MUTTER_REF=refs/tags/$TAG
MUTTER_COMMIT=075f63e26a4d4ce3bde904b78033982b772abbb7
SHELL_URL=https://github.com/atoll-os/gnome-shell-mobile
SHELL_REF=ed1b24811ce726a719d7d8b64681fc7d7bef61cb
SHELL_COMMIT=ed1b24811ce726a719d7d8b64681fc7d7bef61cb
PKG=atoll-mobile-shell
PREFIX=/opt/gnome-mobile
RP=$PREFIX/lib/mutter-51:$PREFIX/lib/gnome-shell:$PREFIX/lib
# the typelibs the shell imports (Debian's gnome-shell Depends, but Mutter's typelibs are the tree's), as
# VibeOS's image/build-mobile-deb.sh lists them
GIR="gjs (>= 1.90), gir1.2-accountsservice-1.0, gir1.2-adw-1, gir1.2-atk-1.0, gir1.2-atspi-2.0,
 gir1.2-gcr-4 (>= 3.90.0), gir1.2-gdesktopenums-3.0, gir1.2-gdkpixbuf-2.0, gir1.2-gdm-1.0, gir1.2-geoclue-2.0,
 gir1.2-glib-2.0 (>= 2.86.0), gir1.2-gly-2, gir1.2-gnomebg-4.0, gir1.2-gnomeqr-4.0,
 gir1.2-gnomebluetooth-3.0 (>= 42.3), gir1.2-gnomedesktop-4.0, gir1.2-graphene-1.0, gir1.2-gstreamer-1.0,
 gir1.2-gtk-4.0, gir1.2-gudev-1.0, gir1.2-gweather-4.0 (>= 4.1),
 gir1.2-freedesktop, gir1.2-ibus-1.0, gir1.2-nm-1.0, gir1.2-nma4-1.0, gir1.2-pango-1.0, gir1.2-polkit-1.0,
 gir1.2-rsvg-2.0, gir1.2-soup-3.0, gir1.2-upowerglib-1.0, gir1.2-camel-1.2, gir1.2-colord-1.0, gir1.2-ecal-2.0,
 gir1.2-edataserver-1.2, gir1.2-gck-1, gir1.2-gmenu-3.0, gir1.2-gnomeautoar-0.1, gir1.2-gnomedesktop-3.0,
 gir1.2-goa-1.0, gir1.2-gsound-1.0, gir1.2-gtk4layershell-1.0, gir1.2-ical-3.0, gir1.2-lfb-0.0,
 gsettings-desktop-schemas (>= 51), dconf-gsettings-backend | gsettings-backend"

here=$(cd "$(dirname "$0")" && pwd)
[ "$(id -u)" = 0 ] || { echo "build.sh: run as root, in a debian:sid container" >&2; exit 1; }
mkdir -p "${1:-out}"
out=$(cd "${1:-out}" && pwd)
arch=$(dpkg --print-architecture)
jobs=${JOBS:-$(nproc)}
# mutter's devkit (the simulator's window) is for PCs: a phone has no use for it
case $arch in amd64) devkit=enabled ;; *) devkit=disabled ;; esac
log() { echo "build.sh: $*"; }
t0=$(date +%s)

# 1. build dependencies: Debian's own for gnome-shell and mutter, and what the mobile line adds
. /etc/os-release
for f in /etc/apt/sources.list.d/debian.sources /etc/apt/sources.list; do
	[ -f "$f" ] || continue
	case $f in
	*.sources) grep -q '^Types:.*deb-src' "$f" || sed -i 's/^Types: deb$/Types: deb deb-src/' "$f" ;;
	*) grep -q '^deb-src' "$f" || sed -n 's/^deb /deb-src /p' "$f" >> "$f" ;;
	esac
done
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends build-essential ca-certificates git patch patchelf xz-utils file \
	dpkg-dev gettext sassc libglib2.0-bin
apt-get build-dep -y -qq --no-install-recommends gnome-shell mutter
log "build dependencies installed ($(( $(date +%s) - t0 )) s)"

W=$(mktemp -d /var/tmp/atoll-mobile-shell.XXXXXX)
src=$W/src root=$W/root sourcelog=$W/sources.txt
mkdir -p "$src" "$root" "$out"
: > "$sourcelog"

# 2. the sources, each download in its own directory, at a commit that is checked; the subprojects meson would fetch,
#    at their wraps' revisions
clone() {	# URL COMMIT DIR [REF]
	git init -q "$3"
	git -C "$3" fetch -q --depth 1 "$1" "${4:-$2}"
	git -C "$3" -c advice.detachedHead=false checkout -q FETCH_HEAD
	[ "$(git -C "$3" rev-parse HEAD)" = "$2" ] || { echo "$1 ${4:-}: $(git -C "$3" rev-parse HEAD), not $2" >&2; exit 1; }
	echo "$1 $2" >> "$sourcelog"
}
wrap() {	# PROJECT NAME
	f=$src/$1/subprojects/$2.wrap
	u=$(sed -n 's/^url *= *//p' "$f"); r=$(sed -n 's/^revision *= *//p' "$f")
	case $r in [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) ;; *) echo "$f: revision $r is not a commit" >&2; exit 1 ;; esac
	clone "$u" "$r" "$src/$1/subprojects/$2"
}
clone "$MUTTER_URL" "$MUTTER_COMMIT" "$src/mutter-mobile" "$MUTTER_REF"
clone "$SHELL_URL" "$SHELL_COMMIT" "$src/gnome-shell-mobile" "$SHELL_REF"
wrap mutter-mobile gvdb
wrap gnome-shell-mobile gvc
wrap gnome-shell-mobile libshew

# the source tarballs, before any patch touches the trees: git archive of the commit and of each subproject at its
# revision, with the patch series beside them
sde=$(git -C "$src/mutter-mobile" log -1 --format=%ct)
tarball() {	# PROJECT: PROJECT-VERSION.tar.xz in OUTDIR
	s=$W/tar-$1; mkdir -p "$s"
	git -C "$src/$1" archive --prefix="$1-$TAG/" HEAD | tar -x -C "$s"
	for d in "$src/$1"/subprojects/*/; do
		[ -d "$d.git" ] || continue
		n=$(basename "$d")
		mkdir -p "$s/$1-$TAG/subprojects/$n"
		git -C "$d" archive HEAD | tar -x -C "$s/$1-$TAG/subprojects/$n"
	done
	if [ "$1" = mutter-mobile ] && [ -d "$here/patches/mutter" ]; then
		mkdir -p "$s/$1-$TAG/atoll-patches" && cp "$here"/patches/mutter/* "$s/$1-$TAG/atoll-patches/"
	fi
	tar -C "$s" --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$sde" -cf - "$1-$TAG" |
		xz -T0 > "$out/$1_$TAG.orig.tar.xz"
	rm -rf "$s"
}
tarball mutter-mobile
tarball gnome-shell-mobile
log "sources: $(tr '\n' ';' < "$sourcelog")"

# 3. the patch series, if any (atoll/mobile-shell/patches/mutter/series: one file name per line)
if [ -s "$here/patches/mutter/series" ]; then
	while read -r p _; do
		case $p in '' | '#'*) continue ;; esac
		patch -d "$src/mutter-mobile" -p1 -N --no-backup-if-mismatch < "$here/patches/mutter/$p" ||
			{ echo "mutter patch $p does not apply" >&2; exit 1; }
		echo "$p" >> "$W/mutter-patches"
	done < "$here/patches/mutter/series"
fi

# 4. mutter-mobile into the prefix (the shell is configured against it there), then the shell; both also into a staging
#    root, which is the package
meson setup "$W/b-mutter" "$src/mutter-mobile" --prefix=$PREFIX --libdir=lib --buildtype=release --wrap-mode=nodownload \
	-Dtests=disabled -Dprofiler=false -Ddevkit=$devkit -Ddocs=false -Dinstalled_tests=false -Dlibwacom=false \
	> "$W/mutter-setup.txt" 2>&1 || { tail -40 "$W/mutter-setup.txt" >&2; exit 1; }
s=$(date +%s)
{ ninja -C "$W/b-mutter" -j"$jobs" && meson install -C "$W/b-mutter" --no-rebuild &&
	DESTDIR=$root meson install -C "$W/b-mutter" --no-rebuild; } > "$W/mutter.txt" 2>&1 || { tail -40 "$W/mutter.txt" >&2; exit 1; }
log "mutter-mobile ($arch, devkit $devkit) built in $(( ($(date +%s) - s) / 60 )) min"
PKG_CONFIG_PATH=$PREFIX/lib/pkgconfig meson setup "$W/b-shell" "$src/gnome-shell-mobile" --prefix=$PREFIX --libdir=lib \
	--buildtype=release --wrap-mode=nodownload -Dtests=false -Dman=false -Dgtk_doc=false > "$W/shell-setup.txt" 2>&1 ||
	{ tail -40 "$W/shell-setup.txt" >&2; exit 1; }
# against mutter-mobile in /opt, not Debian's libmutter-51-dev (gnome-shell's build dependencies put it in the container)
grep -q -E "dependency libmutter-51 found: YES $TAG" "$W/shell-setup.txt" ||
	{ grep -i libmutter "$W/shell-setup.txt" >&2; echo "the shell is not set up against mutter-mobile $TAG" >&2; exit 1; }
s=$(date +%s)
{ ninja -C "$W/b-shell" -j"$jobs" && DESTDIR=$root meson install -C "$W/b-shell" --no-rebuild; } > "$W/shell.txt" 2>&1 ||
	{ tail -40 "$W/shell.txt" >&2; exit 1; }
log "gnome-shell-mobile built in $(( ($(date +%s) - s) / 60 )) min"

# the mutter patches applied, where VibeOS's extension looks for them beside the libmutter it runs on (its rotation.js
# sets Android apps' orientation tags only with 0007), in name order as image/mutter-patches-marker.sh writes them
if [ -s "$W/mutter-patches" ]; then
	mkdir -p "$root$PREFIX/share/vibeos"
	LC_ALL=C sort "$W/mutter-patches" > "$root$PREFIX/share/vibeos/mutter-patches"
fi

# mutter installs its udev rule to the system's /usr/lib/udev, not to the prefix; Debian's mutter has the same rule
rm -f "$root/usr/lib/udev/rules.d/61-mutter.rules"
find "$root/usr" -depth -type d -empty -delete 2> /dev/null || true
# everything installed lies under the prefix: a file elsewhere would be one the package does not own
stray=$(cd "$root" && find . -mindepth 1 \( -type f -o -type l \) ! -path "./${PREFIX#/}/*")
[ -z "$stray" ] || { echo "installed outside $PREFIX:" >&2; echo "$stray" >&2; exit 1; }

# 5. RUNPATHs (every ELF file that links a library of the tree finds it there, not Debian's of the same soname), stripped
(cd "$root$PREFIX" && find . -type f | while read -r f; do
	head -c 4 "$f" | grep -q ELF || continue
	if readelf -d "$f" | grep -q -E "NEEDED.*\[lib(mutter-(clutter-|cogl-|mtk-)?51|shell-51|st-51|gvc|shew-0)\.so"; then
		patchelf --set-rpath "$RP" "$f"; echo "runpath ${f#./}"
	fi
	strip --strip-unneeded "$f"
done) > "$W/runpath.txt"

# 6. Depends: dpkg-shlibdeps over the tree's ELF files, with the tree's own libraries private (the package's tree is
#    DEBIAN's neighbour, and /opt/gnome-mobile of the container itself is out of the way meanwhile)
# meson's post-install step does not compile the schemas under DESTDIR
glib-compile-schemas "$root$PREFIX/share/glib-2.0/schemas"
D=$W/pkgsrc/debian/$PKG
mkdir -p "$D/DEBIAN" "$D/opt"
cp -a "$root$PREFIX" "$D$PREFIX"
cat > "$W/pkgsrc/debian/control" <<EOF
Source: $PKG
Maintainer: Pascal Garber <pascal@artandcode.studio>

Package: $PKG
Architecture: $arch
EOF
mv "$PREFIX" "$W/prefix-built"
(cd "$W/pkgsrc" && find "debian/$PKG$PREFIX" -type f | while read -r f; do
	if head -c 4 "$f" | grep -q ELF; then echo "-e$f"; fi
done) > "$W/elf"
(cd "$W/pkgsrc" && dpkg-shlibdeps -O -l$PREFIX/lib -l$PREFIX/lib/mutter-51 -l$PREFIX/lib/gnome-shell \
	-l$PREFIX/lib/gnome-shell/girepository-1.0 $(cat "$W/elf") > "$W/substvars" 2> "$W/shlibdeps.log") ||
	{ cat "$W/shlibdeps.log" >&2; exit 1; }
SHLIBS=$(sed -n 's/^shlibs:Depends=//p' "$W/substvars")
[ -n "$SHLIBS" ] || { echo "dpkg-shlibdeps gave no Depends" >&2; cat "$W/shlibdeps.log" >&2; exit 1; }
if printf '%s\n' "$SHLIBS" | tr ',' '\n' | grep -Eq '(^| )(libmutter-|gir1\.2-mutter-|mutter-common)'; then
	echo "dpkg-shlibdeps named Debian's mutter: $SHLIBS" >&2; exit 1
fi
# the tree is in place for the checks below, as a phone has it
mkdir -p "$PREFIX" && cp -a "$D$PREFIX/." "$PREFIX/"

# 7. each must resolve its tree libraries to /opt
(cd "$PREFIX" && for f in bin/gnome-shell bin/mutter lib/gnome-shell/libshell-51.so lib/gnome-shell/libst-51.so \
	lib/mutter-51/plugins/libdefault.so; do
	echo "== $f"; ldd "$f" | grep -E "lib(mutter-[a-z-]*51|shell-51|st-51|gvc|shew-0)\.so|not found"; done) > "$W/ldd.txt" 2>&1
! grep -E "=> /usr/|not found" "$W/ldd.txt" || { cat "$W/ldd.txt" >&2; echo "a tree library resolves outside $PREFIX" >&2; exit 1; }
for f in bin/gnome-shell lib/libmutter-51.so.0 lib/gnome-shell/libshell-51.so share/glib-2.0/schemas/gschemas.compiled \
	share/gnome-shell/gnome-shell-theme.gresource lib/mutter-51/Meta-51.typelib lib/gnome-shell/Shell-51.typelib; do
	[ -e "$D$PREFIX/$f" ] || { echo "missing $PREFIX/$f" >&2; exit 1; }
done
grep -q "^Version: $TAG$" "$D$PREFIX/lib/pkgconfig/libmutter-51.pc" || { echo "libmutter-51.pc is not $TAG" >&2; exit 1; }
log "$(grep -c '^runpath' "$W/runpath.txt") files with RUNPATH $RP; ldd resolves them to the tree"

# 8. the documentation: where the tree comes from, the licence
DOC=$D/usr/share/doc/$PKG
mkdir -p "$DOC"
cat > "$DOC/copyright" <<EOF
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: mutter-mobile, gnome-shell-mobile (World/MobileShell, $TAG)
Source: https://gitlab.gnome.org/World/MobileShell
Comment: Built by https://github.com/atoll-os/atoll (atoll/mobile-shell) from these commits, which the source
 tarballs published with the package contain:
 mutter-mobile ($TAG), gnome-shell-mobile, and their subprojects at their wraps' revisions:
$(sed 's/^/ /' "$sourcelog")

Files: *
Copyright: The GNOME Project and the mutter and GNOME Shell contributors
License: GPL-2.0-or-later
 On Debian systems, the complete text of the GNU General Public License version 2 can be found in
 /usr/share/common-licenses/GPL-2.
EOF
{
	echo "$PKG ($VERSION) unstable; urgency=medium"
	echo
	echo "  * mutter-mobile and gnome-shell-mobile $TAG built from the commits in the copyright file, in /opt/gnome-mobile."
	echo
	echo " -- Pascal Garber <pascal@artandcode.studio>  $(date -R -d "@$sde")"
} | gzip -9n > "$DOC/changelog.Debian.gz"
chmod 644 "$DOC/copyright" "$DOC/changelog.Debian.gz"
chmod -R go-w "$D"

# 9. the package
SIZE=$(du -sk --exclude=DEBIAN "$D" | cut -f1)
cat > "$D/DEBIAN/control" <<EOF
Package: $PKG
Version: $VERSION
Architecture: $arch
Maintainer: Pascal Garber <pascal@artandcode.studio>
Installed-Size: $SIZE
Depends: $SHLIBS, $(printf '%s' "$GIR" | tr '\n' ' ' | sed 's/  */ /g')
Provides: vibeos-mobile-shell (= $VERSION)
Conflicts: vibeos-mobile-shell
Replaces: vibeos-mobile-shell
Section: gnome
Priority: optional
Protected: yes
Homepage: https://github.com/atoll-os/atoll
Description: GNOME Shell Mobile for Atoll phones
 The mobile shell project's mutter-mobile and gnome-shell-mobile ($TAG),
 built by Atoll against Debian, in /opt/gnome-mobile, where the Atoll
 session's shell runs from on a phone. GDM and other sessions keep Debian's
 GNOME Shell and mutter. It takes the place of VibeOS's vibeos-mobile-shell.
EOF
(cd "$D" && find . -path ./DEBIAN -prune -o -type f -printf '%P\n' | LC_ALL=C sort | xargs -d '\n' md5sum) > "$D/DEBIAN/md5sums"
dpkg-deb --root-owner-group -Zxz --build "$D" "$out/${PKG}_${VERSION}_$arch.deb" > /dev/null
log "$out/${PKG}_${VERSION}_$arch.deb, $(du -h "$out/${PKG}_${VERSION}_$arch.deb" | cut -f1), in $(( ($(date +%s) - t0) / 60 )) min"
echo "Depends: $SHLIBS"
rm -rf "$W"
