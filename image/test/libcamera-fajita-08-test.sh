#!/bin/sh
# libcamera-fajita-08-test.sh: patches/libcamera/0.8.0-4+atoll1 applies to Debian's libcamera 0.8.0-4 and its eleven
# patches do what the README says. One tree is built: Debian's own series, then the folder's series one patch at a
# time. Just before the first patch of each of seven steps the step's check runs and must FAIL (the tree is then what
# the series was without that step); after the whole series is applied all seven checks run and must PASS. The seven
# checks, in series order:
#   sensors          0001-0004  imx371, imx376, imx519 get a camera sensor helper (Sony gain model 1024 / (1024 - code),
#                               10-bit black level 64); imx371 and imx376 get sensor properties
#   stats window     0006       the GPU debayer gives the statistics the part of the sensor frame the picture shows
#   adjust defaults  0007       gamma, contrast, saturation defaults come from the tuning file, bad values are rejected
#   contrast order   0010       the contrast S-curve is applied after gamma, in the CPU table and both shaders
#   pdaf pixels      0017       the IMX376's phase-detection pixels are replaced by their neighbours' mean
#   tuning files     0020       imx371/imx376/imx519.yaml are installed and the soft ISP reads every key they hold
#   low bits         0021       the packed raw shader reads all 10 or 12 bits of each pixel
#
# The checks of the 0.7.2 series that are gone, and why:
#   awb dark (0005)      0.8's libipa clamps the white balance's gains to the range the platform reports; the code it
#                        patched, the simple IPA's grey world, does not exist any more.
#   agc target (0008)    0.8's libipa AGC reads relativeLuminanceTarget from the tuning file, and the tuning files of
#                        the 0020 patch set it. There is no simple IPA's Agc::updateExposure() to drive.
#   awb settle (0009)    0.8's libipa AWB has no settling state machine; there is no Awb::process() to settle in.
#   lsc (0011-0016)      upstream 0.8 already has the lens shading correction of the GPU debayer and an Lsc algorithm
#                        that reads the shading tables; the grid-only Lsc of the simple IPA is gone.
#   awb provisional (0018) 0.8's libipa AWB applies every estimate it computes; there is no provisional estimate.
#   agc dark (0019)      0.8's libipa AGC compares the frame's mean relative luminance with the target; the five-bin
#                        mean sample value's floor of 1.0 the patch worked around does not exist in it.
#   digital gain (0022)  0.8's libipa AGC splits the exposure value into exposure time, analogue gain, quantization
#                        gain and digital gain; the simple IPA's maxDigitalGain key does not exist any more.
#
# Most checks compile a small harness around the patched file's own lines with $CXX and feed it cases; the checks that
# run later in the series than their patch must still hold on the finished tree, where the harnesses read the lines as
# the later patches left them.
# The source comes from snapshot.debian.org, checked against the .dsc's sha256, into $LC_SRC_CACHE (default
# ~/.cache/atoll-test/libcamera-0.8.0-4).
# Needs sh, curl, tar (gz, xz), patch, awk, grep, sed, paste, cmp, sha256sum and a C++20 compiler (c++, or $CXX); writes
# only the cache and a temporary directory.
set -u
T=$(cd "$(dirname "$0")/../.." && pwd)
P=$T/patches/libcamera/0.8.0-4+atoll1
C=${LC_SRC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/atoll-test/libcamera-0.8.0-4}
DSC=libcamera_0.8.0-4.dsc DSC_SHA256=76015866440275837aeaba4a08b94292b6578053fae3659afb04e607c269e12f
CXX=${CXX:-c++}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
FAILS=0
# the steps: FIRST-PATCH:CHECK:MINIMUM-MISSES (the misses the check must show on the tree before the step)
STEPS="0001:check_sensors:4 0006:check_stats_window:1 0007:check_adjust:1 0010:check_contrast:1
0017:check_pdaf:1 0020:check_tuning:1 0021:check_lowbits:1"
command -v "$CXX" >/dev/null || { echo "FAIL: no C++ compiler ($CXX)"; exit 1; }
mkdir -p "$C"
# get NAME SHA1: the file as snapshot.debian.org stores it, by its sha1
get() {
	[ -s "$C/$1" ] && return
	curl -fsSL -o "$C/$1.part" "https://snapshot.debian.org/file/$2" && mv "$C/$1.part" "$C/$1" ||
		{ echo "FAIL: cannot download $1"; exit 1; }
}
get $DSC 5a8c0ed3cf4662d3694723639e1bc1b3bc7baf32
get libcamera_0.8.0.orig.tar.gz 0c72b4e109e15e32b014eb5ebe2c657e0a7005ab
get libcamera_0.8.0-4.debian.tar.xz 1bee17c0f6728485ca5b891a7537ef72931fb262
echo "$DSC_SHA256  $C/$DSC" | sha256sum -c --quiet - || { echo "FAIL: $DSC is not the pinned one"; exit 1; }
awk '/^Checksums-Sha256:/ { s = 1; next } /^[^ ]/ { s = 0 } s { print $1 "  " C "/" $3 }' C="$C" "$C/$DSC" |
	sha256sum -c --quiet - || { echo "FAIL: the source tarballs do not match $DSC"; exit 1; }

