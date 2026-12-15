#!/bin/sh
# atoll-builds.pref against apt's own resolver (apt-get -s in made-up roots: nothing installed, no root, no network):
# Atoll's archive wins over Debian's newer versions and over VibeOS's 1001 pin for the packages the file names, and
# for no others; VibeOS's own packages stay at the version installed.
#
# builds-pin.sh [DIR]  DIR has atoll-builds.pref (archive/ next to tests/ by default). VibeOS's vibeos-builds.pref
#                      comes from VIBEOS_PREF (../../archive/ in the tree by default); where it is not there (a source
#                      package of atoll/ alone) the cases that need it are skipped.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
src=${1:-$here/../archive}
PREF=$src/atoll-builds.pref
VIBEOS=${VIBEOS_PREF:-$here/../../archive/vibeos-builds.pref}
[ -r "$PREF" ] || { echo "no $PREF" >&2; exit 1; }

t=$(mktemp -d "${TMPDIR:-/tmp}/atoll-pin.XXXXXX")
trap 'rm -rf "$t"' EXIT
FAILS=0
ok() { echo "  ok: $*"; }
bad() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }
want() { [ "$2" = "$3" ] && ok "$1: ${3:-nothing}" || bad "$1: got '$2', want '$3'"; }

LC=0.7.2-1+surya21+fajita14
NM=1.58.1-1+fajita1
MM=1.24.2-2+atoll1
echo "atoll-builds.pref ($PREF)"

# repo NAME [ORIGIN] PACKAGE=VERSION...: a flat repository (no files: apt-get -s needs none)
repo() {
	r=$t/repo-$1; origin=${2:-}; shift 2; mkdir -p "$r"
	for pv; do
		printf 'Package: %s\nVersion: %s\nArchitecture: arm64\nMaintainer: t <t@example.org>\nFilename: ./%s_%s_arm64.deb\nSize: 1\nSHA256: %s\nDescription: t\n\n' \
			"${pv%%=*}" "${pv#*=}" "${pv%%=*}" "${pv#*=}" 0000000000000000000000000000000000000000000000000000000000000000 >> "$r/Packages"
	done
	(cd "$r" && apt-ftparchive ${origin:+-o APT::FTPArchive::Release::Origin=$origin} release . > Release)
}
repo debian Debian libcamera0.7=0.7.2-1 libcamera0.7=0.7.3-1 network-manager=1.58.1-1 network-manager=1.58.2-1 \
	libnm0=1.58.1-1 libnm0=1.58.2-1 modemmanager=1.24.2-2 modemmanager=1.24.2-3 libmutter-51-0=51.0-3 libmutter-51-0=51.0-4
repo atoll Atoll libcamera0.7="$LC" network-manager="$NM" libnm0="$NM" modemmanager="$MM" atoll-session=0.1.3
repo vibeos VibeOS modemmanager=1.24.2-2+surya12 libmutter-51-0=51.0-3+gp1 libmutter-51-0=51.0-3+gp2 \
	gnome-shell-extension-vibeos=1:0.2.1 vibeos-launcher=1:0.1.8 vibeos-launcher=1:0.2.1 libvibeos-speech-1-0=1:0.2.1
mkdir -p "$t/lists/partial"
for n in debian atoll vibeos; do printf 'deb [trusted=yes] file:%s ./\n' "$t/repo-$n"; done > "$t/sources.list"

