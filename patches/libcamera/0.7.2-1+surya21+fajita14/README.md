# libcamera 0.7.2-1+surya21+fajita14

VibeOS's [+surya20](../0.7.2-1+surya20/) series and [+surya21](../0.7.2-1+surya21/)'s GStreamer patch, unchanged, and
22 patches that make the OnePlus 6T's three Sony sensors (IMX371 front, IMX376 and IMX519 rear) work with the soft ISP.
Most are by Pascal Garber and Loren Bufanu (Lolren, from
[lolren/oneplus6t-pmos-fixes](https://github.com/lolren/oneplus6t-pmos-fixes)); five are libcamera's own commits,
cherry-picked with `-x`.

| Patch | Author | What it does |
| --- | --- | --- |
| the 13 in [+surya20](../0.7.2-1+surya20/)'s series | VibeOS | the image's soft ISP, unchanged; see there |
| `gst-disconnect-request-completed.patch` ([+surya21](../0.7.2-1+surya21/)) | VibeOS | the GStreamer patch, unchanged; see there |
| `fajita-0001-libipa-camera_sensor_helper-Add-Sony-IMX371-helper.patch` | Lolren | sensor helper for the IMX371 (front): gain 1024 / (1024 - code), 10-bit black level 64 |
| `fajita-0002-ipa-libipa-Add-Sony-IMX376-helper.patch` | Lolren | the same helper for the IMX376 (rear, second camera) |
| `fajita-0003-ipa-libipa-Add-Sony-IMX519-helper.patch` | Lolren | the same helper for the IMX519 (rear, main camera) |
| `fajita-0004-libcamera-sensor-Add-IMX371-and-IMX376-properties.patch` | Lolren | sensor properties: unit cell size and test-pattern modes of the IMX371 and IMX376 |
| `fajita-0005-ipa-simple-awb-Keep-the-gains-in-a-dark-frame.patch` | Pascal Garber | white balance: no new gains from a frame whose green averages under one level above black; red and blue gains clamped to 1/4 .. 4 |
| `fajita-0006-libcamera-software_isp-Align-EGL-statistics-with-output-crop.patch` | Lolren | GPU debayer: the statistics cover the part of the sensor frame the picture shows |
| `fajita-0007-ipa-simple-Make-image-adjustment-defaults-tunable.patch` | Lolren | Adjust: gamma, contrast and saturation defaults come from the tuning file |
| `fajita-0008-ipa-simple-Make-the-AGC-exposure-target-configurable.patch` | Lolren | Agc: the exposure target comes from the `target` value of the tuning file's Agc section |
| `fajita-0009-ipa-simple-awb-Settle-on-a-well-exposed-frame.patch` | Pascal Garber | white balance: the first estimate settles on a frame whose green averages at least 24 levels above black |
| `fajita-0010-libcamera-software_isp-Apply-contrast-after-gamma.patch` | Pascal Garber | contrast: the S-curve runs on the gamma-encoded value, in both GPU shaders and the CPU lookup table |
| `fajita-0011-libcamera-software_isp-Add-LSC-data-to-DebayerParams.patch` | Xander Pronk | libcamera commit: `DebayerParams` carries a shading table and its version |
| `fajita-0012-libcamera-shaders-Add-LSC-support.patch` | Xander Pronk | libcamera commit: the shaders multiply by a shading texture |
| `fajita-0013-libcamera-software_isp-Pass-LSC-availability-to-deba.patch` | Milan Zamazal | libcamera commit: the debayer is told whether shading is available |
| `fajita-0014-libcamera-software_isp-egl-Add-filter-parameter-to-c.patch` | Xander Pronk | libcamera commit: texture creation takes a filter parameter |
| `fajita-0015-libcamera-software_isp-debayer_egl-Add-LSC-support.patch` | Xander Pronk | libcamera commit: the GPU debayer uploads the table and applies it |
| `fajita-0016-ipa-simple-Add-a-grid-only-LSC-algorithm.patch` | Pascal Garber | soft ISP: an `Lsc` algorithm that reads gain grids from the tuning file and interpolates them by colour temperature |
| `fajita-0017-libcamera-software_isp-Correct-static-phase-detectio.patch` | Pascal Garber | soft ISP: phase-detection pixels described per sensor are replaced by the mean of their same-colour neighbours |
| `fajita-0018-ipa-simple-awb-Balance-the-frames-too-dark-to-settle.patch` | Pascal Garber | white balance: a frame too dark to settle on is shown with its own grey world estimate once green averages 2 levels above black |
| `fajita-0019-ipa-simple-agc-Jump-when-the-frame-is-far-darker-tha.patch` | Pascal Garber | exposure: a frame at the mean sample value's floor whose mean is below 80% of the target's jumps towards it |
| `fajita-0020-ipa-simple-Add-tuning-files-for-the-OnePlus-6T-s-sen.patch` | Pascal Garber | soft ISP: `imx519.yaml`, `imx376.yaml` and `imx371.yaml`, installed next to `uncalibrated.yaml` |
| `fajita-0021-libcamera-shaders-Read-the-low-bits-of-packed-raw-pi.patch` | Pascal Garber | GPU debayer: the packed raw shader reads all 10 or 12 bits of each pixel, not only the high 8 |
| `fajita-0022-ipa-simple-agc-Take-the-maximum-digital-gain-from-th.patch` | Pascal Garber | exposure: the most digital gain the soft ISP adds comes from the tuning file's `maxDigitalGain`, 4 without it; 16 for the IMX371 and IMX376 |

`series` lists all 36 in the order they were applied. They go after Debian's own `debian/patches/series`.
Patch 0003 did not apply as published, because +surya20's `surya-sensor-helpers.patch` adds helpers right after it;
here its context is refreshed, and the change is the same.

## What changes for other cameras

The soft ISP code is shared by every device that uses it, and these patches were only measured on the OnePlus 6T.
Six of them change its behaviour for every camera, with or without a tuning file:

- 0005: the white balance keeps its gains in a frame within a level of black and clamps both gains to 1/4 .. 4;
- 0006: the GPU debayer's statistics window;
- 0009: when the white balance settles, and the re-settling from grey world;
- 0010: the order of gamma and contrast;
- 0018: the provisional estimate for frames too dark to settle on;
- 0021: the GPU debayer of 10- and 12-bit packed raw formats reads each pixel's low bits.

Other patches change behaviour only where a tuning file or a sensor asks for it. 0007 and 0008 read new keys from the
tuning file (`gamma`, `contrast` and `saturation`; `target`) and keep the old values (gamma 2.2, contrast 1.0,
saturation unchanged, target 2.0) when a key is missing. 0008 also makes the jumps of the +surya20 auto exposure aim at
the mean that belongs to the target instead of a fixed 0.3, which is the same mean for the default target of 2.0.
0022 reads `maxDigitalGain` and keeps the
old limit of 4 without it. 0016 changes nothing without an `Lsc` section in the tuning file, 0019 only for targets close to the mean sample
value's floor of 1.0 and 0017 only for sensors whose properties list phase-detection pixels (the IMX376).

## Sensors (0001-0004)

Without a helper the soft ISP takes the sensors' gain register codes for linear gains, and the +surya20 auto exposure
computes no usable gain: the picture stays black or swings. The gain model is the one OnePlus's IMX376 sensor library
and Raspberry Pi's IMX519 helper use; with it the auto exposure reaches the sensors' full range (16x at code 960) in
the dark.

## White balance (0005, 0009, 0018)

In a dim room the first frames of a stream, and a dark scene at the longest exposure, lie within a level of the black
level. Green above black then rounds down to the floor of 1 the code keeps against a division by zero, while red or
blue keep a few levels of noise, and the grey-world ratio came out as a blue gain of 0.0001 and a colour temperature
of 1700 K. The +surya20 white balance moves only 30 % a frame towards its estimate, so the wrong colours lasted
seconds after the exposure had come up. Only the upper end of the gains was clamped (4); the lower one now is too
(0005).

The near-neutral refinement only counts pixels that look grey under the gains in use, so with the gains more than 25 %
off the true greys drop out and the remaining pixels confirm the wrong gains. The auto exposure starts from its
shortest exposure, and the first estimates were taken from frames a few levels above black, where a black level off by
one level moves the ratios by a third. On the OnePlus 6T's second rear camera that settled at a blue gain of 1.27
where a well exposed frame gives 1.75, and the camera stayed yellow-green. With 0009 settling waits for a frame whose
green averages at least 24 levels above black, or for 30 frames of a scene that stays dark; only estimates that were
applied count towards settling. When few pixels are neutral and grey world disagrees by more than the near-neutral
window for 30 frames, it settles anew from grey world. The debug log now shows the level and the share of neutral
pixels with the gains.

Settling waits up to 30 frames for a well exposed frame. Switching to the front camera of a OnePlus 6T in a lamp-lit
room waited all 30 at the longest exposure, about 4.6 s, at gains (1, 1), and the room looked yellow-green meanwhile.
With 0018 those frames are shown with their own grey world estimate, without counting towards settling, once green
averages 2 levels above black; the first well exposed frame replaces the estimate in full. The dark estimate may be a
third off, which is still far closer than no correction. 0018 carries a libcamera test,
`test/ipa/soft_simple_awb.cpp`.

## Statistics window (0006)

The GPU debayer scales the whole frame down, keeping its aspect ratio, and clips what does not fit the output. The
statistics that auto exposure, white balance and autofocus run on were still taken from a block of the output's size
in the frame's top left corner: for the OnePlus 6T's second rear camera at 720p, 1280x720 of a 2592x1940 frame, a
fifth of it. The exposure followed whatever was in that corner, and the autofocus, which measures the middle third of
the statistics window, focused on a point left of and above the middle of the picture. With the patch the window is
what the picture takes from the frame (2588x1455 there).

## Adjust defaults and exposure target (0007, 0008)

The soft ISP's `Adjust` algorithm started every stream with gamma 2.2, contrast 1.0 and no saturation change, fixed in
the code. With 0007 it reads `gamma`, `contrast` and `saturation` from its section of the tuning file, falls back to
the old values when they are missing, and refuses to start when one lies outside the range its control accepts
(gamma 0.1 .. 10, contrast and saturation 0 .. 2). The tuned values are also the defaults the controls report and what
the stream starts with.

The auto exposure steers the mean sample value of its five-bin histogram to a target fixed in the code, 2.0. With 0008
it reads `target` from the tuning file, keeps 2.0 when there is none, and refuses to start when the target lies outside
1 .. 5, the range of the histogram. The jumps of the +surya20 auto exposure aim at the mean that belongs to the target
(MSV ~ 5 * mean + 0.5) instead of a fixed 0.3. 0008 is ported by Pascal Garber onto the +surya20 auto exposure. On the
OnePlus 6T, with a target of 1.7 the main camera (IMX519) matched the stock Android photo of the same scene (mean luma
151 against 154).

## Contrast (0010)

The contrast S-curve pivots at 0.5. Applied in linear light, before the gamma, 0.5 is a highlight: everything below it,
most of a picture, got darker and flatter instead of gaining contrast. On the OnePlus 6T a contrast of 1.25 darkened
rooms without making them look less washed out. With the patch the curve runs on the gamma-encoded value, where 0.5 is
a mid tone.

## Lens shading (0011-0016)

0011 to 0015 give the soft ISP's GPU debayer lens shading correction. The `Lsc` algorithm of 0016 reads tabular grids
(17 x 17 per colour channel, for one or more colour temperatures) from its section of the tuning file, picks or
interpolates the table for the white balance's colour temperature, and hands it to the debayer; it does not use
libipa's `LscAlgorithm`. Without an `Lsc` section in the tuning file nothing changes.

On the OnePlus 6T at strength 0.8 the main camera's corners went from 0.71 to 0.95 of the centre brightness. The GPU
shader applied the tables (updated about 25 times per capture, no errors).

## Phase-detection pixels (0017)

The IMX376 delivers its phase-detection pixels uncorrected: eight sites in every 16x16 tile, all on blue sites, which
the sensor cannot be told to correct. On the OnePlus 6T they read 3.4x their neighbours. The statistics sample the
frame sparsely, so these pixels weigh heavily in the blue average: grey world measured a blue gain of 2.83 with them
against 3.68 without, which is the yellow-green cast; the debayered picture also shows a faint grid of dots. The patch
adds `PhaseDetectionPixels` to `CameraSensorProperties` (valid only for the output size they were measured on) and a
`PdafPixelCorrector` that replaces each site, in place, by the rounded mean of its in-frame same-colour neighbours two
pixels away. It handles 10-bit CSI-2 packed, 8-bit and 16-bit container raw, is precomputed at configure time and
runs in `Debayer::process()` for both the CPU and the GPU debayer. The patch carries a libcamera test,
`test/pdaf-pixels.cpp`; its `test/meson.build` hunk is adjusted to apply to Debian's source, which comments out the
shared-fd test. After the fix the cast is gone.

## Exposure from a dark frame (0019)

The mean sample value (MSV) over five histogram bins cannot go below 1.0: with almost every pixel in the lowest bin it
no longer tells how dark the picture is. The OnePlus 6T's tuning files set exposure targets close to that floor, 1.1
for the IMX519 and 1.3 for the IMX376, and there an all-dark frame was not far from the target: at 1.1 the error of 0.1
was within the hysteresis and the exposure never moved; at 1.3 it rose by 1% a frame. With the patch, a frame with an
MSV below 1.05 and a mean below 80% of the target's mean jumps towards the target's mean, as a large MSV error already
did. Above the floor, and for targets of 2 and more, nothing changes. The patch carries a libcamera test,
`test/ipa/soft_simple_agc.cpp`.

## Tuning files (0020)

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

## Low bits of packed raw pixels (0021)

The GPU debayer's shader for packed raw formats (`bayer_1x_packed.frag`) read only the byte with each pixel's 8 high
bits and skipped the byte that holds the low bits of the group (4 pixels in RAW10, 2 in RAW12). Every pixel was
floored to 8 bits before the black level, the lens shading and the gains were applied, so a dark scene within a few
10-bit levels of the black level came out black, however much gain followed. With the patch both paths of the shader
read the low bits too: the full resolution path fetches its nine pixels through `rawpx()`, and the 2x2 binning path
reads each quad row through `rawpair()`, which shares the low-bits byte between the row's two pixels (six fetches a
quad instead of four).

Measured on the OnePlus 6T in a dark room at the longest exposure, 16x analogue gain and the soft ISP's 4x digital
gain, RGB mean of the 1280x960 output on the 0-255 scale, two runs each; "before" is the libcamera installed on the
phone, the `+fajita12` series with an exposure band patch not in this folder, which changes nothing at the longest exposure
and highest gain:

| Camera | before | with 0021 |
| --- | --- | --- |
| IMX519 (rear, main) | 0.0, 0.0 | 11.4, 12.0 |
| IMX376 (rear, second; kernel with the sensor's digital gain at 1x) | 1.5, 1.6 | 8.8, 9.0 |

The frame rate stayed the same on all three cameras at 1280x960 and 1920x1080 (30, 25 and 18 fps). At 2304x1728,
which the front camera (IMX371) bins from its 4656x3456 mode, it gave 23.9 to 27.1 fps against 28.1 to 30.1 before
(three runs each); the two rear cameras kept 30 and 18 fps there.

## Maximum digital gain from the tuning (0022)

Once the sensor is at its longest exposure and highest analogue gain and the picture is still dark, the soft ISP's
auto exposure goes on in its own digital gain, up to 4x. 0022 takes that limit from the Agc section's
`maxDigitalGain` (4 without it, values under 1 rejected) and sets 16 in `imx371.yaml` and `imx376.yaml`. Their digital
gain register is 8.8 fixed point and their kernel drivers defaulted it to 1024, a 4x gain on every frame; with the
driver fix that writes 0x0100 ([JumpLink/linux-fajita#17](https://github.com/JumpLink/linux-fajita/issues/17)) the
sensors give 1x, and the ISP has that 4x to make up. Without the driver fix the two sensors still give 4x and dark
scenes get up to 16x more on top; ship 0022 with the driver fix.
The patch extends libcamera's test `test/ipa/soft_simple_agc.cpp`: in a dark room at the longest exposure and highest
gain the digital gain stops at 4 without the key and at 8 with `maxDigitalGain: 8`, and 0.5 is rejected.

Measured on the OnePlus 6T with the driver fix, in a dark room, RGB mean of the 1280x960 output on the 0-255 scale,
three runs each, `+fajita13` against this folder:

| Camera | `+fajita13` | with 0022 |
| --- | --- | --- |
| IMX376 (rear, second) | 9.0, 8.9, 9.3 (digital 4) | 19.2, 18.4, 18.3 (digital 16) |
| IMX519 (rear, main; no `maxDigitalGain`) | 11.0, 11.1, 11.4 (digital 4) | 11.6, 11.8, 11.4 (digital 4) |

The front camera (IMX371) saw enough light in that room to stay at 1x digital gain and gave the same picture with
both.

## Base

Debian source package `libcamera` 0.7.2-1 (`libcamera_0.7.2-1.dsc`, sha256
`b162125bb8d26641b3b71ed32d344a06ae7fb4e732043db7a081615ffd039983`).

## Rebuild

    apt-get source libcamera=0.7.2-1        # or dget the .dsc from snapshot.debian.org
    cd libcamera-0.7.2
    cp PATCHES/libcamera/0.7.2-1+surya21+fajita14/*.patch debian/patches/
    cat PATCHES/libcamera/0.7.2-1+surya21+fajita14/series >> debian/patches/series
    dch -v 0.7.2-1+surya21+fajita14 -D unstable "VibeOS: OnePlus 6T cameras"
    dpkg-buildpackage -b -uc -us            # on arm64

## Shipped in

Not in a VibeOS image yet. Built this way, it runs on the OnePlus 6T with the kernel release
[fajita-7.4.0-rc2-2](https://github.com/JumpLink/linux-fajita/releases/tag/fajita-7.4.0-rc2-2).

## Licence

LGPL-2.1-or-later, as the files they change, except the +surya20 changes to the BSD-2-Clause shader
`src/libcamera/shaders/bayer_1x_packed.frag`; see Debian's `debian/copyright`. The three tuning files are
CC0-1.0, as `uncalibrated.yaml`.

## How this set was checked

The packages were built from Debian's 0.7.2-1 source with this series in an arm64 Debian sid container
(`dpkg-buildpackage -b`). [`image/test/libcamera-fajita-test.sh`](../../../image/test/libcamera-fajita-test.sh) checks
the whole series with one source tree. It first checks that `series` starts with +surya20's and then +surya21's, that
every one of those files is byte for byte the image's, that the rest is `fajita-0001` to `fajita-0022`, and that
`series` and the patch files match. It then unpacks Debian's 0.7.2-1 from snapshot.debian.org, applies Debian's own
series, and applies this series one patch at a time. Just before the first patch of each of fourteen steps (0001,
0005, 0006, 0007, 0008, 0009, 0010, 0011, 0017, 0018, 0019, 0020, 0021, 0022) it runs that step's check and requires it to
fail, so the check sees the gap; after the last patch it runs all fourteen and requires them to pass. The checks compile the patched
code into small harnesses with `c++` and feed them cases (the sensor helpers and properties, the white balance's
gains, the statistics window, the Adjust and Agc tunings, the settling runs, the contrast table, the lens shading
interpolation, the phase-detection correction, the exposure jumps, the maximum digital gain from the tuning, the packed raw shader's pixel reads for RAW10 and
RAW12 over every combination of low bits), check the shaders for the contrast order and the
shading code, and check that the three tuning files are installed, that the soft ISP registers every algorithm they
name and reads every key they set, that the grids are 17x17 per channel and that the exposure targets lie in [1, 5].
Last, it copies the three tuning files into the tree from before 0001 (the image's libcamera) and requires that the
files still fail there, for what only the 6T patches add.

On the phone, with the display off, twelve captures of 30 frames switching between the three cameras all delivered
frames, and captures of 180 frames reached the full exposure and gain in a dark room on all three. The front camera
delivers 4640x3448 from its full 4656x3456 mode.