# the series: the GStreamer patch, then the OnePlus 6T patches numbered 0001 to 0021
[ "$(sed -n '1p' "$P/series")" = "gst-disconnect-request-completed.patch" ] &&
	echo "  ok: series starts with the GStreamer patch" ||
	{ echo "  FAIL: series does not start with the GStreamer patch"; FAILS=$((FAILS + 1)); }
sed -n '2,$p' "$P/series" | awk '{ n = $0; sub(/^fajita-/, "", n); sub(/-.*/, "", n)
	if (length(n) != 4 || (prev != "" && n + 0 <= prev)) bad = 1; prev = n + 0 }
	END { exit bad || NR != 10 }' &&
	echo "  ok: then 10 patches, fajita-0001 to fajita-0021, in order" ||
	{ echo "  FAIL: the rest of the series is not fajita-0001 to fajita-0021"; FAILS=$((FAILS + 1)); }
[ "$(LC_ALL=C ls "$P" | grep '\.patch$' | sort)" = "$(sort "$P/series")" ] &&
	echo "  ok: series and the patch files match" ||
	{ echo "  FAIL: series and the patch files differ"; FAILS=$((FAILS + 1)); }
# the GStreamer patch is VibeOS's, unchanged
cmp -s "$P/gst-disconnect-request-completed.patch" \
	"$T/patches/libcamera/0.7.2-1+surya21+fajita14/gst-disconnect-request-completed.patch" &&
	echo "  ok: the GStreamer patch is unchanged" ||
	{ echo "  FAIL: the GStreamer patch is not the one of +surya21"; FAILS=$((FAILS + 1)); }

# the checks ------------------------------------------------------------------------------------------------------
# Each check_NAME works on the tree $S as it is, prints one "  ok:" or "  FAIL:" line per assertion and returns the
# number of misses.

# sensors: imx371, imx376 and imx519 have a camera sensor helper, imx371 and imx376 sensor properties
# helper NAME CLASS: NAME has a helper CLASS with the Sony gain model and a 10-bit black level of 64
helper() { grep -q "^REGISTER_CAMERA_SENSOR_HELPER(\"$1\", $2)\$" "$H" &&
	awk -v c="class $2 :" 'index($0, c) == 1 { s = 1 } s { print } s && /^};/ { exit }' "$H" > "$W/h" &&
	grep -q 'gain_ = AnalogueGainLinear{ 0, 1024, -1, 1024 };' "$W/h" && grep -q 'blackLevel_ = 4096;' "$W/h"; }
# props NAME: NAME has an entry in the sensor property table
props() { grep -q "^[[:space:]]*{ \"$1\", {\$" "$PR"; }
imx371() { helper imx371 CameraSensorHelperImx371; }
imx376() { helper imx376 CameraSensorHelperImx376; }
imx519() { helper imx519 CameraSensorHelperImx519; }
props_front() { props imx371 && props imx376; }
check_sensors() {
	H=$S/src/ipa/libipa/camera_sensor_helper.cpp PR=$S/src/libcamera/sensor/camera_sensor_properties.cpp
	for f in "$H" "$PR"; do [ -f "$f" ] || { echo "FAIL: no $f"; exit 1; }; done
	n=0
	while IFS='|' read -r c l; do
		if "$c"; then echo "  ok: $l"; else echo "  FAIL: $l"; n=$((n + 1)); fi
	done <<'EOF'
imx371|imx371 (front) has a helper: gain 1024 / (1024 - code), black level 64
imx376|imx376 (rear, second) has a helper: gain 1024 / (1024 - code), black level 64
imx519|imx519 (rear, main) has a helper: gain 1024 / (1024 - code), black level 64
props_front|imx371 and imx376 have sensor properties
EOF
	return $n
}

