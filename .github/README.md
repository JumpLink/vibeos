# Atoll

**Atoll is a phone OS on Debian and GNOME Shell Mobile with GNOME's own look.** It is a fork of
[VibeOS](https://github.com/pulpoff/vibeos) that stays merged with it: the system underneath
(kernels, firmware, `patches/`, gnome-shell-mobile and mutter-mobile, the image build) is VibeOS's,
and our fixes to it go back to VibeOS as pull requests. What Atoll changes is on top:

- GNOME Mobile's own UI with Adwaita, made touch-ready with
  [Priel](https://github.com/atoll-os/priel), instead of a Material look;
- the phone functions of VibeOS's shell extension (always-on display, haptics, the Bluetooth agent,
  charging, …) without its home screen, dock and shade;
- GNOME's apps (GNOME Web, Files, Console, Calculator, Weather, Contacts, Software) in place of VibeOS's in the Atoll
  session, changed through patch queues, plus [Curlew](https://github.com/JumpLink/curlew) for
  messages and [Lotsman](https://github.com/JumpLink/lotsman) as the voice assistant;
- Firefox ESR with postmarketOS's mobile configuration as the second browser (GNOME Web is the default);
- Flatpak with Flathub and FlatPark configured by default.

## Status

Just started (December 2026). This repository is VibeOS's `main` plus Atoll's own parts below.
VibeOS's [README](../README.md) describes the system as it is today. The devices:

| Device | Kernel | State |
| --- | --- | --- |
| OnePlus 6T (`fajita`, arm64) | [linux-fajita](https://github.com/atoll-os/linux-fajita) | the first device |
| HTC One M7 (`m7ul`, armhf) | [linux-m7](https://github.com/atoll-os/linux-m7) | early port: the session runs on the panel, its root over NFS from a host on USB; the armhf packages are built locally and are not in the archive yet |

## Atoll's own parts

| | |
| --- | --- |
| `atoll/` | the Debian source package `atoll`, kept apart from VibeOS's `debian/` |
| `atoll-archive-keyring` | Atoll's apt archive ([atoll-os/atoll-archive](https://github.com/atoll-os/atoll-archive), on GitHub Pages) as an apt source, with the key that signs it; `atoll/tests/archive-keyring.sh` pins the key's fingerprint. A tag `atoll/<version>` publishes the packages as a release (`.github/workflows/release.yml`), and the archive takes them from there |
| `atoll-flatpak-defaults` | Flathub and FlatPark as Flatpak remotes of the system installation, added once (a remote you delete stays deleted), and GNOME Software with its Flatpak plugin as the software center for Flatpaks only (it conflicts with `gnome-software-plugin-deb`, so no PackageKit and no apt updates); `atoll/image/make-kit.sh` makes the image kit that keeps them; `atoll/tests/flatpak-remotes.sh` and `software-center.sh` check it |
| `atoll-session` | Atoll as a session GDM offers next to VibeOS's: GNOME Shell Mobile in the `atoll` mode, which turns on `shell@atoll` and nothing else; `atoll/tests/session-mode.sh` starts a headless GNOME Shell in that mode |
| `gnome-shell-extension-atoll` | `atoll/shell-atoll/`: the phone functions of VibeOS's extension, imported from its installed modules, without its look (two modules so far) |

Build the packages on Debian sid: `cd atoll && dpkg-buildpackage -us -uc -b`.

Try the session without a phone: [`atoll/sim`](../atoll/sim/README.md) runs it in a container,
with a remote control and an MCP server for agents.

How adaptive the shipped apps are (libadwaita widgets, declared widths, touch):
[`atoll/docs/adaptive-apps.md`](../atoll/docs/adaptive-apps.md).

## Branches and merging

- `main`: Atoll. VibeOS's `main` is merged into it regularly.
- Fixes meant for VibeOS are made on a branch from VibeOS's `main`, one fix per pull request with
  its test, and offered at [pulpoff/vibeos](https://github.com/pulpoff/vibeos).
- This README lives in `.github/` so that VibeOS's own `README.md` stays unchanged and merges
  without conflicts.

## Licence

As VibeOS: MIT, see [LICENSE](../LICENSE), unless a file or patch says otherwise.
