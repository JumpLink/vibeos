#!/bin/sh
# fetch.sh DIR: the inputs of image/build-system.sh, as DIR (new) holds them:
#   vdebs/   VibeOS's packages of the release SYSTEM_VERSION (VDEBS), from its GitHub release, checked against its SHA256SUMS
#   mutter/  mutter 51.0-3+gp1 (MUTTER), from VibeOS's apt archive
#   webkit/  WebKitGTK 6.0 +neoN (WEBKIT), from the same archive
#   mobile/  vibeos-mobile-shell (MOBILE_DEB), from the same archive: VibeOS's build-system.sh takes no other name
#   atoll-shell/  atoll-mobile-shell at the VERSION of atoll/mobile-shell/build.sh: from Atoll's apt archive when that lists
#            it, else from the GitHub release of the tag pkg/atoll-mobile-shell/VERSION (checked against its SHA256SUMS;
#            the line it prints says which). system.sh installs it over vibeos-mobile-shell after build-system.sh.
#   extra/ also gets gnome-clocks at the VERSION of atoll/clocks/build.sh (Atoll's fork: alarms that wake the phone), the same
#            way: Atoll's apt archive when that lists it, else the release of the tag pkg/atoll-clocks/VERSION (checked
#            against its SHA256SUMS). It goes in extra/ so that build-system.sh installs it in the same apt run as
#            atoll-apps, whose Depends names that version; Debian's own gnome-clocks is older and would not do.
#   speech/  the vibeos-dictate-* packages (SPEECH), from the same archive: VibeOS Dictate and Navi read only their
#            paths, and atoll-speech (in extra/) takes the same libraries and models until those apps leave the image
#   extra/   EXTRA_DEBS with its SHA256SUMS: libggml0 and libllama0 of the release (Debian dropped them) and Atoll's
#            packages from Atoll's apt archive. build-system.sh refuses packages it does not know, except these by name
#            and version; Atoll's names contain none of vibeos, spongy, tonal, so it takes them.
# Everything from an apt archive comes through apt's own signature check, with the key the repository carries
# (archive/vibeos-archive-keyring.gpg, atoll/archive/atoll-archive-keyring.gpg) and the archive's address from the
# .sources file next to it. Needs apt-get, gh (a token in GH_TOKEN) and the network; no root.
#
# Settings: SYSTEM_VERSION (0.1.8: the VibeOS release the image carries), MUTTER_VERSION, WEBKIT_VERSION,
# MOBILE_VERSION (VibeOS's build the 0.1.8 image takes), ATOLL_MOBILE_VERSION (atoll-mobile-shell; build.sh's VERSION when unset), ATOLL_CLOCKS_VERSION (gnome-clocks, likewise), ATOLL_VERSION (Atoll's packages; the archive's newest
# when unset), ATOLL_DEBS (a directory with Atoll's packages built from this tree, taken instead of the archive's: a
# pull request's image carries its own packages, also ones no release has yet).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
OUT=${1:?usage: fetch.sh DIR}
SV=${SYSTEM_VERSION:-0.1.8}
MUTTER_VERSION=${MUTTER_VERSION:-51.0-3+gp1}
WEBKIT_VERSION=${WEBKIT_VERSION:-2.54.3-1+neo6}
MOBILE_VERSION=${MOBILE_VERSION:-51.1.mobile.22-1+vibeos1}
AMS_VERSION=${ATOLL_MOBILE_VERSION:-$(sed -n 's/^VERSION=//p' "$here/../mobile-shell/build.sh")}
CLK_VERSION=${ATOLL_CLOCKS_VERSION:-$(sed -n 's/^VERSION=//p' "$here/../clocks/build.sh")}
[ -n "$CLK_VERSION" ] || { echo "no VERSION in atoll/clocks/build.sh" >&2; exit 1; }
[ -n "$AMS_VERSION" ] || { echo "no VERSION in atoll/mobile-shell/build.sh" >&2; exit 1; }
[ ! -e "$OUT" ] || { echo "$OUT exists" >&2; exit 1; }
mkdir -p "$OUT/vdebs" "$OUT/mutter" "$OUT/webkit" "$OUT/mobile" "$OUT/atoll-shell" "$OUT/speech" "$OUT/extra" "$OUT/release"
OUT=$(cd "$OUT" && pwd)

S=$(mktemp -d)
trap 'rm -rf "$S"' EXIT
mkdir -p "$S/lists/partial" "$S/cache/archives/partial"
: > "$S/status"
field() { sed -n "s/^$2: //p" "$1" | head -n 1; }
{
	echo "deb [arch=arm64 signed-by=$repo/archive/vibeos-archive-keyring.gpg] $(field "$repo/archive/vibeos.sources" URIs) $(field "$repo/archive/vibeos.sources" Suites) main system mutter"
	echo "deb [arch=arm64 signed-by=$repo/atoll/archive/atoll-archive-keyring.gpg] $(field "$repo/atoll/archive/atoll.sources" URIs) $(field "$repo/atoll/archive/atoll.sources" Suites) $(field "$repo/atoll/archive/atoll.sources" Components)"
} > "$S/sources.list"
A="-q -o Dir::Etc::SourceList=$S/sources.list -o Dir::Etc::SourceParts=/nonexistent -o Dir::Etc::Preferences=/nonexistent
 -o Dir::Etc::PreferencesParts=/nonexistent -o Dir::Etc::Trusted=/nonexistent -o Dir::Etc::TrustedParts=/nonexistent
 -o Dir::State::Lists=$S/lists -o Dir::Cache=$S/cache -o Dir::State::status=$S/status -o APT::Architecture=arm64
 -o APT::Architectures::=arm64 -o Debug::NoLocking=1"
