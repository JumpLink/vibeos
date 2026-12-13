Atoll @VERSION@ for the OnePlus 6T (fajita). A pre-release, installed on one 6T so far.

Read `INSTALL-fajita.txt` (attached) before anything else. It says what is erased, what is kept, how to try the boot
image without writing the boot partition, and how to go back. Installing the system zip erases the phone's internal
storage.

On the first start the lock screen asks for a PIN of your own before anything else; until you choose it, the
account has VibeOS's published default password.

## What is in it

- `atoll-@VERSION@-system.zip`: Atoll's system image (VibeOS's generic arm64 system image with Atoll's shell and
  session; `atoll` is the default session) as a LineageOS recovery zip.
- `atoll-@VERSION@-device-fajita.zip`: the 6T's device layer (kernel, modules, firmware, the phone's settings, the
  +fajita builds of libcamera, ModemManager and NetworkManager), made by VibeOS's `nura-to-vibeos`.
- `atoll-@VERSION@-device-fajita-boot.img`: the same boot image for `fastboot boot`, which writes nothing.
- `SHA256SUMS`, `INSTALL-fajita.txt`.

@SPLIT@

## Inputs

The system image (`inputs.txt` of the build):

```
@SYSTEM_INPUTS@
```

The device zip:

```
@DEVICE_INPUTS@
```

Checksums of the assets:

```
@SHA256SUMS@
```

## Measured on the 6T

From rc1 on one 6T (2026-12-13) where it says so; the rest is open. Fill in before this stops being a draft;
leave a line out rather than guess it. A row of the first table that fails stops the release; a row of the second
that fails moves to the known gaps.

| Needed for the release | Result |
|---|---|
| The zips install from recovery as `INSTALL-fajita.txt` says | rc1: yes, by its steps since rc1 |
| The way back in `INSTALL-fajita.txt` works | |
| First boot ends in Atoll's session, locked, with the PIN pad | rc1: yes, the first-PIN dialog came first |
| The PIN unlocks the session and the login keyring | rc1 with `+atoll7`, after a restart: yes, no password dialog |
| Wi-Fi | rc1: yes (SSH and the restore went over it) |
| Mobile data | rc1: yes, two HTTPS pages fetched over the modem's interface alone, not Wi-Fi |
| One call in and one out, audio both ways | |
| One SMS in and one out | |
| Data restored from a backup, file counts match | rc1: yes, all 12 groups of the backup |

| Measured, not needed for the release | Result |
|---|---|
| Starts by itself from `boot_a`, without the PC | rc1: yes, SSH answered 40 s after the restart |
| Boots with `fastboot boot` (boot image only) | rc1: yes, twice with `fastboot reboot-bootloader` between |
| Suspend and wake | |
| A photo with one back camera in Snapshot | |
| Rotation and its suggestion | |
| On-screen keyboard with word suggestions | |
| Quick settings and the flashlight | |
| GNOME Software installs a Flatpak | |
| Restart to Bootloader | |
| Battery over one day | |
| Time to first boot | |

Calls and SMS use VibeOS's Phone and Messages apps; Atoll's own choices for those roles come later.

## Known gaps

- Installed on one 6T (rc1). The boot image went to the boot partition from the running system; `fastboot flash`
  is not yet tried.
- The install keeps no copy of the partition table from before it.
- Until the PIN is chosen the account keeps the published password; SSH is off in the image.
- The kernel is a release candidate of Linux 7.4 for the sdm845 (see `fajita-mainline.md` in the sources for what
  does and does not work).
- What the device zip carries over from Nura's build and what it leaves out is in its report; this release does not
  repeat it.
- Not in this preview: GNOME Settings with Change PIN, the fingerprint reader, passkeys, and a measured day without
  a crash of the shell.

## VibeOS's session is the fallback

The image carries both sessions. If Atoll's session does not start, choose VibeOS's at the login screen, or build the
image again with `ATOLL_DEFAULT_SESSION=vibeos` (workflow input `session` of `image.yml`).
