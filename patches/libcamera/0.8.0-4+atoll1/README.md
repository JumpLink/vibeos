# libcamera 0.8.0-4+atoll1

Debian's libcamera 0.8.0-4 and eleven patches on top of it that make the OnePlus 6T's three Sony sensors (IMX371 front,
IMX376 and IMX519 rear) work with the soft ISP.

The 0.7.2-1 series ([+surya21+fajita14](../0.7.2-1+surya21+fajita14/)) is not carried over: 0.8 replaced the soft ISP's
`src/ipa/simple` with a split between the soft ISP's own `src/ipa/softisp` algorithms and libipa's `src/ipa/libipa`
implementations of AGC, AWB, colour correction and lens shading. Most of the VibeOS patches and half of the OnePlus 6T
patches tune code that 0.8 no longer has. This series keeps what the 6T still needs and drops what 0.8 already does.

| No. | Author | What it does |
| --- | --- | --- |
| gst | VibeOS | disconnects `requestCompleted` when the camera is closed |
| 0001 | Lolren | sensor helper for the IMX371 (front): gain 1024 / (1024 - code), 10-bit black level 64 |
| 0002 | Lolren | the same helper for the IMX376 (rear, second camera) |
| 0003 | Lolren | the same helper for the IMX519 (rear, main camera) |
| 0004 | Lolren | sensor properties: unit cell size and test-pattern modes of the IMX371 and IMX376 |
| 0006 | Lolren | GPU debayer: the statistics cover the part of the sensor frame the picture shows |
| 0007 | Lolren | Adjust: gamma, contrast and saturation defaults come from the tuning file; ported to `softisp/algorithms/adjust.cpp` |
| 0010 | Pascal Garber | contrast: the S-curve runs on the gamma-encoded value, in both GPU shaders and the CPU lookup table |
| 0017 | Pascal Garber | phase-detection pixels are replaced by the mean of their same-colour neighbours; ported to `std::span` |
| 0020 | Pascal Garber | the three tuning files in `src/ipa/softisp/data/`, installed next to `uncalibrated.yaml` |
| 0021 | Pascal Garber | the packed raw shader reads all 10 or 12 bits of each pixel, not only the high 8; ported to 0.8's new shader |

The patches, in the order `series` lists them:

    gst-disconnect-request-completed.patch
    fajita-0001-libipa-camera_sensor_helper-Add-Sony-IMX371-helper.patch
    fajita-0002-ipa-libipa-Add-Sony-IMX376-helper.patch
    fajita-0003-ipa-libipa-Add-Sony-IMX519-helper.patch
    fajita-0004-libcamera-sensor-Add-IMX371-and-IMX376-properties.patch
    fajita-0006-libcamera-software_isp-Align-EGL-statistics-with-output-crop.patch
    fajita-0007-ipa-simple-Make-image-adjustment-defaults-tunable.patch
    fajita-0010-libcamera-software_isp-Apply-contrast-after-gamma.patch
    fajita-0017-libcamera-software_isp-Correct-static-phase-detectio.patch
    fajita-0020-ipa-simple-Add-tuning-files-for-the-OnePlus-6T-s-sen.patch
    fajita-0021-libcamera-shaders-Read-the-low-bits-of-packed-raw-pi.patch

They go after Debian's own `debian/patches/series`. The numbers are the ones the 0.7.2 series used, so the two folders
can be read side by side; the numbers that are missing are the patches that were dropped.

The GStreamer patch keeps a camera manager that outlives the session from delivering every request once per earlier
session.

## What was dropped and why

### VibeOS's soft ISP patches

All thirteen patches of the [+surya20](../0.7.2-1+surya20/) series and `s10e-exynos9820.patch` are gone. They are not
ported, because 0.8 does the same work differently and the 6T needs none of it:

- `surya-sensor-helpers.patch`, `s10e-exynos9820.patch`: sensor helpers for Galaxy devices (the Exynos 9820 and its
  cameras). The 6T's own helpers come from the `fajita-0001` to `fajita-0003` patches, which are libcamera's own
  helpers and survive the move to 0.8 unchanged.