# root NAME [pref...]: a made-up root whose status holds what status() puts there, with the given preference files
root() {
	d=$t/root-$1; shift; mkdir -p "$d/prefs" "$d/empty" "$d/cache/archives/partial" "$d/admin/updates" "$d/admin/info"
	: > "$d/admin/status"
	for f; do cp "$f" "$d/prefs/"; done
	cat > "$d/apt.conf" <<-A
	Dir "$d/"; Dir::State "$d/"; Dir::State::lists "$t/lists/"; Dir::State::status "$d/admin/status";
	Dir::State::extended_states "$d/extended_states"; Dir::Cache "$d/cache/"; Dir::Etc "$d/";
	Dir::Etc::sourcelist "$t/sources.list"; Dir::Etc::sourceparts "$d/empty"; Dir::Etc::preferences "$d/empty/none";
	Dir::Etc::preferencesparts "$d/prefs"; Dir::Etc::parts "$d/empty"; Dir::Log "$d/";
	APT::Architecture "arm64"; APT::Architectures { "arm64"; }; Acquire::Languages "none"; Debug::NoLocking "true";
	APT::Sandbox::User "root";
	A
}
# status NAME STATE PACKAGE VERSION: the package is installed in root NAME, STATE "hold" or "install"
status() {
	printf 'Package: %s\nStatus: %s ok installed\nPriority: optional\nSection: libs\nArchitecture: arm64\nMaintainer: t <t@example.org>\nVersion: %s\nDescription: t\n\n' \
		"$3" "$2" "$4" >> "$t/root-$1/admin/status"
}
# upgrade NAME: what apt-get -s full-upgrade installs, "PACKAGE VERSION;" each, sorted
upgrade() {
	APT_CONFIG=$t/root-$1/apt.conf apt-get -s -q full-upgrade 2> "$t/root-$1/err" > "$t/root-$1/out" || { bad "$1: apt-get exit $?"; cat "$t/root-$1/err"; }
	sed -n 's/^Inst \([^ ]*\) \[[^]]*\] (\([^ ]*\) .*/\1 \2/p' "$t/root-$1/out" | sort | tr '\n' ';'
}

root lists
APT_CONFIG=$t/root-lists/apt.conf apt-get -q update > "$t/update.log" 2>&1 || { cat "$t/update.log"; exit 1; }
APT_CONFIG=$t/root-lists/apt.conf apt-cache policy atoll-session > /dev/null
root plain "$PREF"
APT_CONFIG=$t/root-plain/apt.conf apt-cache policy libcamera0.7 atoll-session > "$t/policy" 2> "$t/policy.err"
[ ! -s "$t/policy.err" ] && ok "apt reads atoll-builds.pref without a warning" || { bad "apt warns about the pin:"; cat "$t/policy.err"; }
grep -F " $LC 1002" "$t/policy" > /dev/null && ok "Atoll's libcamera0.7 at 1002" || { bad "libcamera0.7 $LC is not at 1002"; cat "$t/policy"; }
grep -F " 0.7.3-1 500" "$t/policy" > /dev/null && ok "Debian's newer libcamera0.7 at 500" || bad "Debian's 0.7.3-1 is not at 500"
grep -F " 0.1.3 500" "$t/policy" > /dev/null && ok "atoll-session, not named in the file, stays at 500" || { bad "atoll-session is not at 500"; cat "$t/policy"; }

root lc-old "$PREF"; status lc-old install libcamera0.7 0.7.2-1
want "Debian's libcamera0.7 0.7.2-1 installed" "$(upgrade lc-old)" "libcamera0.7 $LC;"
root lc-new "$PREF"; status lc-new install libcamera0.7 0.7.3-1
want "Debian's newer 0.7.3-1 installed: back to Atoll's" "$(upgrade lc-new)" "libcamera0.7 $LC;"
root lc-ours "$PREF"; status lc-ours install libcamera0.7 "$LC"
want "Atoll's build installed" "$(upgrade lc-ours)" ""
root lc-held "$PREF"; status lc-held hold libcamera0.7 "$LC"
want "Atoll's build installed and held (the 6T today)" "$(upgrade lc-held)" ""
root lc-nopref; status lc-nopref install libcamera0.7 0.7.2-1
want "without the file Debian's newer version wins (why the file)" "$(upgrade lc-nopref)" "libcamera0.7 0.7.3-1;"
root nm-new "$PREF"; status nm-new install network-manager 1.58.2-1; status nm-new install libnm0 1.58.2-1
want "Debian's newer network-manager and libnm0 installed" "$(upgrade nm-new)" "libnm0 $NM;network-manager $NM;"
root nm-nopref; status nm-nopref install network-manager 1.58.1-1; status nm-nopref install libnm0 1.58.1-1
want "network-manager without the file" "$(upgrade nm-nopref)" "libnm0 1.58.2-1;network-manager 1.58.2-1;"
root mm-new "$PREF"; status mm-new install modemmanager 1.24.2-3
want "Debian's newer modemmanager installed: back to Atoll's" "$(upgrade mm-new)" "modemmanager $MM;"
root mm-nopref; status mm-nopref install modemmanager 1.24.2-2
want "modemmanager without the file: Debian's newer 1.24.2-3" "$(upgrade mm-nopref)" "modemmanager 1.24.2-3;"

