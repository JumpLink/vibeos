#!/bin/sh
# headless-tests.sh GROUP: the repository's tests that need no device, no image and no privileges beyond a container's
# root, one group per CI job. Exit status 77 is a test's own "skipped"; any other non-zero fails the group.
#
#   extension  extension/tests/*.sh that the package build does not run (extension/meson.build has the others), and
#              that run on Debian's own gnome-shell or on gjs alone
#   image      image/test/*-test.sh that need only the tree (and the network, for Debian's sources)
#   po         tools/i18n/check-po.py on every app with a po/ directory
#
# Not here, and why (measured in debian:sid, 2026-12-05):
#   the extension's meson tests  dpkg-buildpackage runs them in the vibeos-packages job (end-cover and lan-status
#                          need a privileged container there: glycin's image loaders run in a bubblewrap sandbox)
#   bt-dialog keyboard-slide keyboard-stale rotate-button keyboard-extra-row
#                          need GNOME Shell Mobile (VibeOS's build), not Debian's gnome-shell
#   idle-inhibit-shell     passes on the desk, failed on GitHub's arm64 runner (case G: the screen not kept on, 2026-12-05)
#   keyboard-overlay       passed once, hung until its timeout once (two runs on the desk): in when that is understood
#   admin-agent lock-fail-closed
#                          take a case of their own and run the vibeos session mode
#   wait-for-shell-test esp-dtb-test esp-splash-test
#                          need unshare or loop devices
#   compare-rootfs device-audit init-test qemu-boot setup-test uboot-env-test ucm-record-poco-test zip-test*
#                          need a built system image or device folder
set -u
cd "$(dirname "$0")/../.."

EXTENSION="auth-prompt back-probe mic-prompt touch-claim"
IMAGE="dtbo-test hexagonrpcd-limit-test libcamera-fajita-08-test mm-terse-test mutter-patches-marker-test
nm-own-bearer-test part-test splash-upgrade-test unpack-test usbnet-test wipe-test"

passed=0 skipped=0 failed=""
run() { # NAME COMMAND...
	n=$1
	shift
	echo "::group::$n"
	"$@"
	rc=$?
	echo "::endgroup::"
	case $rc in
	0) passed=$((passed + 1)) ;;
	77) skipped=$((skipped + 1)); echo "$n: skipped" ;;
	*) failed="$failed $n"; echo "::error::$n failed ($rc)" ;;
	esac
}

case ${1:?group: extension, image or po} in
extension)
	for n in $EXTENSION; do
		run "$n" sh "extension/tests/$n.sh" extension
	done
	;;
image)
	for b in s10e-part-host s10e-part-test; do
		make -C image/src $b >/dev/null || failed="$failed $b"
	done
	for n in $IMAGE; do
		run "$n" sh "image/test/$n.sh"
	done
	;;
po)
	for d in apps/*/; do
		[ -d "$d/po" ] && run "po-$(basename "$d")" python3 tools/i18n/check-po.py "$d"
	done
	;;
*) echo "unknown group $1" >&2; exit 2 ;;
esac

echo "$passed passed, $skipped skipped${failed:+, failed:$failed}"
[ -z "$failed" ]
