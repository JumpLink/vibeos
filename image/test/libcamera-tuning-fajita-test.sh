#!/bin/sh
# libcamera-tuning-fajita-test.sh: patches/libcamera/0.7.2-1+surya21+fajita12 is +fajita11 unchanged plus one patch,
# applies to Debian's libcamera 0.7.2-1, and installs tuning files for the OnePlus 6T's three sensors (imx371, imx376,
# imx519) whose every algorithm the soft ISP registers and whose every key that algorithm's init() reads, with 17x17
# lens shading grids and an exposure target in [1, 5]. The same check fails on +fajita11 (no files) and, with the
# files copied in, on +surya20 with +surya21 (the image's libcamera): without the 6T patches the soft ISP has no
# Lsc and reads no target. The patch also carries a libcamera test, test/ipa/soft_simple_tuning.cpp, which loads
# the files through createAlgorithms().
# The source comes from snapshot.debian.org, checked against the .dsc's sha256, into $LC_SRC_CACHE (default
# ~/.cache/vibeos-test/libcamera-0.7.2-1).
# Needs sh, curl, tar (gz, xz), patch, awk, grep, sed, cmp and sha256sum; writes only the cache and a temporary
# directory.
# temporary directory.
set -u
T=$(cd "$(dirname "$0")/../.." && pwd)
P20=$T/patches/libcamera/0.7.2-1+surya20 P0=$T/patches/libcamera/0.7.2-1+surya21
P1=$T/patches/libcamera/0.7.2-1+surya21+fajita11 P=$T/patches/libcamera/0.7.2-1+surya21+fajita12
NEW="fajita-0020-ipa-simple-Add-tuning-files-for-the-OnePlus-6T-s-sen.patch"
C=${LC_SRC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/vibeos-test/libcamera-0.7.2-1}
DSC=libcamera_0.7.2-1.dsc DSC_SHA256=b162125bb8d26641b3b71ed32d344a06ae7fb4e732043db7a081615ffd039983
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
FAILS=0
mkdir -p "$C"
# get NAME SHA1: the file as snapshot.debian.org stores it, by its sha1
get() {
	[ -s "$C/$1" ] && return
	curl -fsSL -o "$C/$1.part" "https://snapshot.debian.org/file/$2" && mv "$C/$1.part" "$C/$1" ||
		{ echo "FAIL: cannot download $1"; exit 1; }
}
get $DSC 7fa054701a1eaa9dd9e51077f469288ccb8d908c
get libcamera_0.7.2.orig.tar.gz 0bf151348f76cfb63c0a28dfae6b45dcddd94fc4
get libcamera_0.7.2-1.debian.tar.xz ca4cc34f6d1aa4825fbfc2b397aa4581e9335405
echo "$DSC_SHA256  $C/$DSC" | sha256sum -c --quiet - || { echo "FAIL: $DSC is not the pinned one"; exit 1; }
awk '/^Checksums-Sha256:/ { s = 1; next } /^[^ ]/ { s = 0 } s { print $1 "  " C "/" $3 }' C="$C" "$C/$DSC" |
	sha256sum -c --quiet - || { echo "FAIL: the source tarballs do not match $DSC"; exit 1; }

# unpack DIR: Debian's 0.7.2-1 with its own series applied, unpacked into DIR
unpack() {
	mkdir "$1" && tar -C "$1" --strip-components=1 -xzf "$C/libcamera_0.7.2.orig.tar.gz" &&
		tar -C "$1" -xJf "$C/libcamera_0.7.2-1.debian.tar.xz" || { echo "FAIL: cannot unpack the source"; exit 1; }
	[ ! -e "$1/debian/patches/series" ] || apply "$1" "$1/debian/patches" "$1/debian/patches/series" ||
		{ echo "FAIL: Debian's own series does not apply"; exit 1; }
}
# apply SRC DIR SERIES: every patch SERIES names, in order, to SRC
apply() { grep -v '^[[:space:]]*\(#\|$\)' "$3" | while read -r p; do
	(cd "$1" && patch -s -N -p1 --no-backup-if-mismatch < "$2/$p") || { echo "  FAIL: $p does not apply"; exit 1; }
done; }

[ "$(cat "$P/series")" = "$(cat "$P1/series"; printf '%s\n' $NEW)" ] && echo "  ok: series is +fajita11's, then $NEW" ||
	{ echo "  FAIL: series is not +fajita11's plus the new patches"; FAILS=$((FAILS + 1)); }