- `surya-softisp-agc-awb.patch`, `surya-softisp-agc-fast.patch`, `surya-softisp-agc-ratio.patch`,
  `surya-softisp-awb-neutral.patch`: these tuned the grey-world white balance and the five-bin mean sample value
  auto exposure of the simple IPA. In 0.8 that code is libipa's `Awb` and `AgcMeanLuminance`, which are not the same
  algorithms: the AGC steers the mean relative luminance above black to a target from the tuning file, and the AWB
  offers the grey world and a Bayes model. The tuning files of the 0020 patch carry the target, so the 6T's exposure
  is set there.
- `surya-softisp-af.patch`, `surya-softisp-af-perf.patch`, `surya-softisp-af-timing.patch`: the autofocus of the soft
  ISP. 0.8's soft ISP has no autofocus algorithm at all (its six algorithms are BlackLevel, Awb, Agc, Adjust, Ccm and
  Lsc), so there is nothing to port the patches onto. The 6T's front camera is fixed focus and its rear cameras
  autofocus in the kernel, so the 6T does not lose a function. The `Af` section the old tuning files carried is gone
  with them.
- `surya-simple-frame-duration.patch`: the simple IPA's frame duration. 0.8's soft ISP derives the frame duration from
  the sensor's own limits.
- `surya-softisp-bin-denoise.patch`, `surya-softisp-bin-texel-centre.patch`, `surya-softisp-egl-release.patch`: the
  binning denoise and the texel centre sampling of the old packed raw shader, and the EGL context release. 0.8 rewrote
  `bayer_1x_packed.frag` completely; the shader of the 0021 port already samples at the centre of the byte's texel, and
  the other two have no counterpart in the new shader.

### OnePlus 6T patches

Twelve of the 0.7.2 series' twenty-two patches are gone, six of them because 0.8 upstream already has them:

- `fajita-0011` to `fajita-0016` (the LSC support of the GPU debayer and the grid-only `Lsc` algorithm): upstream. 0.8's
  soft ISP has an `Lsc` algorithm that reads the shading tables from the tuning file and hands them to the debayer.