apt-get $A update
dl() { d=$1; shift; (cd "$OUT/$d" && apt-get $A download "$@"); }

dl mutter "libmutter-51-0=$MUTTER_VERSION" "gir1.2-mutter-51=$MUTTER_VERSION" "mutter-common=$MUTTER_VERSION" "mutter-common-bin=$MUTTER_VERSION"
dl webkit "libwebkitgtk-6.0-4=$WEBKIT_VERSION" "libjavascriptcoregtk-6.0-1=$WEBKIT_VERSION"
dl mobile "vibeos-mobile-shell=$MOBILE_VERSION"
if (cd "$OUT/atoll-shell" && apt-get $A download "atoll-mobile-shell=$AMS_VERSION") > "$S/ams.log" 2>&1; then
	echo "fetch: atoll-mobile-shell $AMS_VERSION from Atoll's apt archive"
else
	echo "fetch: atoll-mobile-shell $AMS_VERSION is not in Atoll's apt archive: the release pkg/atoll-mobile-shell/$AMS_VERSION"
	f=atoll-mobile-shell_${AMS_VERSION}_arm64.deb
	gh release download "pkg/atoll-mobile-shell/$AMS_VERSION" -R atoll-os/atoll -D "$OUT/atoll-shell" -p "$f" -p SHA256SUMS
	(cd "$OUT/atoll-shell" && awk -v n="$f" '$2 == n' SHA256SUMS | sha256sum -c --quiet - && rm SHA256SUMS) ||
		{ echo "$f: not in the release's SHA256SUMS, or it differs" >&2; exit 1; }
fi
dl speech vibeos-dictate-de vibeos-dictate-en vibeos-dictate-es vibeos-dictate-fr vibeos-dictate-it vibeos-dictate-moonshine \
	vibeos-dictate-ru vibeos-dictate-voice-en vibeos-dictate-vosk
for p in atoll-apps atoll-archive-keyring atoll-branding atoll-flatpak-defaults atoll-os-release atoll-password atoll-session \
	atoll-speech gnome-shell-extension-atoll; do
	if [ -n "${ATOLL_DEBS:-}" ]; then
		set -- "$ATOLL_DEBS/${p}_"*.deb
		[ $# = 1 ] && [ -f "$1" ] || { echo "$ATOLL_DEBS: not exactly one $p" >&2; exit 1; }
		cp "$1" "$OUT/extra/"
	else
		dl extra "$p${ATOLL_VERSION:+=$ATOLL_VERSION}"
	fi
done

if (cd "$OUT/extra" && apt-get $A download "gnome-clocks=$CLK_VERSION") > "$S/clk.log" 2>&1; then
	echo "fetch: gnome-clocks $CLK_VERSION from Atoll's apt archive"
else
	echo "fetch: gnome-clocks $CLK_VERSION is not in Atoll's apt archive: the release pkg/atoll-clocks/$CLK_VERSION"
	f=gnome-clocks_${CLK_VERSION}_arm64.deb
	gh release download "pkg/atoll-clocks/$CLK_VERSION" -R atoll-os/atoll -D "$OUT/extra" -p "$f" -p SHA256SUMS
	(cd "$OUT/extra" && awk -v n="$f" '$2 == n' SHA256SUMS | sha256sum -c --quiet - && rm SHA256SUMS) ||
		{ echo "$f: not in the release's SHA256SUMS, or it differs" >&2; exit 1; }
fi

# the release: its packages, and the two Debian dropped
gh release download "v$SV" -R pulpoff/vibeos -D "$OUT/release" -p "*_${SV}_*.deb" -p 'libggml0_*.deb' -p 'libllama0_*.deb' -p SHA256SUMS
(
	cd "$OUT/release"
	for f in *.deb; do
		awk -v n="$f" '$2 == n' SHA256SUMS | sha256sum -c --quiet - || { echo "$f: not in the release's SHA256SUMS, or it differs" >&2; exit 1; }
	done
)
mv "$OUT"/release/*_"${SV}"_*.deb "$OUT/vdebs/"
mv "$OUT"/release/libggml0_*.deb "$OUT"/release/libllama0_*.deb "$OUT/extra/"
(cd "$OUT/extra" && sha256sum *.deb > SHA256SUMS)
rm -rf "$OUT/release"

(cd "$OUT" && sha256sum */*.deb | sed 's|  \([^/]*\)/|  \1 |' > inputs.txt)
echo "fetch: $(ls "$OUT"/*/*.deb | wc -l) packages in $OUT (inputs.txt)"