for f in $(cat "$P1/series"); do cmp -s "$P/$f" "$P1/$f" || { echo "  FAIL: $f is not +fajita11's"; FAILS=$((FAILS + 1)); }; done
[ "$(LC_ALL=C ls "$P" | grep '\.patch$' | sort)" = "$(sort "$P/series")" ] || { echo "  FAIL: series and the patch files differ"; FAILS=$((FAILS + 1)); }



# check SRC: the three tuning files in SRC, against SRC's soft ISP; prints a FAIL line per miss and returns the count
check() {
	n=0 d=$1/src/ipa/simple/data a=$1/src/ipa/simple/algorithms
	for f in imx371 imx376 imx519; do
		y=$d/$f.yaml
		[ -f "$y" ] || { echo "  FAIL: no $f.yaml"; n=$((n + 1)); continue; }
		grep -q "'$f.yaml'" "$d/meson.build" || { echo "  FAIL: $f.yaml is not installed"; n=$((n + 1)); }
		for algo in $(sed -n 's/^  - \([A-Za-z]*\):.*/\1/p' "$y"); do
			src=$(grep -l "REGISTER_IPA_ALGORITHM([A-Za-z]*, \"$algo\")" "$a"/*.cpp)
			[ -n "$src" ] || { echo "  FAIL: $f.yaml: the soft ISP has no $algo"; n=$((n + 1)); continue; }
			for k in $(awk -v A="$algo" '/^  - / { on = ($0 ~ "^  - " A ":") }
			    on && /^      [A-Za-z]+:/ { sub(/^ +/, ""); sub(/:.*/, ""); print }' "$y"); do
				grep -q "tuningData\[\"$k\"\]" $src ||
					{ echo "  FAIL: $f.yaml: $algo does not read $k"; n=$((n + 1)); }
			done
		done
		g=$(awk '/^          [rgb]: \[/ { on = 1; c = 0; next } on && /\]/ { print c; on = 0; next }
		    on { c += gsub(/[0-9]+/, "&") }' "$y")
		[ -n "$g" ] && [ $(($(echo "$g" | wc -l) % 3)) = 0 ] && ! echo "$g" | grep -qv '^289$' ||
			{ echo "  FAIL: $f.yaml: the lens shading grids are not 17x17 per channel"; n=$((n + 1)); }
		awk '/^  - Agc:/ { on = 1; next } /^  - / { on = 0 } on && /^      target:/ { t = $2 }
		    END { exit !(t >= 1 && t <= 5) }' "$y" || { echo "  FAIL: $f.yaml: no exposure target in [1, 5]"; n=$((n + 1)); }
	done
	return $n
}

S1=$W/src1
unpack "$S1"
apply "$S1" "$P1" "$P1/series" || exit 1
check "$S1" > "$W/old.out"
grep -q FAIL "$W/old.out" && echo "  ok: +fajita11 fails the check ($(grep -c FAIL "$W/old.out") misses)" ||
	{ echo "  FAIL: +fajita11 already passes"; FAILS=$((FAILS + 1)); }

S=$W/src
unpack "$S"
apply "$S" "$P" "$P/series" && echo "  ok: the series applies to Debian's 0.7.2-1" || exit 1
check "$S" && echo "  ok: the three tuning files are installed and the soft ISP reads all they hold" ||
	FAILS=$((FAILS + $?))

S0=$W/src0
unpack "$S0"
apply "$S0" "$P20" "$P20/series" && apply "$S0" "$P0" "$P0/series" || exit 1
cp "$S"/src/ipa/simple/data/imx3*.yaml "$S"/src/ipa/simple/data/imx519.yaml "$S"/src/ipa/simple/data/meson.build \
	"$S0/src/ipa/simple/data/"
check "$S0" > "$W/surya.out"
missing=$(sed -n 's/.*: \([A-Za-z]* does not read [a-z]*\|the soft ISP has no [A-Za-z]*\)$/\1/p' "$W/surya.out" |
	sort -u | paste -sd, - | sed 's/,/, /g')
grep -q FAIL "$W/surya.out" && echo "  ok: on +surya20 with +surya21 the files need what only the 6T patches add: $missing" ||
	{ echo "  FAIL: +surya20 with +surya21 reads the files as well"; FAILS=$((FAILS + 1)); }
[ $FAILS = 0 ] && echo "all ok" || { echo "$FAILS failed"; exit 1; }
