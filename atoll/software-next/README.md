# software-next

GNOME Software "next" from Atoll's fork [atoll-os/gnome-software](https://github.com/atoll-os/gnome-software)
(GPL-2.0-or-later), built for Debian sid on arm64 and amd64. The fork's branch `atoll-51` is
[gnome-software-next](https://gitlab.gnome.org/user_c1a5830a/gnome-software-next)'s `next` plus the commits in the
fork's own `PATCHES.md`; Atoll's changes to Software (Priel's touch widgets, a system update for Atoll) go there.

`build.sh` clones the fork at a pinned commit, copies its `build-aux/debian` to `debian/`, installs the build
dependencies from that control file and runs the fork's own `.gitlab-ci/build-deb.sh`. The packages have Debian's
names (`gnome-software`, `gnome-software-common`, `gnome-software-plugin-flatpak`, …) at Debian's version plus
`+next<commit time>`, so they replace Debian's own.

Atoll's `atoll-flatpak-defaults` conflicts with `gnome-software-plugin-deb`: install only
`gnome-software`, `gnome-software-common` and `gnome-software-plugin-flatpak`, never the deb plugin
(`gnome-software-plugin-flatpak` provides `gnome-software-plugin`, which `gnome-software` accepts instead).

## Build locally

```sh
podman run --rm -v "$PWD":/src:Z debian:sid sh /src/atoll/software-next/build.sh /src/out
```

## Release

Tag `pkg/atoll-software-next/<version>` (`VERSION` in `build.sh`) publishes the debs, `SHA256SUMS` and the
source tarball as a GitHub release.
