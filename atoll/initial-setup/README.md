# initial-setup

GNOME Initial Setup from the [atoll-os/gnome-initial-setup](https://github.com/atoll-os/gnome-initial-setup) fork
(GPL-2.0-or-later), built for Debian sid on arm64 and amd64. The fork is upstream's `51.1` plus the commit in its
`PATCHES.md`: `vendor.conf` can turn existing-user mode back on (`[existing_user] enabled=true`), which a phone needs,
as its user comes with the image.

Atoll does not turn that mode on yet: the pages a phone needs come later. Until then the package behaves as Debian's:
`debian/vendor.conf` (`[pages] skip=language`) is unchanged (Debian's rules install it on Ubuntu only, so the deb has
none) and, without `[existing_user] enabled=true`, the fork acts as upstream.

`build.sh` clones the fork at a pinned commit, takes Debian's own `debian/` directory of the same upstream release
(checked against a sha256), adds a changelog entry and builds. Debian's two quilt patches (the Debian keyboard
configuration, and the revert of the secret-service pull-in) apply to the fork and stay; the build fails when
`debian/patches/series` lists anything else, so a new Debian revision gets looked at. The package has Debian's name at
Debian's version plus `+atollN`, so it replaces Debian's own.

`build.sh` runs no test (`nocheck`). The workflow installs the deb in a fresh container and runs the fork's
`tests/existing-user-mode.sh` (from the pinned commit) against `/usr/libexec/gnome-initial-setup`, with an
installed `vendor.conf`, if there is one, backed up and restored around it (the test writes and removes its own).

## Build locally

```sh
podman run --rm -v "$PWD":/src:Z debian:sid sh /src/atoll/initial-setup/build.sh /src/out
```

## Release

Tag `pkg/atoll-initial-setup/<version>` (`VERSION` in `build.sh`) publishes the deb, `SHA256SUMS` and the source
tarball as a GitHub release.
