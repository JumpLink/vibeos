# libcamera 0.7.2-1+surya21+fajita12

[+fajita11](../0.7.2-1+surya21+fajita11/) unchanged, and one patch by Pascal Garber that adds the OnePlus 6T's tuning
files.

| Patch | What it does |
| --- | --- |
| everything in +fajita11's `series` | see there |
| `fajita-0020-ipa-simple-Add-tuning-files-for-the-OnePlus-6T-s-sen.patch` | soft ISP: `imx519.yaml`, `imx376.yaml` and `imx371.yaml`, installed next to `uncalibrated.yaml` |

The soft ISP loads `<sensor>.yaml` and falls back to `uncalibrated.yaml`. Until now the 6T's files came separately
with the [kernel release](https://github.com/JumpLink/linux-fajita/releases/tag/fajita-7.4.0-rc2-2); with this patch
the package installs them. Each file holds:

- the black level from Lolren's [oneplus6t-pmos-fixes](https://github.com/lolren/oneplus6t-pmos-fixes);
- lens shading tables from our own flat-field captures (17x17, the two rotations of the phone averaged), applied at
  80%;
- an identity colour matrix, a placeholder until a ColorChecker is measured, with saturation 1.4 and contrast 1.1;
- an exposure target: 1.1 for the IMX519, measured indoors under lamp light; 1.3 for the IMX376 and 1.1 for the
  IMX371, both provisional and not checked in daylight;
- for the two rear cameras, the lens code autofocus scans from (400).

The front camera's flat field was uneven (its two rotations differ by 29%), and its lens shading brightens the corners
too much. Each file says what in it is provisional. The patch carries a libcamera test,
`test/ipa/soft_simple_tuning.cpp`, which loads each file through `createAlgorithms()` as the IPA's `init()` does.

`series` lists all 34 in the order they were applied. They go after Debian's own `debian/patches/series`.

## Base

Debian source package `libcamera` 0.7.2-1 (`libcamera_0.7.2-1.dsc`, sha256
`b162125bb8d26641b3b71ed32d344a06ae7fb4e732043db7a081615ffd039983`).

## Rebuild

    apt-get source libcamera=0.7.2-1        # or dget the .dsc from snapshot.debian.org
    cd libcamera-0.7.2
    cp PATCHES/libcamera/0.7.2-1+surya21+fajita12/*.patch debian/patches/
    cat PATCHES/libcamera/0.7.2-1+surya21+fajita12/series >> debian/patches/series
    dch -v 0.7.2-1+surya21+fajita12 -D unstable "VibeOS: OnePlus 6T cameras, tuning files for the three sensors"
    dpkg-buildpackage -b -uc -us            # on arm64

## Shipped in

Not in a VibeOS image yet. Built this way, it runs on the OnePlus 6T with the kernel branch
[op6t-camera](https://github.com/JumpLink/linux-fajita/tree/op6t-camera), as +fajita1 does.

## Licence

LGPL-2.1-or-later, as the files they change, except the +surya20 changes to the BSD-2-Clause shader
`src/libcamera/shaders/bayer_1x_packed.frag`; see Debian's `debian/copyright`. The three tuning files are
CC0-1.0, as `uncalibrated.yaml`.

## How this set was checked

[`image/test/libcamera-tuning-fajita-test.sh`](../../../image/test/libcamera-tuning-fajita-test.sh) checks that the
series is +fajita11's plus the new patch and applies it to the source from snapshot.debian.org. For each of the three
files it then checks that the file is installed, that the soft ISP registers every algorithm it names and reads every
key it sets, that the lens shading grids are 17x17 per channel and that the exposure target lies in [1, 5]. The check
fails on +fajita11 (no files) and, with the files copied in, on the image's libcamera (+surya20 with +surya21), which
has no Lsc and reads neither the target nor contrast and saturation.
