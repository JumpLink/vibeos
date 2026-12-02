# mesa 26.2.8-1+nx1

Mesa for the Nintendo Switch (Tegra X1, codename `nx`): Debian's `mesa` 26.2.8-1 with two patches to its `tegra`
gallium driver. On the Switch the display (`tegra` DRM) and the GPU (`nouveau`, GM20B) are separate devices; Mesa's
`tegra` driver opens the display's card and renders through `nouveau`. Without these patches every GL client and
every compositor crashes there. Vulkan (NVK) does not go through the `tegra` driver and needs neither.

| Patch | What it does |
| --- | --- |
| `nx-tegra-unwrap-framebuffer-and-clear-surfaces.patch` | the framebuffer and clear surfaces `tegra` hands to `nouveau` are `nouveau`'s own, not `tegra`'s wrappers: without it the first clear segfaults in `nvc0_validate_fb()`. Upstream Mesa commit `c4ab4610147ea70bd04a1dd192c67482d59e09c1` (main, 2026-11-30, MR 45355), unchanged; no release carries it yet |
| `nx-tegra-wrap-only-the-context-hooks-the-gpu-has.patch` | `tegra` installs its wrappers for `set_device_reset_callback`, `dump_debug_state` and `fence_server_sync` only when `nouveau` has the hook: the wrapper jumped to `nouveau`'s NULL hook, and the compositor segfaulted at address 0 in `eglCreateContext` (cage, 2026-12-02). Not upstream yet |

`series` lists them in order, after Debian's own `debian/patches/series`. `debian/rules` is Debian's: on arm64 it
already builds the `tegra` and `nouveau` gallium drivers and NVK.

## Base

Debian source package `mesa` 26.2.8-1 (`mesa_26.2.8-1.dsc`; `mesa_26.2.8.orig.tar.xz` sha256
`58878dbad3a4bf7ec29639f5db8e2905631a52169729282a2f2614adf3cecbcf`, `mesa_26.2.8-1.debian.tar.xz` sha256
`d16e980e3e0b48b19ec2ff8783d840342f1d6407f854382ca72ddc1660bb2b1b`).

## Rebuild

    apt-get source mesa=26.2.8-1            # or dget the .dsc from snapshot.debian.org
    cd mesa-26.2.8
    mkdir -p debian/patches/nx
    for p in $(cat PATCHES/mesa/26.2.8-1+nx1/series); do
      cp PATCHES/mesa/26.2.8-1+nx1/$p debian/patches/nx/
      echo nx/$p >> debian/patches/series
    done
    dch -v 26.2.8-1+nx1 -D unstable "Nintendo Switch: tegra gallium fixes (upstream c4ab4610, context hooks)"
    DEB_BUILD_OPTIONS=nocheck dpkg-buildpackage -b -uc -us   # on arm64 (Debian sid)

Without an arm64 machine, a rootless arm64 container under qemu-user does it, for example
`podman run --arch arm64 docker.io/library/debian:sid` with `deb-src` added and `apt-get build-dep mesa=26.2.8-1`.

## Shipped in

Not shipped yet: the Switch has no VibeOS image. These packages ran on the Switch's mainline kernel (`linux-nx`) in a
Debian unstable tree: `kmscube` at 60 fps on the panel (renderer `tegra`), `vkcube` (NVK) and `weston-simple-egl`
under cage. Mesa 26.3.1 with the same two patches also runs both clients under mutter 51.1.

## Licence

MIT, as `src/gallium/drivers/tegra/`. See Debian's `debian/copyright` for the per-file terms.

## How this set was checked

Both patches apply to Debian's 26.2.8 source with Debian's patches applied (offsets only). The arm64 build
(`dpkg-buildpackage -b`, `nocheck`, in `debian:sid` under qemu-user, 229 min) logs `applying nx/` for both, and its
meson summary lists the `tegra` and `nouveau` gallium drivers and the `nouveau` (NVK) Vulkan driver.