- `fajita-0005` (keep the white balance's gains in a dark frame, clamp both gains to 1/4 .. 4): 0.8's libipa clamps the
  gains to the range the platform reports (`gainMin_` .. `gainMax_`), and its AGC drives the frame out of the black
  level, so there is no frame a level above black to hold the gains in.
- `fajita-0008` (the exposure target from the tuning file): 0.8's libipa AGC reads `relativeLuminanceTarget` from the
  tuning file. The 0020 patch sets it.
- `fajita-0009` and `fajita-0018` (settle the white balance on a well exposed frame, show the frames too dark to settle
  on with their own estimate): 0.8's libipa AWB has no settling state machine; it applies every estimate it computes.
  The tuning files' `colourGains` curve is where the 6T's white balance is meant to be described.
- `fajita-0019` (jump towards the target when the frame is far darker than it): 0.8's libipa AGC compares the frame's
  mean relative luminance with the target and moves the exposure accordingly; the five-bin mean sample value's floor of
  1.0, which the old patch worked around, does not exist in it.
- `fajita-0022` (the maximum digital gain from the tuning file): 0.8's libipa AGC splits the exposure value into
  exposure time, analogue gain, quantization gain and digital gain, and the quantization gain is what a sensor with a
  fixed-point digital gain register needs. The 6T's IMX371 and IMX376 digital gain register is 8.8 fixed point, which
  the sensor helper of the 0001 and 0002 patches already describes.

Not ported yet, because a faithful port needs a decision that only the phone can settle:

- none. Every patch of the 0.7.2 series that the 6T still needs has a port in this series, and every one of them is
  either unchanged or ported to 0.8's own structure.

## What changes for other cameras

The soft ISP code is shared by every device that uses it, and these patches were only measured on the OnePlus 6T.
Three of them change its behaviour for every camera, with or without a tuning file:

- 0006: the GPU debayer's statistics window;
- 0010: the order of gamma and contrast;
- 0021: the GPU debayer of 10- and 12-bit packed raw formats reads each pixel's low bits.

Two patches change behaviour only where a tuning file or a sensor asks for it. 0007 reads `gamma`, `contrast` and
`saturation` from the tuning file and keeps the old values (gamma 2.2, contrast 1.0, saturation unchanged) when a key is
missing. 0017 only for sensors whose properties list phase-detection pixels (the IMX376). The sensor helpers of 0001 to
0003 and the properties of 0004 only for the sensors they name.

## Sensors (0001-0004)

Without a helper the soft ISP takes the sensors' gain register codes for linear gains, and the auto exposure computes no
usable gain: the picture stays black or swings. The gain model is the one OnePlus's IMX376 sensor library and Raspberry
Pi's IMX519 helper use; with it the auto exposure reaches the sensors' full range (16x at code 960) in the dark.

## Statistics window (0006)

The GPU debayer scales the whole frame down, keeping its aspect ratio, and clips what does not fit the output. The
statistics that auto exposure and white balance run on were still taken from a block of the output's size in the frame's
top left corner: for the OnePlus 6T's second rear camera at 720p, 1280x720 of a 2592x1940 frame, a fifth of it. The
exposure followed whatever was in that corner. With the patch the window is what the picture takes from the frame
(2588x1455 there).

## Adjust defaults (0007)

The soft ISP's `Adjust` algorithm started every stream with gamma 2.2, contrast 1.0 and no saturation change, fixed in
the code. With 0007 it reads `gamma`, `contrast` and `saturation` from its section of the tuning file, falls back to
the old values when they are missing, and refuses to start when one lies outside the range its control accepts
(gamma 0.1 .. 10, contrast and saturation 0 .. 2). The tuned values are also the defaults the controls report and what
the stream starts with.

In 0.8 the algorithm lives in `src/ipa/softisp/algorithms/adjust.cpp` instead of `src/ipa/simple/algorithms/adjust.cpp`;
the keys and the behaviour are the same.

## Contrast (0010)

The contrast S-curve pivots at 0.5. Applied in linear light, before the gamma, 0.5 is a highlight: everything below it,
most of a picture, got darker and flatter instead of gaining contrast. On the OnePlus 6T a contrast of 1.25 darkened
rooms without making them look less washed out. With the patch the curve runs on the gamma-encoded value, where 0.5 is
a mid tone.

## Phase-detection pixels (0017)

The IMX376 delivers its phase-detection pixels uncorrected: eight sites in every 16x16 tile, all on blue sites, which
the sensor cannot be told to correct. On the OnePlus 6T they read 3.4x their neighbours. The statistics sample the
frame sparsely, so these pixels weigh heavily in the blue average: grey world measured a blue gain of 2.83 with them
against 3.68 without, which is the yellow-green cast; the debayered picture also shows a faint grid of dots. The patch
adds `PhaseDetectionPixels` to `CameraSensorProperties` (valid only for the output size they were measured on) and a
`PdafPixelCorrector` that replaces each site, in place, by the rounded mean of its in-frame same-colour neighbours two
pixels away. It handles 10-bit CSI-2 packed, 8-bit and 16-bit container raw, is precomputed at configure time and
runs in `Debayer::process()` for both the CPU and the GPU debayer. The patch carries a libcamera test,
`test/pdaf-pixels.cpp`.

In 0.8 the corrector reads its input through `std::span` instead of the deprecated `libcamera::Span`.

## Tuning files (0020)

The soft ISP loads `<sensor>.yaml` and falls back to `uncalibrated.yaml`. Until now the 6T's files came separately
with the [kernel release](https://github.com/JumpLink/linux-fajita/releases/tag/fajita-7.4.0-rc2-2); with this patch
the package installs them from `src/ipa/softisp/data/`, where 0.8 looks for them. Each file holds:

- the black level from Lolren's [oneplus6t-pmos-fixes](https://github.com/lolren/oneplus6t-pmos-fixes);
- lens shading tables from our own flat-field captures (17x17, the two rotations of the phone averaged), applied at
  80%;
- an identity colour matrix, a placeholder until a ColorChecker is measured, with saturation 1.4 and contrast 1.1;
- an exposure target: 0.12 for the IMX519, measured indoors under lamp light; 0.16 for the IMX376 and 0.12 for the
  IMX371, both provisional and not checked in daylight;
- a white balance gains curve and colour matrix offsets that are placeholders, like the identity colour matrix: the
  white balance and the colour correction are not measured yet.

The target moved with 0.8's algorithms: the 0.7.2 files held a `target` of 1.1 (IMX519), 1.3 (IMX376) and 1.1 (IMX371)
for the simple IPA's mean sample value, which is roughly 5 * mean + 0.5. 0.8's libipa AGC steers the mean relative
luminance above black to a `relativeLuminanceTarget`, so the same targets are 0.12, 0.16 and 0.12. The lens shading
tables keep their format: 0.8 reads them in the same register scale, and its `Lsc` algorithm expects 17x17 values per
channel, which is what the tables have.

The `Af` section the 0.7.2 files carried for the two rear cameras is gone: 0.8's soft ISP has no autofocus algorithm.

The patch carries a libcamera test, `test/ipa/softisp_tuning.cpp`, which loads each file through the soft ISP's
algorithms as the IPA's `init()` does.

## Low bits of packed raw pixels (0021)

The GPU debayer's shader for packed raw formats (`bayer_1x_packed.frag`) read only the byte with each pixel's 8 high
bits and skipped the byte that holds the low bits of the group (4 pixels in RAW10, 2 in RAW12). Every pixel was
floored to 8 bits before the black level, the lens shading and the gains were applied, so a dark scene within a few
10-bit levels of the black level came out black, however much gain followed.

0.8 rewrote the shader, so the port reads the low bits in the new `rawpx()` instead of the old one. Measured on the
OnePlus 6T in a dark room at the longest exposure, 16x analogue gain and the soft ISP's 4x digital gain, RGB mean of
the 1280x960 output on the 0-255 scale, two runs each; "before" is the libcamera installed on the phone, the
`+fajita12` series with an exposure band patch not in this folder, which changes nothing at the longest exposure
and highest gain:

| Camera | before | with 0021 |
| --- | --- | --- |
| IMX519 (rear, main) | 0.0, 0.0 | 11.4, 12.0 |
| IMX376 (rear, second; kernel with the sensor's digital gain at 1x) | 1.5, 1.6 | 8.8, 9.0 |

The frame rate stayed the same on all three cameras at 1280x960 and 1920x1080 (30, 25 and 18 fps). At 2304x1728,
which the front camera (IMX371) bins from its 4656x3456 mode, it gave 23.9 to 27.1 fps against 28.1 to 30.1 before
(three runs each); the two rear cameras kept 30 and 18 fps there.

## Base

Debian source package `libcamera` 0.8.0-4 (`libcamera_0.8.0-4.dsc`, sha256
`76015866440275837aeaba4a08b94292b6578053fae3659afb04e607c269e12f`).

## Rebuild

    apt-get source libcamera=0.8.0-4        # or dget the .dsc from snapshot.debian.org
    cd libcamera-0.8.0
    cp patches/libcamera/0.8.0-4+atoll1/*.patch debian/patches/
    cat patches/libcamera/0.8.0-4+atoll1/series >> debian/patches/series
    dch -v 0.8.0-4+atoll1 -D unstable "Atoll: OnePlus 6T cameras"
    dpkg-buildpackage -b -uc -us            # on arm64

## Shipped in

Not in an Atoll image yet. Built this way, it runs on the OnePlus 6T with the kernel release
[fajita-7.4.0-rc2-2](https://github.com/JumpLink/linux-fajita/releases/tag/fajita-7.4.0-rc2-2).

## Licence

LGPL-2.1-or-later, as the files they change, except the changes to the BSD-2-Clause shader
`src/libcamera/shaders/bayer_1x_packed.frag`; see Debian's `debian/copyright`. The three tuning files are
CC0-1.0, as `uncalibrated.yaml`.

## How this set was checked

The package was built from Debian's 0.8.0-4 source with this series in a Debian sid container
(`dpkg-buildpackage -b`), and libcamera's own test suite was run in the same container: 43 of the 75 tests pass, none
fails, and the rest is skipped (no camera, no hardware) or expected to fail. The eight tests of the `ipa` suite pass,
among them the `softisp_tuning` test of the 0020 patch, which reads the three tuning files through 0.8's soft ISP
algorithms and fails for a key an algorithm does not read.
[`image/test/libcamera-fajita-08-test.sh`](../../../image/test/libcamera-fajita-08-test.sh) checks the series with one
source tree: it applies the patches one at a time and runs each step's check before and after the patch that changes
it, so the check sees the gap the patch closes. The 0.7.2 series keeps its own script,
[`image/test/libcamera-fajita-test.sh`](../../../image/test/libcamera-fajita-test.sh).