# stats window: the lines of DebayerEGL::configure() after the native output size is known, up to setWindow(), with
# just enough around them to compile; it prints the statistics window as "WIDTHxHEIGHT"
cat > "$W/stats_window.cpp" <<'EOF'
#include <algorithm>
#include <cstdio>
#include <cstdlib>
struct Size {
	unsigned int width = 0, height = 0;
	Size() = default;
	Size(unsigned int w, unsigned int h) : width(w), height(h) {}
};
struct Rectangle {
	int x = 0, y = 0; unsigned int width = 0, height = 0;
	Rectangle() = default;
	explicit Rectangle(const Size &s) : width(s.width), height(s.height) {}
	Size size() const { return { width, height }; }
};
struct Cfg { Size size; };
struct InCfg { Size patternSize; };
struct Stats { Rectangle w; void setWindow(const Rectangle &r) { w = r; } };
struct DebayerEGL {
	unsigned int width_, height_;
	Size outputSize_, nativeOutputSize_;
	Rectangle window_;
	InCfg inputConfig_{ { 2, 2 } };
	Stats s, *stats_ = &s;
	void configure(const Cfg &inputCfg, const Cfg &outputCfg)
	{
#include "snippet.inc"
	}
};
int main(int, char **argv)
{
	DebayerEGL d;
	Cfg in{ { (unsigned)std::atoi(argv[1]), (unsigned)std::atoi(argv[2]) } };
	Cfg out{ { (unsigned)std::atoi(argv[3]), (unsigned)std::atoi(argv[4]) } };
	d.width_ = in.size.width; d.height_ = in.size.height;
	d.outputSize_ = out.size;
	/* the debayer's largest output: the input less the 2 pixel border on each side */
	d.nativeOutputSize_ = { in.size.width - 4, in.size.height - 4 };
	d.configure(in, out);
	std::printf("%ux%u\n", d.s.w.width, d.s.w.height);
}
EOF
# the window must be the columns and lines the picture takes from the frame (output size / scale, the scale the larger
# of the two output to native ratios), within 2
check_stats_window() {
	e=$S/src/libcamera/software_isp/debayer_egl.cpp
	awk 'f { print } /nativeOutputSize_ = outSizeRange\.max;/ { f = 1 } f && /stats_->setWindow\(/ { exit }' "$e" \
		> "$W/snippet.inc"
	grep -q 'stats_->setWindow(' "$W/snippet.inc" || { echo "FAIL: no setWindow() found in $e"; exit 1; }
	"$CXX" -std=c++17 -w -I"$W" -o "$W/stats_window" "$W/stats_window.cpp" ||
		{ echo "FAIL: the harness does not compile from $e"; exit 1; }
	n=0
	while IFS='|' read -r l m; do
		got=$("$W/stats_window" $m)
		if echo "$m $got" | awk '{ split($5, g, "x"); s = $3 / ($1 - 4); if ($4 / ($2 - 4) > s) s = $4 / ($2 - 4)
			w = $3 / s; h = $4 / s; ok = g[1] >= w - 2 && g[1] <= w + 2 && g[2] >= h - 2 && g[2] <= h + 2
			exit !ok }'; then echo "  ok: $l: $got"
		else echo "  FAIL: $l: window $got"; n=$((n + 1)); fi
	done <<'EOF'
IMX376 full frame to 720p (4:3 to 16:9)|2592 1940 1280 720
IMX519 binned to 1080p (4:3 to 16:9)|2328 1748 1920 1080
IMX371 full frame to 640x480 (4:3 to 4:3)|4656 3456 640 480
IMX519 4K mode to 1080p (16:9 to 16:9)|3840 2160 1920 1080
EOF
	return $n
}

