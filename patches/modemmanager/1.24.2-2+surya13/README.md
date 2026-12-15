# ModemManager 1.24.2-2+surya13

One build for both phones: [1.24.2-2+surya12](../1.24.2-2+surya12/)'s eleven patches for the POCO X3 NFC, with
eleven of [1.24.2-2+surya3+fajita7](../1.24.2-2+surya3+fajita7/)'s for the OnePlus 6T after them, renumbered and
made again to follow them, so one package serves both. Both phones' modems are Qualcomm SoCs the `qcom-soc` plugin
drives over QRTR, so the six patches +surya12 gates to that plugin reach the 6T with this build too: 0006's
provisioning-session activation is what the 6T needs over QRTR as well, and 0013 and 0019 to 0022 came from the
6T in the first place. The terse state and the MTU patch, written from the 6T, now act on the POCO X3 NFC too,
whose data link is the same multiplexed rmnet over IPA. Every other modem keeps upstream's behaviour for those six.

| Patch | What it does |
| --- | --- |
| `0001-qmi-retry-answer-while-call-in-setup.patch` | QMI: retry answering while a call is still in setup (`qcom-soc` only) |
| `0002-generic-net-port-cgact.patch` | generic bearer: connect a net port tagged `ID_MM_NET_CGACT` with `+CGACT` and `+CGCONTRDP` |
| `0003-generic-net-port-data.patch` | generic plugin: a net port tagged `ID_MM_NET_CGACT` is a data port |
| `0004-netlink-transaction-use-after-free.patch` | netlink: don't call a transaction's completion function after freeing it |
| `0005-qmi-bind-wds-clients-to-primary-subscription.patch` | QMI: bind each bearer WDS client to the primary subscription (`qcom-soc` only) |
| `0006-qmi-activate-primary-gw-provisioning-session.patch` | QMI: activate the primary GW provisioning session when there is none (`qcom-soc` only) |
| `0007-qmi-retry-start-network-while-emm-not-ready.patch` | QMI: retry Start Network while EMM is not ready right after attach (`qcom-soc` only) |
| `0008-qmi-short-timeout-for-init-location-indications.patch` | QMI: wait 1 s, not 10 s, for the two location indications read during modem init (`qcom-soc` only) |
| `0009-skip-unmapped-carrier-config-and-recheck-registration-sooner.patch` | skip the carrier config load when there is no carrier mapping file; while connecting, recheck the registration every second (`qcom-soc` only) |
| `0010-qmi-no-assisted-gps.patch` | QMI: GPS without assistance only (`GPS_NMEA`, `GPS_RAW`), never A-GPS (MSA, MSB) |
| `0011-base-call-send-dtmf-while-dialing-or-ringing-out.patch` | Call.SendDtmf while the call is dialing or ringing out too, not only once it is active: a voice menu that answers with early media takes keys before the call is answered |
| `0012-base-manager-fix-cleanup-of-multiplexed-bearers.patch` | upstream `0edcb916ad2b`: the assert when several multiplexed bearers are cleaned up |
| `0013-modemmanager-handle-qmi-dms-operating-mode-shuttin.patch` | upstream `31cbf9c1bef0`: handle the QMI DMS operating mode "shutting down" |
| `0014-base-manager-fix-use-after-free-of-polkit-authenti.patch` | upstream `f994d6067645`: a use-after-free of the polkit authentication |
| `0015-shared-qmi-fix-uaf-on-duplicate-list-configs-indic.patch` | upstream `46a91399ca18`: a use-after-free on duplicate list-configs indications |
| `0016-ifaces-fix-uafs-in-signal-handlers-when-hot-unplug.patch` | upstream `2b1aaca4a0f7`: use-after-frees in signal handlers when a modem goes away |
| `0017-broadband-modem-fix-receiving-multipart-sms-from-o.patch` | upstream `ef88093931ce`: receiving a multipart SMS from one's own number |
| `0018-sms-sanitize-decoded-alphanumeric-sms-addresses.patch` | upstream `1ee3a443b127`: sanitize decoded alphanumeric SMS addresses |
| `0019-base-bearer-broadband-modem-add-terse-state-to-bearers.patch` | upstream MR [!1511](https://gitlab.freedesktop.org/mobile-broadband/ModemManager/-/merge_requests/1511), 1/2: bearers get a terse step, undone on resume |
| `0020-bearer-qmi-disable-wds-event-reports-in-terse-state.patch` | MR !1511, 2/2: the QMI bearer turns its WDS event reports off in that step |
| `0021-broadband-modem-disable-profile-manager-events-in-terse.patch` | the 3GPP profile manager's unsolicited events off in the terse state too, on again on resume |
| `0022-bearer-qmi-limit-the-reported-mtu-to-the-link.patch` | the QMI bearer reports no larger MTU than its multiplexed link accepts |

`series` lists them in order. Debian's 1.24.2-2 has no `debian/patches` of its own. 0012 to 0018 are `git
format-patch` output of the upstream commits, 0019 and 0020 of the merge request's (it is not merged yet), their
authorship kept. Of +surya3+fajita7's other patches, 0001 to 0003 are +surya12's 0001 to 0003 byte for byte, and
its 0005 — upstream `9317cbc4702c`'s fix of the netlink transaction completion use-after-free — fixes the same call
as +surya12's 0004, which also takes an NLMSG_ERROR's error from its own header; each of the two is in this series
once. 0006 and 0013 both change `src/mm-broadband-modem-qmi.c`: 0006 activates the primary GW provisioning session
in the unlock check, 0013 handles the DMS operating mode "shutting down" in the power-state flow, and neither
touches the other's code.

## Why 0019 to 0021

ModemManager runs with `--test-quick-suspend-resume` on VibeOS, so the modem stays connected while the phone sleeps,
and the modem is a wakeup source (QRTR over glink on Qualcomm SoCs). Before suspend ModemManager enters a "terse
state" that turns off the unsolicited events it does not need while the host sleeps; Debian's 1.24.2 turns off only
the 3GPP registration events there. Two more kinds of message kept waking a OnePlus 6T 1 ms after it suspended:

- the QMI bearer's WDS event reports, which its handler only logs: "Dormancy Status: traffic-channel-dormant" for the
  IMS bearer woke 4 of 4 suspends. 0019 and 0020 (MR !1511, written for the OnePlus 6) turn them off in the terse
  state and on again on resume;
- the WDS "Profile Changed" indication of the 3GPP profile manager, sent as NetworkManager disconnects the data
  bearer on sleep: with 0019 and 0020 alone it still woke 4 of 4 suspends. 0021 turns these events off as a terse
  step too, and on resume turns them on again and emits one profile manager "Updated", as profiles may have changed
  meanwhile.

With all three, 4 of 4 suspends of 120 s on the 6T ran the full time with the cable in, and the SoC reached deep
sleep in each. On the 6T this is one of two changes deep sleep needs; the other is in NetworkManager, which
disconnected the IMS bearer on sleep.

## Why 0022

On Qualcomm SoCs the data bearer runs on a multiplexed rmnet link (`qmapmux0.0`) over the IPA interface
`rmnet_ipa0`, whose MTU is at most 1500. The kernel creates the link with what that leaves after the MAP header: 1496,
or 1492 with checksum offload. The modem still reports an MTU of 1500, ModemManager passes it on, and NetworkManager
cannot set it on the link: `do-change-link: failure 22 (Invalid argument), setting MTU to requested size is not
possible`, at connect and then every 30 seconds, 60 times in half an hour on the 6T. A Fairphone 5 logs the same.
0022 reads the link's MTU from sysfs and reports that when the modem's is larger.

## Base

Debian source package `modemmanager` 1.24.2-2 (`modemmanager_1.24.2-2.dsc`, sha256
`51f3682ceb1f0ba154107d9cf2f75218b332823be19302c875d8d6874f1694a2`), from the Debian archive or snapshot.debian.org.

## Rebuild

    apt-get source modemmanager=1.24.2-2    # or dget the .dsc from snapshot.debian.org
    cd modemmanager-1.24.2
    mkdir -p debian/patches
    cp PATCHES/modemmanager/1.24.2-2+surya13/*.patch debian/patches/
    cp PATCHES/modemmanager/1.24.2-2+surya13/series debian/patches/series
    dch -v 1.24.2-2+surya13 -D unstable "VibeOS: one build for the POCO X3 NFC and the OnePlus 6T: QMI fixes for qcom-soc, upstream fixes, modem events off while the host sleeps, MTU the link accepts"
    dpkg-buildpackage -b -uc -us            # on arm64 (or in an arm64 chroot)

## Shipped in

Not yet: a record until both phones have run it. When they have, one build replaces +surya12 in the POCO X3 NFC's
image and +surya3+fajita7 on the OnePlus 6T.

## Licence

GPL-2.0-or-later (the daemon and its plugins, which these patches change); libmm-glib is LGPL-2.1-or-later. See
Debian's `debian/copyright`.

## How this set was checked

0001 to 0011 are +surya12's files, byte for byte. 0012 to 0022 are +surya3+fajita7's 0004 and 0006 to 0015: each
keeps its message — description, authorship, upstream commit, the merge request's From lines for 0019 and 0020 —
and its hunks were made again as the difference from the tree after 0011. On Debian's pristine 1.24.2-2 tree the
+surya12 half applies as it ships (0010 with its 16-line offset, as in +surya12; no fuzz), 0012 to 0022 after it
with no offsets and no fuzz, and the result equals the tree the two sets' own patches make stepwise.
[`image/test/mm-terse-test.sh`](../../../image/test/mm-terse-test.sh) applies this series and checks that the terse
state quiets the bearers' event reports and the profile manager events, that resume turns them on again, and that
0006's provisioning code and 0013's operating-mode code sit together in `src/mm-broadband-modem-qmi.c`. Not built
yet: no arm64 chroot has run for this set, so no compiled binary and no runtime trial stand behind it; the checks
are the series application and the test script.
