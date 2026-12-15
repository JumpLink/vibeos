#!/bin/sh
# atoll-clock-after-rtc: timesyncd is restarted (which restores the clock from its clock file) only when the clock is
# behind that file's time, against a fake RTC sysfs directory and a stub systemctl. Also the udev rule and the unit
# that start it.
#
# clock-after-rtc.sh [DIR|PKG.deb]  the helper in DIR (system/ next to tests/ by default), or as the .deb installs it
#                                   (unpacked with ar and tar, no dpkg needed)
set -eu

here=$(cd "$(dirname "$0")" && pwd)
FAILS=0
ok() { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }

src=${1:-$here/../system}

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/root" "$t/bin" "$t/rtc0"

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
	install -D -m 755 "$src/atoll-clock-after-rtc" "$t/root/usr/libexec/atoll-clock-after-rtc"
	install -D -m 644 "$src/atoll-clock-after-rtc.service" "$t/root/usr/lib/systemd/system/atoll-clock-after-rtc.service"
	install -D -m 644 "$src/61-atoll-clock-after-rtc.rules" "$t/root/usr/lib/udev/rules.d/61-atoll-clock-after-rtc.rules"
	;;
esac

helper=$t/root/usr/libexec/atoll-clock-after-rtc
unit=$t/root/usr/lib/systemd/system/atoll-clock-after-rtc.service
rules=$t/root/usr/lib/udev/rules.d/61-atoll-clock-after-rtc.rules

echo "clock after the RTC ($src)"
[ -x "$helper" ] && ok "/usr/libexec/atoll-clock-after-rtc is there" || fail "no executable /usr/libexec/atoll-clock-after-rtc"
[ -f "$unit" ] && ok "the unit is there" || fail "no /usr/lib/systemd/system/atoll-clock-after-rtc.service"
[ -f "$rules" ] && ok "the udev rule is there" || fail "no /usr/lib/udev/rules.d/61-atoll-clock-after-rtc.rules"

grep -qx 'ExecStart=/usr/libexec/atoll-clock-after-rtc' "$unit" && ok "the unit runs the helper" ||
	fail "the unit does not run /usr/libexec/atoll-clock-after-rtc"
grep -qx 'After=systemd-timesyncd.service' "$unit" && ok "the unit runs after timesyncd" ||
	fail "the unit is not ordered after timesyncd"
grep -q '^ACTION=="add", SUBSYSTEM=="rtc", KERNEL=="rtc0",.*ENV{SYSTEMD_WANTS}+="atoll-clock-after-rtc.service"' "$rules" &&
	ok "rtc0's add event wants the unit" || fail "the udev rule does not start the unit for rtc0"
if command -v udevadm > /dev/null && udevadm verify --help > /dev/null 2>&1; then
	udevadm verify --no-summary "$rules" && ok "udevadm verify" || fail "udevadm verify"
fi

# a stub systemctl that records its arguments
printf '#!/bin/sh\necho "$*" >> "%s/systemctl.log"\n' "$t" > "$t/bin/systemctl"
chmod +x "$t/bin/systemctl"
clock=$t/clock
touch "$clock"
run() {
	rm -f "$t/systemctl.log"
	PATH="$t/bin:$PATH" ATOLL_RTC="$t/rtc0" ATOLL_TIMESYNC_CLOCK="$clock" ATOLL_RTC_WAIT=${WAIT:-0} "$helper" > "$t/out" 2>&1
}
restarted() { [ "$(cat "$t/systemctl.log" 2> /dev/null)" = "try-restart systemd-timesyncd.service" ]; }

echo 1 > "$t/rtc0/hctosys"
touch -d '+1 day' "$clock"
run && restarted && ok "clock behind the saved time: timesyncd restarted" ||
	{ fail "clock behind the saved time: timesyncd not restarted"; cat "$t/out"; }
grep -q 'restarting timesyncd' "$t/out" && ok "it says why" || fail "no log line"

touch -d '-1 day' "$clock"
run && ! restarted && ok "clock past the saved time: nothing done" || fail "clock past the saved time: timesyncd restarted"

# the RTC is there but the kernel has not read it yet: the helper waits, then checks
echo 0 > "$t/rtc0/hctosys"
touch -d '+1 day' "$clock"
s=$(date +%s)
WAIT=3 run && restarted && ok "RTC not read into the clock: waited, then restarted" ||
	fail "RTC not read into the clock: timesyncd not restarted"
[ $(($(date +%s) - s)) -lt 5 ] && ok "the wait is bounded" || fail "the wait took $(($(date +%s) - s)) s"

rm -f "$clock"
run && ! restarted && ok "no clock file: nothing done" || fail "no clock file: timesyncd restarted or failed"

[ $FAILS = 0 ] || { echo "$FAILS failed"; exit 1; }
echo "all passed"