# adjust defaults: Adjust::init(), configure() (and the constructor, where there is one), with mocks for the tuning
# node, the control map and the context; it prints the status, the controls' defaults and the knobs the stream starts
# with, "-" for a control that is not registered
cat > "$W/adjust.cpp" <<'EOF'
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <optional>
#include <string>
struct Null { template<class T> Null &operator<<(const T &) { return *this; } };
#define LOG(category, level) Null()
struct ControlId { int id; };
namespace controls {
extern const ControlId Gamma;
extern const ControlId Contrast;
extern const ControlId Saturation;
}
const ControlId controls::Gamma{ 1 };
const ControlId controls::Contrast{ 2 };
const ControlId controls::Saturation{ 3 };
struct ControlInfo {
	float min = 0, max = 0, def = 0;
	ControlInfo() = default;
	ControlInfo(float mn, float mx, float d) : min(mn), max(mx), def(d) {}
};
struct IPAConfigInfo {};
struct IPAContext {
	bool ccmEnabled = true;
	std::map<const ControlId *, ControlInfo> ctrlMap;
	struct { struct { float gamma = 0; std::optional<float> contrast, saturation; } knobs; } activeState;
};
struct Node {
	const char *v = nullptr;
	template<class T> T get(T def) const { return v ? static_cast<T>(std::atof(v)) : def; }
};
struct ValueNode {
	const char *g, *c, *s;
	Node operator[](const std::string &k) const
	{
		Node n;
		n.v = k == "gamma" ? g : k == "contrast" ? c : k == "saturation" ? s : nullptr;
		return n;
	}
};
constexpr float kDefaultGamma = 2.2f;
constexpr float kDefaultContrast = 1.0f;
constexpr float kDefaultSaturation = 1.0f;
namespace ipa::softisp::algorithms {
struct Adjust {
#ifdef CTOR_IN_SNIPPET
	Adjust();
#endif
	int init(IPAContext &context, const ValueNode &tuningData);
	int configure(IPAContext &context, const IPAConfigInfo &configInfo);
	float defaultGamma_, defaultContrast_, defaultSaturation_;
};
#include "ctor.inc"
#include "init.inc"
#include "snippet.inc"
}
static const char *arg(const char *a) { return a[0] == '-' && !a[1] ? nullptr : a; }
int main(int, char **argv)
{
	IPAContext ctx;
	ctx.ccmEnabled = argv[4][0] == '1';
	ValueNode t{ arg(argv[1]), arg(argv[2]), arg(argv[3]) };
	ipa::softisp::algorithms::Adjust a;
	int rc = a.init(ctx, t);
	if (rc) { std::printf("%d\n", rc); return 0; }
	a.configure(ctx, IPAConfigInfo());
	auto d = [&](const ControlId &c) {
		auto i = ctx.ctrlMap.find(&c);
		return i == ctx.ctrlMap.end() ? -1.0f : i->second.def;
	};
	std::printf("0 ctl %g %g %g knob %g %g %g\n", d(controls::Gamma), d(controls::Contrast), d(controls::Saturation),
		    ctx.activeState.knobs.gamma, ctx.activeState.knobs.contrast.value_or(1.0f),
		    ctx.activeState.knobs.saturation.value_or(1.0f));
}
EOF
# the tunings, as "LABEL|GAMMA CONTRAST SATURATION CCM|WANT" ("-" for a value the tuning leaves out)
check_adjust() {
	a=$S/src/ipa/softisp/algorithms/adjust.cpp
	awk '/^Adjust::Adjust\(\)/ { f = 1 } f { print } f && /^}/ { exit }' "$a" > "$W/ctor.inc"
	awk '/^int Adjust::init/ { f = 1 } f { print } f && /^}/ { exit }' "$a" > "$W/init.inc"
	awk '/^int Adjust::configure/ { f = 1 } f { print } f && /^}/ { exit }' "$a" > "$W/snippet.inc"
	grep -q 'Adjust::configure' "$W/snippet.inc" || { echo "FAIL: no Adjust::configure() found in $a"; exit 1; }
	d=; [ -s "$W/ctor.inc" ] && d=-DCTOR_IN_SNIPPET
	"$CXX" -std=c++17 -w $d -I"$W" -o "$W/adjust" "$W/adjust.cpp" ||
		{ echo "FAIL: the harness does not compile from $a"; exit 1; }
	n=0
	while IFS='|' read -r l s want; do
		got=$("$W/adjust" $s)
		[ "$got" = "$want" ] && echo "  ok: $l" || { echo "  FAIL: $l: got '$got', want '$want'"; n=$((n + 1)); }
	done <<'EOF'
no tuning: the old defaults|- - - 1|0 ctl 2.2 1 1 knob 2.2 1 1
gamma, contrast and saturation tuned|1.8 1.2 1.3 1|0 ctl 1.8 1.2 1.3 knob 1.8 1.2 1.3
only contrast tuned|- 1.4 - 1|0 ctl 2.2 1.4 1 knob 2.2 1.4 1
tuned without a colour matrix: no saturation control|1.8 1.2 1.3 0|0 ctl 1.8 1.2 -1 knob 1.8 1.2 1
gamma out of range is rejected|0 - - 1|-22
contrast out of range is rejected|- 2.5 - 1|-22
saturation out of range is rejected|- - -0.5 1|-22
EOF
	return $n
}

# contrast order: DebayerCpu::updateGammaTable() with just enough around it to compile; it prints the table at five
# inputs of the 1024 entry table, on the 0..255 scale
cat > "$W/contrast.cpp" <<'EOF'
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <utility>
namespace utils {
template<class C> struct Enum {
	C &c;
	struct It {
		C &c; size_t i;
		bool operator!=(const It &o) const { return i != o.i; }
		void operator++() { ++i; }
		std::pair<size_t, double &> operator*() { return { i, c[i] }; }
	};
	It begin() { return { c, 0 }; }
	It end() { return { c, c.size() }; }
};
template<class C> Enum<C> enumerate(C &c) { return { c }; }
}
struct DebayerParams { float gamma, contrastExp; };
struct DebayerCpu {
	static constexpr unsigned int kGammaLookupSize = 1024;
	std::array<double, kGammaLookupSize> gammaTable_;
	void updateGammaTable(const DebayerParams &params);
};
#include "snippet.inc"
int main(int, char **argv)
{
	DebayerCpu d;
	d.updateGammaTable({ (float)std::atof(argv[1]), (float)std::atof(argv[2]) });
	std::printf("%.2f %.2f %.2f %.2f %.2f\n", d.gammaTable_[0], d.gammaTable_[256], d.gammaTable_[512],
		    d.gammaTable_[768], d.gammaTable_[1023]);
}
EOF
# the table for "GAMMA CONTRASTEXP" must be the gamma curve first, then the S-curve around the middle of the encoded
# range, within 0.1 of 255; then both shaders must apply gamma before contrast
check_contrast() {
	a=$S/src/libcamera/software_isp/debayer_cpu.cpp
	awk '/^void DebayerCpu::updateGammaTable/ { f = 1 } f { print } f && /^}/ { exit }' "$a" > "$W/snippet.inc"
	grep -q 'updateGammaTable' "$W/snippet.inc" || { echo "FAIL: no updateGammaTable() found in $a"; exit 1; }
	"$CXX" -std=c++17 -w -I"$W" -o "$W/contrast" "$W/contrast.cpp" ||
		{ echo "FAIL: the harness does not compile from $a"; exit 1; }
	n=0
	while IFS='|' read -r l s; do
		got=$("$W/contrast" $s)
		if echo "$s $got" | awk '{ g = $1; e = $2; ok = 1
			for (k = 0; k < 5; k++) { x = (k == 4 ? 1023 : k * 256) / 1023; y = x ^ g
				y = y < 0.5 ? 0.5 * ((y / 0.5) ^ e) : 1 - 0.5 * (((1 - y) / 0.5) ^ e); y *= 255
				if (($(3 + k) - y > 0.1) || (y - $(3 + k) > 0.1)) ok = 0 }
			exit !ok }'; then echo "  ok: $l"
		else echo "  FAIL: $l: table '$got'"; n=$((n + 1)); fi
	done <<'EOF'