root mu "$PREF"; status mu hold libmutter-51-0 51.0-3+gp1
want "mutter +gp1 held (the phones today): the hold stays until it is lifted, the pin does not override it" "$(upgrade mu)" ""
root mu-free "$PREF"; status mu-free install libmutter-51-0 51.0-3+gp1
want "mutter +gp1 not held: the pin replaces the hold, only a newer +gpN comes" "$(upgrade mu-free)" "libmutter-51-0 51.0-3+gp2;"
root mu-deb "$PREF"; status mu-deb install libmutter-51-0 51.0-4
want "Debian's newer mutter installed: back to VibeOS's build" "$(upgrade mu-deb)" "libmutter-51-0 51.0-3+gp2;"
root mu-nopref; status mu-nopref install libmutter-51-0 51.0-3+gp2
want "mutter without the file: Debian's 51.0-4 (why the pin)" "$(upgrade mu-nopref)" "libmutter-51-0 51.0-4;"

# VibeOS's own packages: what the phone has stays, nothing newer and nothing new comes from VibeOS's archive
root vo "$PREF"; status vo install gnome-shell-extension-vibeos 1:0.1.8; status vo install vibeos-launcher 1:0.1.8
want "VibeOS 0.1.8 installed, the archive offers 0.2.1: it stays at 0.1.8" "$(upgrade vo)" ""
APT_CONFIG=$t/root-vo/apt.conf apt-get -s -q install libvibeos-speech-1-0 > /dev/null 2>&1 &&
	bad "a package new from VibeOS's archive installs" || ok "a package new from VibeOS's archive does not install"
root vo-nopref; status vo-nopref install gnome-shell-extension-vibeos 1:0.1.8; status vo-nopref install vibeos-launcher 1:0.1.8
want "VibeOS 0.1.8 without the file: 0.2.1 (why the pin)" "$(upgrade vo-nopref)" \
	"gnome-shell-extension-vibeos 1:0.2.1;vibeos-launcher 1:0.2.1;"

if [ -r "$VIBEOS" ]; then
	root both "$VIBEOS" "$PREF"; status both install libcamera0.7 0.7.2-1; status both install modemmanager 1.24.2-2
	status both install network-manager 1.58.1-1
	want "with VibeOS's pin too: Atoll's builds, ModemManager among them" "$(upgrade both)" \
		"libcamera0.7 $LC;modemmanager $MM;network-manager $NM;"
	root both-mm "$VIBEOS" "$PREF"; status both-mm install modemmanager 1.24.2-2+surya12
	want "VibeOS's ModemManager +surya12 installed: Atoll's over VibeOS's pin" "$(upgrade both-mm)" "modemmanager $MM;"
	root both-vo "$VIBEOS" "$PREF"; status both-vo install vibeos-launcher 1:0.1.8
	want "with VibeOS's pin too: VibeOS stays at 0.1.8" "$(upgrade both-vo)" ""
else
	echo "  skipped: no VibeOS pin at $VIBEOS"
fi

[ $FAILS = 0 ] || { echo "$FAILS failed"; exit 1; }
echo "all passed"
