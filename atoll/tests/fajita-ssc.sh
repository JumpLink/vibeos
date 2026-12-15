#!/bin/sh
# 82-atoll-fajita-ssc.rules: iio-sensor-proxy gets the OnePlus 6T's SSC accelerometer and proximity sensor, and only on
# the 6T. The rule's own PROGRAM runs against a fake device-tree compatible of the 6T and of another sdm845 phone.
#
# fajita-ssc.sh [DIR|PKG.deb]  the rule in DIR (system/ next to tests/ by default), or as the .deb installs it
#                              (unpacked with ar and tar, no dpkg needed)
set -eu

here=$(cd "$(dirname "$0")" && pwd)
FAILS=0
ok() { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }

src=${1:-$here/../system}

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/root"

case $src in
*.deb)
	src=$(cd "$(dirname "$src")" && pwd)/$(basename "$src")
	(cd "$t/root" && m=$(ar t "$src" | grep '^data\.tar') && case $m in
		*.xz) ar p "$src" "$m" | tar -xJ ;;
		*.zst) ar p "$src" "$m" | zstd -dc | tar -x ;;
		*) ar p "$src" "$m" | tar -x ;;
		esac)
	;;
*)
	install -D -m 644 "$src/82-atoll-fajita-ssc.rules" "$t/root/usr/lib/udev/rules.d/82-atoll-fajita-ssc.rules"
	;;
esac

rules=$t/root/usr/lib/udev/rules.d/82-atoll-fajita-ssc.rules
echo "the 6T's SSC accelerometer and proximity sensor (udev rule)"

[ -f "$rules" ] && ok "installed in /usr/lib/udev/rules.d" || { fail "not installed: $rules"; exit 1; }

# after iio-sensor-proxy's 80 rule, which sets the light and compass sensors this rule adds to
case $(basename "$rules") in
8[1-9]-*) ok "ordered after iio-sensor-proxy's 80 rule" ;;
*) fail "not ordered after 80-iio-sensor-proxy.rules" ;;
esac

if command -v udevadm >/dev/null 2>&1; then
	udevadm verify --no-summary "$rules" && ok "udevadm verify" || fail "udevadm verify"
else
	echo "  skip: no udevadm"
fi

line=$(grep -v '^#' "$rules" | grep .)
[ "$(printf '%s\n' "$line" | wc -l)" = 1 ] && ok "one rule" || fail "more than one rule"
printf '%s\n' "$line" | grep -q 'SUBSYSTEM=="misc", KERNEL=="fastrpc-adsp",' && ok "matches the fastrpc-adsp device" ||
	fail "does not match the fastrpc-adsp device"
printf '%s\n' "$line" | grep -q 'ENV{IIO_SENSOR_PROXY_TYPE}+="ssc-accel ssc-proximity"$' &&
	ok "adds ssc-accel and ssc-proximity to the proxy's list" || fail "does not add ssc-accel ssc-proximity"

# the rule's PROGRAM, with the device tree's compatible file swapped for a fake one
prog=$(printf '%s\n' "$line" | sed -n 's/.*PROGRAM=="\([^"]*\)".*/\1/p')
case $prog in
*/proc/device-tree/compatible) ;;
*) fail "PROGRAM does not read /proc/device-tree/compatible: $prog" ;;
esac
check() { # check NAME COMPATIBLE... : the rule's PROGRAM on a compatible file of these strings, NUL-separated
	name=$1
	shift
	[ $# = 0 ] || printf '%s\0' "$@" > "$t/compatible"
	# shellcheck disable=SC2086 # PROGRAM is split on spaces, as udev splits it
	set -- $(printf '%s\n' "$prog" | sed "s#/proc/device-tree/compatible#$t/compatible#")
	"$@"
}
check 6t oneplus,fajita qcom,sdm845 && ok "applies on the OnePlus 6T" || fail "does not apply on the OnePlus 6T"
check 6 oneplus,enchilada qcom,sdm845 && fail "applies on the OnePlus 6" || ok "leaves the OnePlus 6 alone"
check poco xiaomi,beryllium qcom,sdm845 && fail "applies on another sdm845 phone" || ok "leaves other sdm845 phones alone"
rm -f "$t/compatible"
check none && fail "applies without a device tree" || ok "leaves a machine without a device tree alone"

[ "$FAILS" = 0 ] || { echo "$FAILS failed"; exit 1; }
echo "all ok"