contrast 1.25, gamma 2.2 (the 6T's setting)|0.4545 2.4142
contrast 1.5, gamma 2.2|0.4545 6.3138
contrast 0.5, gamma 2.2|0.4545 0.4142
contrast 1.25, gamma 1.0|1.0 2.4142
EOF
	for s in bayer_1x_packed bayer_unpacked; do
		f=$S/src/libcamera/shaders/$s.frag
		if awk '/pow\(rgb, vec3\(gamma\)\)/ { g = 1 } g && /apply_contrast\(rgb\./ { c = 1 }
		    END { exit !(g && c) }' "$f"; then echo "  ok: $s.frag applies gamma before contrast"
		else echo "  FAIL: $s.frag does not apply gamma before contrast"; n=$((n + 1)); fi
	done
	return $n
}

# pdaf pixels: mock headers, just enough of libcamera for pdaf_pixels.h and pdaf_pixels.cpp to compile; those two are
# the patch's own
mkdir -p "$W/mock/libcamera/base" "$W/mock/libcamera/internal"
cat > "$W/mock/libcamera/base/log.h" <<'EOF'
#pragma once
struct PdafNull { template<class T> PdafNull &operator<<(const T &) { return *this; } };
#define LOG_DEFINE_CATEGORY(name)
#define LOG(category, level) PdafNull()
EOF
cat > "$W/mock/libcamera/geometry.h" <<'EOF'
#pragma once
namespace libcamera {
struct Point { int x = 0, y = 0; };
struct Size {
	unsigned int width = 0, height = 0;
	Size() = default;
	Size(unsigned int w, unsigned int h) : width(w), height(h) {}
	bool isNull() const { return !width && !height; }
	bool operator==(const Size &o) const { return width == o.width && height == o.height; }
	bool operator!=(const Size &o) const { return !(*this == o); }
};
}
EOF
cat > "$W/mock/libcamera/internal/bayer_format.h" <<'EOF'
#pragma once
namespace libcamera {
struct BayerFormat {
	enum Order { BGGR, GBRG, GRBG, RGGB };
	enum class Packing { None, CSI2, IPU3 };
	Order order; unsigned int bitDepth; Packing packing;
	BayerFormat(Order o, unsigned int d, Packing p) : order(o), bitDepth(d), packing(p) {}
};
}
EOF
cat > "$W/mock/libcamera/internal/camera_sensor_properties.h" <<'EOF'
#pragma once
#include <vector>
#include <libcamera/geometry.h>
namespace libcamera {
struct CameraSensorProperties {
	struct PhaseDetectionPixels { Size outputSize, period; std::vector<Point> sites; };
};
}
EOF
# the harness: a 64x48 frame with a gradient, its sites made 1.7x too bright, corrected in place; it prints
# "1 WRONG-SITES CHANGED-OTHERS" (a site that is not the rounded mean of its in-frame neighbours at +-2, a pixel that is
# not a site or a padding byte that changed), or "0" when the correction is not enabled for the frame
cat > "$W/pdaf.cpp" <<'EOF'
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <libcamera/internal/software_isp/pdaf_pixels.h>
using namespace libcamera;
static constexpr unsigned int kW = 64, kH = 48, kPad = 16;
static unsigned int depth, stride;
static bool csi2;
static unsigned int get(const std::vector<uint8_t> &b, unsigned int x, unsigned int y)
{
	const uint8_t *r = &b[y * stride];
	if (csi2) {
		const uint8_t *g = r + (x >> 2) * 5;
		unsigned int i = x & 3;
		return (g[i] << 2) | ((g[4] >> (2 * i)) & 3);
	}
	if (depth == 8) return r[x];
	return r[2 * x] | (r[2 * x + 1] << 8);
}
static void set(std::vector<uint8_t> &b, unsigned int x, unsigned int y, unsigned int v)
{
	uint8_t *r = &b[y * stride];
	if (csi2) {
		uint8_t *g = r + (x >> 2) * 5;
		unsigned int i = x & 3;
		g[i] = v >> 2;
		g[4] = (g[4] & ~(3 << (2 * i))) | ((v & 3) << (2 * i));
	} else if (depth == 8) r[x] = v;
	else { r[2 * x] = v & 0xff; r[2 * x + 1] = v >> 8; }
}
int main(int, char **argv)
{
	depth = std::atoi(argv[1]);
	csi2 = argv[2][0] == 'c';
	const unsigned int dsize = std::atoi(argv[3]);
	const unsigned int rowBytes = csi2 ? kW / 4 * 5 : depth == 8 ? kW : kW * 2;
	const unsigned int scale = depth == 8 ? 1 : depth == 10 ? 4 : 16;
	stride = rowBytes + kPad;
	CameraSensorProperties::PhaseDetectionPixels pattern;
	pattern.outputSize = { kW, kH };
	pattern.period = { 16, 16 };
	pattern.sites = { { 1, 1 }, { 9, 1 }, { 5, 5 }, { 13, 5 }, { 5, 9 }, { 13, 9 }, { 1, 13 }, { 9, 13 } };
	auto isSite = [&](unsigned int x, unsigned int y) {
		for (const Point &p : pattern.sites)
			if (x % 16 == (unsigned)p.x && y % 16 == (unsigned)p.y) return true;
		return false;
	};
	std::vector<uint8_t> buf(stride * kH, 0xa5);
	for (unsigned int y = 0; y < kH; y++)
		for (unsigned int x = 0; x < kW; x++) {
			unsigned int v = (10 + x + y) * scale + ((x * 3 + y) & 3);
			set(buf, x, y, isSite(x, y) ? v * 17 / 10 : v);
		}
	const std::vector<uint8_t> before = buf;
	PdafPixelCorrector c;
	BayerFormat fmt(BayerFormat::RGGB, depth, csi2 ? BayerFormat::Packing::CSI2 : BayerFormat::Packing::None);
	if (c.configure(pattern, { kW, kH + dsize }, stride, fmt) || !c.correct({ buf.data(), buf.size() })) {
		std::printf("0\n");
		return 0;
	}
	unsigned int wrong = 0, changed = 0;
	for (unsigned int y = 0; y < kH; y++) {
		for (unsigned int x = 0; x < kW; x++) {
			unsigned int v = get(buf, x, y);
			if (!isSite(x, y)) { changed += v != get(before, x, y); continue; }
			unsigned int sum = 0, n = 0;
			if (x >= 2) { sum += get(before, x - 2, y); n++; }
			if (x + 2 < kW) { sum += get(before, x + 2, y); n++; }
			if (y >= 2) { sum += get(before, x, y - 2); n++; }
			if (y + 2 < kH) { sum += get(before, x, y + 2); n++; }
			wrong += v != (sum + n / 2) / n;
		}
		for (unsigned int i = rowBytes; i < stride; i++)
			changed += buf[y * stride + i] != before[y * stride + i];
	}
	std::printf("1 %u %u\n", wrong, changed);
}
EOF
# the patch's pdaf_pixels.cpp compiled with the harness (a stub that prints "absent" where there is none); the frames,
# as "LABEL|BITS PACKING SIZE-DELTA|WANT"
check_pdaf() {
	p=$S/src/libcamera/software_isp/pdaf_pixels.cpp
	if [ ! -e "$p" ]; then
		printf '#!/bin/sh\necho absent\n' > "$W/pdaf"; chmod +x "$W/pdaf"
	else
		"$CXX" -std=c++20 -w -I"$W/mock" -I"$S/include" -o "$W/pdaf" "$W/pdaf.cpp" "$p" ||
			{ echo "FAIL: the harness does not compile from $p"; exit 1; }
	fi
	n=0
	while IFS='|' read -r l s want; do
		got=$("$W/pdaf" $s)
		[ "$got" = "$want" ] && echo "  ok: $l" || { echo "  FAIL: $l: got '$got', want '$want'"; n=$((n + 1)); }
	done <<'EOF'
10-bit CSI-2 packed (the IMX376's format): sites become the neighbours' mean|10 csi2 0|1 0 0
8-bit: sites become the neighbours' mean|8 none 0|1 0 0
12-bit in a 16-bit container: sites become the neighbours' mean|12 none 0|1 0 0
a frame of another size than the pattern's is left alone|10 csi2 2|0
12-bit CSI-2 packed is not supported, the frame is left alone|12 csi2 0|0
EOF
	return $n
}

# tuning files: the three tuning files in the tree $1 (default $S), against that tree's soft ISP. Every algorithm the
# file names must be one the soft ISP has, every key it sets must be one that algorithm reads (the soft ISP's
# algorithms delegate to the shared libipa ones, so the key is looked for in the whole ipa source tree), the lens
# shading grids must be 17x17 per channel and the exposure target must be a relative luminance the AGC can steer to
check_tuning() {
	n=0 d=${1:-$S}/src/ipa/softisp/data a=${1:-$S}/src/ipa/softisp/algorithms i=${1:-$S}/src/ipa
	for f in imx371 imx376 imx519; do
		y=$d/$f.yaml
		[ -f "$y" ] || { echo "  FAIL: no $f.yaml"; n=$((n + 1)); continue; }
		grep -q "'$f.yaml'" "$d/meson.build" || { echo "  FAIL: $f.yaml is not installed"; n=$((n + 1)); }
		for algo in $(sed -n 's/^  - \([A-Za-z]*\):.*/\1/p' "$y"); do
			src=$(grep -l "REGISTER_IPA_ALGORITHM([A-Za-z]*, \"$algo\")" "$a"/*.cpp)
			[ -n "$src" ] || { echo "  FAIL: $f.yaml: the soft ISP has no $algo"; n=$((n + 1)); continue; }
			for k in $(awk -v A="$algo" '/^  - / { on = ($0 ~ "^  - " A ":") }
			    on && /^      [A-Za-z]+:/ { sub(/^ +/, ""); sub(/:.*/, ""); print }' "$y"); do
				grep -rq "tuningData\[\"$k\"\]" "$i" ||
					{ echo "  FAIL: $f.yaml: $algo does not read $k"; n=$((n + 1)); }
			done
		done
		g=$(awk '/^          [rgb]: \[/ { on = 1; c = 0; next } on && /\]/ { print c; on = 0; next }
		    on { c += gsub(/[0-9]+/, "&") }' "$y")
		[ -n "$g" ] && [ $(($(echo "$g" | wc -l) % 3)) = 0 ] && ! echo "$g" | grep -qv '^289$' ||
			{ echo "  FAIL: $f.yaml: the lens shading grids are not 17x17 per channel"; n=$((n + 1)); }
		awk '/^  - Agc:/ { on = 1; next } /^  - / { on = 0 } on && /^      relativeLuminanceTarget:/ { t = $2 }
		    END { exit !(t > 0 && t <= 1) }' "$y" ||
			{ echo "  FAIL: $f.yaml: no relative luminance target in (0, 1]"; n=$((n + 1)); }
	done
	# the algorithms register themselves from static constructors that nothing references: linked from a static
	# library with link_with the linker drops them, and the installed IPA knows no algorithm at all
	awk '/^mod = shared_module\(/ { on = 1 } on && /link_whole *: *softisp_algo_lib/ { w = 1 } on && /\)$/ { on = 0 }
	    /^softisp_sources \+= softisp_ipa_algorithms/ { w = 1 } END { exit !w }' "${1:-$S}/src/ipa/softisp/meson.build" ||
		{ echo "  FAIL: ipa_softisp leaves out the algorithms' objects"; n=$((n + 1)); }
	return $n
}

# low bits: the packed raw shader's rawpx() compiled as C++ over a texture of two rows of 16 packed pixels (RAW10P:
# 4 high bytes and one byte of low bits per 4 pixels, RAW12P: 2 and 1 per 2) whose values cover every combination of
# low bits; it prints the pixels rawpx() reads wrong ("absent" where there is no rawpx())
cat > "$W/lowbits.cpp" <<'EOH'
#include <cmath>
#include <cstdio>
#include <vector>
#if defined(RAW10P)
#define BPP 1.25
static const int kBits = 10, kGroup = 4;
#else
#define BPP 1.5
static const int kBits = 12, kGroup = 2;
#endif
struct vec2 {
	float x, y;
	vec2(double a) : x(a), y(a) {}
	vec2(double a, double b) : x(a), y(b) {}
};
static vec2 operator+(vec2 a, vec2 b) { return { a.x + b.x, a.y + b.y }; }
static vec2 operator-(vec2 a, vec2 b) { return { a.x - b.x, a.y - b.y }; }
static vec2 operator/(vec2 a, vec2 b) { return { a.x / b.x, a.y / b.y }; }
static vec2 operator/(vec2 a, double b) { return { a.x / b, a.y / b }; }
struct vec4 { float r; };
struct sampler2D {};
/* the GLSL built-ins the shader's rawpx() uses, as C++ functions */
using std::exp2;
using std::floor;
static double mod(double a, double b) { return a - b * std::floor(a / b); }
static vec2 clamp(vec2 v, vec2 lo, vec2 hi)
{
	return { std::min(std::max(v.x, lo.x), hi.x), std::min(std::max(v.y, lo.y), hi.y) };
}
static const int kWidth = 16, kRows = 2, kStride = kWidth / kGroup * (kGroup + 1);
static std::vector<unsigned char> tex(kStride * kRows);
static sampler2D tex_y;
static vec2 tex_size(kWidth, kRows);
static vec2 tex_step(1.0 / (kStride - 1), 1.0 / (kRows - 1));
/* nearest sampling of a GL_LUMINANCE texture as wide as the stride */
static vec4 texture2D(sampler2D, vec2 c)
{
	return { tex[static_cast<int>(std::floor(c.y * kRows)) * kStride + static_cast<int>(std::floor(c.x * kStride))] /
		  255.0f };
}
#include "rawpx.inc"
int main()
{
	const int lowBits = kBits - 8;
	int v[kRows][kWidth];
	for (int y = 0; y < kRows; y++) {
		for (int x = 0; x < kWidth; x++) {
			v[y][x] = (x * (kBits == 10 ? 37 : 389) + y * 211 + 5) % (1 << kBits);
			unsigned char *g = &tex[y * kStride + x / kGroup * (kGroup + 1)];
			g[x % kGroup] = v[y][x] >> lowBits;
			g[kGroup] |= (v[y][x] & ((1 << lowBits) - 1)) << (lowBits * (x % kGroup));
		}
	}
	/* the shader's values are on the 8-bit scale: v / 2^(bits - 8) / 255 */
	const double scale = 255.0 * (1 << lowBits);
	int px = 0;
	for (int y = 0; y < kRows; y++) {
		for (int x = 0; x < kWidth; x++) {
			if (std::fabs(rawpx(vec2(x, y)) * scale - v[y][x]) > 0.05)
				px++;
		}
	}
	std::printf("%d\n", px);
}
EOH
# rawpx() must read every pixel whole; the shader must fetch its pixels through it
check_lowbits() {
	sh=$S/src/libcamera/shaders/bayer_1x_packed.frag n=0
	awk '/^float rawpx\(/ { f = 1 } f { print } f && /^}/ { exit }' "$sh" > "$W/rawpx.inc"
	if [ ! -s "$W/rawpx.inc" ]; then
		printf '#!/bin/sh\necho absent\n' > "$W/lowbits"; chmod +x "$W/lowbits"
	else
		"$CXX" -std=c++17 -w -I"$W" -o "$W/lowbits" "$W/lowbits.cpp" ||
			{ echo "FAIL: the harness does not compile from $sh"; exit 1; }
	fi
	for m in RAW10P RAW12P; do
		got=$("$W/lowbits")
		[ "$got" = 0 ] && echo "  ok: $m: rawpx() reads all bits of the 32 pixels" ||
			{ echo "  FAIL: $m: rawpx() reads $got of the 32 pixels wrong"; n=$((n + 1)); }
	done
	grep -q '^[[:space:]]*#define fetch(x, y) rawpx(' "$sh" && echo "  ok: the shader fetches through rawpx()" ||
		{ echo "  FAIL: the shader does not fetch through rawpx()"; n=$((n + 1)); }
	return $n
}

# the tree -----------------------------------------------------------------------------------------------------------
S=$W/libcamera-0.8.0
mkdir "$S" && tar -C "$S" --strip-components=1 -xzf "$C/libcamera_0.8.0.orig.tar.gz" &&
	tar -C "$S" -xJf "$C/libcamera_0.8.0-4.debian.tar.xz" || { echo "FAIL: cannot unpack the source"; exit 1; }
# apply_series DIR SERIES: every patch SERIES names, in order, to $S
apply_series() { grep -v '^[[:space:]]*\(#\|$\)' "$2" | while read -r p; do
	(cd "$S" && patch -s -N -p1 --no-backup-if-mismatch < "$1/$p") || { echo "  FAIL: $p does not apply"; exit 1; }
done; }
[ ! -e "$S/debian/patches/series" ] || apply_series "$S/debian/patches" "$S/debian/patches/series" ||
	{ echo "FAIL: Debian's own series does not apply"; exit 1; }

# before STEP: the tree as it is, just before the step's first patch, must fail the step's check
before() {
	bfn=${1#*:} bmin=${bfn#*:} bfn=${bfn%%:*}
	"$bfn" > "$W/before.out"
	brc=$?
	if [ $brc -ge "$bmin" ]; then echo "  ok: before ${1%%:*} the tree fails $bfn ($brc misses)"
	else echo "  FAIL: before ${1%%:*} the tree passes $bfn, with $brc misses (want $bmin)"; FAILS=$((FAILS + 1)); fi
}

# the series one patch at a time
while read -r PATCH <&3; do
	NUM=
	case $PATCH in fajita-*) NUM=${PATCH#fajita-}; NUM=${NUM%%-*};; esac
	if [ -n "$NUM" ]; then
		for STEP in $STEPS; do
			[ "${STEP%%:*}" = "$NUM" ] && before "$STEP"
		done
	fi
	(cd "$S" && patch -s -N -p1 --no-backup-if-mismatch < "$P/$PATCH") || { echo "  FAIL: $PATCH does not apply"; exit 1; }
done 3< "$P/series"
echo "  ok: the series applies to Debian's 0.8.0-4, one patch at a time"

# the whole series: every check passes
for st in $STEPS; do
	fn=${st#*:} fn=${fn%%:*}
	"$fn" || FAILS=$((FAILS + $?))
done

[ $FAILS = 0 ] && echo "all ok" || { echo "$FAILS failed"; exit 1; }
