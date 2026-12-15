#!/bin/sh
# pack.sh FILES OUTDIR ARCH: atoll-speech-<version>-linux-<ARCH>.tar.xz from the files/ directory of a flatpak-builder
# build of org.atollos.Speech.Recognizer.yml (FILES). <version> is meson.build's. The archive holds one directory,
# atoll-speech/, with the service, the command-line client, the D-Bus interface, the manual page and the licence. It is
# what the FlatPark package (atoll/speech/flatpark) downloads and unpacks into /app/extra at install time; the service
# file and the recognisers' libraries come with that package. ARCH is x86_64 or aarch64.
set -eu

files=${1:?usage: pack.sh FILES OUTDIR ARCH}
out=${2:?usage: pack.sh FILES OUTDIR ARCH}
arch=${3:?usage: pack.sh FILES OUTDIR ARCH}
case $arch in
x86_64 | aarch64) ;;
*) echo "pack.sh: ARCH is x86_64 or aarch64, not $arch" >&2; exit 2 ;;
esac

here=$(cd "$(dirname "$0")" && pwd)
version=$(sed -n "s/^  version: '\(.*\)',$/\1/p" "$here/../meson.build")
[ -n "$version" ] || { echo "pack.sh: no version in $here/../meson.build" >&2; exit 1; }
# the same bytes for the same build: the commit's time, or the epoch outside a git checkout
epoch=${SOURCE_DATE_EPOCH:-$(git -C "$here" log -1 --format=%ct 2>/dev/null || echo 0)}

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
for f in libexec/atoll-speech bin/atoll-speech-recognize share/dbus-1/interfaces/org.atollos.Speech.Recognizer.xml \
	share/man/man1/atoll-speech-recognize.1; do
	[ -f "$files/$f" ] || { echo "pack.sh: $files/$f is missing" >&2; exit 1; }
	mode=644
	[ -x "$files/$f" ] && mode=755
	install -D -m "$mode" "$files/$f" "$stage/atoll-speech/$f"
done
install -D -m 644 "$here/../LICENSE" "$stage/atoll-speech/LICENSE"

mkdir -p "$out"
tarball=$out/atoll-speech-$version-linux-$arch.tar.xz
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$epoch" -C "$stage" -cf - atoll-speech | xz -9e > "$tarball"
echo "$tarball"
