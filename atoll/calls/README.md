# calls

GNOME Calls from the [atoll-os/calls](https://github.com/atoll-os/calls) fork (GPL-3.0-or-later), built for Debian sid
on arm64 and amd64. The fork is upstream's `v51.1` plus the commits in its `PATCHES.md`; today that is `PATCHES.md`
only, so the code is upstream's.

Calls is a GTK4/libadwaita phone app. Its `org.gnome.Calls.Call` D-Bus objects are what the shell's proximity code
already watches, and VibeOS's own dialer is not Adwaita. That is why Atoll moves its phone app here.

`build.sh` clones the fork at a pinned commit, takes Debian's own `debian/` directory of the same upstream release
(checked against a sha256), adds a changelog entry and builds. Unlike clocks, Debian's `debian/patches` are kept: two
quilt patches that disable tests (`application`, the flaky `sip`). `build.sh` checks with `patch --dry-run` that they
apply on the fork, then `dpkg-buildpackage` applies them as Debian does. The package has Debian's name at Debian's
version plus `+atollN`, so it replaces Debian's own.

`libcall-ui`, which upstream pulls as a meson wrap, is fetched at the wrap's pinned revision and also goes into the
source tarball.

The tests are not run by `build.sh` (`nocheck`).

Not switched yet: `gnome-calls` is not in `atoll-apps` and the `dialer` role in `atoll/session/apps` stays `later`
until a call test on the OnePlus 6T.

## Build locally

```sh
podman run --rm -v "$PWD":/src:Z debian:sid sh /src/atoll/calls/build.sh /src/out
```

## Release

Tag `pkg/atoll-calls/<version>` (`VERSION` in `build.sh`) publishes the deb, `SHA256SUMS` and the source tarball as a
GitHub release.
