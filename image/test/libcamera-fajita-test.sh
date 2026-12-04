#!/bin/sh
# libcamera-fajita-test.sh: patches/libcamera/0.7.2-1+surya21+fajita14 applies to Debian's libcamera 0.7.2-1, starts
# with the system image's +surya20 series and +surya21's GStreamer patch unchanged (every file byte for byte), and its
# 22 OnePlus 6T patches do what the README says. One tree is built: Debian's own series, then the folder's series
# one patch at a time. Just before the first patch of each of fourteen steps the step's check runs and must FAIL (the
# tree is then what the series was without that step); after the whole series is applied all fourteen checks run and
# must PASS. The fourteen checks, in series order:
#   sensors          0001-0004  imx371, imx376, imx519 get a camera sensor helper (Sony gain model 1024 / (1024 - code),
#                               10-bit black level 64); imx371 and imx376 get sensor properties. Before: +surya20 and
#                               +surya21 only, where the auto exposure computes NaN gains for them
#   awb dark         0005       the white balance keeps its gains in a frame within a level of black, clamps R and B
#   stats window     0006       the GPU debayer gives the statistics the part of the sensor frame the picture shows
#   adjust defaults  0007       gamma, contrast, saturation defaults come from the tuning file, bad values are rejected
#   agc target       0008       the auto exposure target comes from the tuning file and is used in steps and jumps
#   awb settle       0009       the first white balance estimate settles on a well exposed frame
#   contrast order   0010       the contrast S-curve is applied after gamma, in the CPU table and both shaders
#   lsc              0011-0016  lens shading correction: Lsc::interpolate() and both shaders
#   pdaf pixels      0017       the IMX376's phase-detection pixels are replaced by their neighbours' mean
#   awb provisional  0018       a frame too dark to settle on is balanced with its own estimate, not counted
#   agc dark         0019       the exposure jumps from a frame at the mean sample value's floor and far under target
#   tuning files     0020       imx371/imx376/imx519.yaml are installed and the soft ISP reads every key they hold
#   low bits         0021       the packed raw shader reads all 10 or 12 bits of each pixel, in both of its paths
#   digital gain     0022       the most digital gain the auto exposure adds comes from the tuning file, 16 for the
#                               imx371 and imx376, 4 without the key
# Most checks compile a small harness around the patched file's own lines with $CXX and feed it cases; the
# checks that run later in the series than their patch (awb dark, awb settle, agc target, ...) must still hold on the
# finished tree, where the harnesses read the lines as the later patches left them.
# The source comes from snapshot.debian.org, checked against the .dsc's sha256, into $LC_SRC_CACHE (default
# ~/.cache/vibeos-test/libcamera-0.7.2-1).
# Needs sh, curl, tar (gz, xz), patch, awk, grep, sed, paste, cmp, sha256sum and a C++20 compiler (c++, or $CXX); writes
# only the cache and a temporary directory.
set -u
T=$(cd "$(dirname "$0")/../.." && pwd)
P=$T/patches/libcamera/0.7.2-1+surya21+fajita14
S20=$T/patches/libcamera/0.7.2-1+surya20 S21=$T/patches/libcamera/0.7.2-1+surya21
C=${LC_SRC_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/vibeos-test/libcamera-0.7.2-1}
DSC=libcamera_0.7.2-1.dsc DSC_SHA256=b162125bb8d26641b3b71ed32d344a06ae7fb4e732043db7a081615ffd039983
CXX=${CXX:-c++}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
FAILS=0
# the steps: FIRST-PATCH:CHECK:MINIMUM-MISSES (the misses the check must show on the tree before the step)
STEPS="0001:check_sensors:4 0005:check_awb_dark:1 0006:check_stats_window:1 0007:check_adjust:1 0008:check_agc_target:1
0009:check_awb_settle:1 0010:check_contrast:1 0011:check_lsc:1 0017:check_pdaf:1 0018:check_awb_provisional:1
0019:check_agc_dark:1 0020:check_tuning:1 0021:check_lowbits:1
0022:check_digital_gain:1"
command -v "$CXX" >/dev/null || { echo "FAIL: no C++ compiler ($CXX)"; exit 1; }
mkdir -p "$C"
# get NAME SHA1: the file as snapshot.debian.org stores it, by its sha1
get() {
	[ -s "$C/$1" ] && return
	curl -fsSL -o "$C/$1.part" "https://snapshot.debian.org/file/$2" && mv "$C/$1.part" "$C/$1" ||
		{ echo "FAIL: cannot download $1"; exit 1; }
}
get $DSC 7fa054701a1eaa9dd9e51077f469288ccb8d908c
get libcamera_0.7.2.orig.tar.gz 0bf151348f76cfb63c0a28dfae6b45dcddd94fc4
get libcamera_0.7.2-1.debian.tar.xz ca4cc34f6d1aa4825fbfc2b397aa4581e9335405
echo "$DSC_SHA256  $C/$DSC" | sha256sum -c --quiet - || { echo "FAIL: $DSC is not the pinned one"; exit 1; }
awk '/^Checksums-Sha256:/ { s = 1; next } /^[^ ]/ { s = 0 } s { print $1 "  " C "/" $3 }' C="$C" "$C/$DSC" |
	sha256sum -c --quiet - || { echo "FAIL: the source tarballs do not match $DSC"; exit 1; }

# the series: +surya20's patches, +surya21's, then the 22 OnePlus 6T patches numbered 0001 to 0022
n20=$(grep -c . "$S20/series") n21=$(grep -c . "$S21/series")
[ "$(sed -n "1,${n20}p" "$P/series")" = "$(cat "$S20/series")" ] &&
	[ "$(sed -n "$((n20 + 1)),$((n20 + n21))p" "$P/series")" = "$(cat "$S21/series")" ] &&
	echo "  ok: series starts with +surya20's, then +surya21's" ||
	{ echo "  FAIL: series does not start with +surya20, +surya21"; FAILS=$((FAILS + 1)); }
for f in $(cat "$S20/series"); do cmp -s "$P/$f" "$S20/$f" || { echo "  FAIL: $f is not +surya20's"; FAILS=$((FAILS + 1)); }; done
for f in $(cat "$S21/series"); do cmp -s "$P/$f" "$S21/$f" || { echo "  FAIL: $f is not +surya21's"; FAILS=$((FAILS + 1)); }; done
sed -n "$((n20 + n21 + 1)),\$p" "$P/series" | awk '{ n = $0; sub(/^fajita-/, "", n); sub(/-.*/, "", n)
	if (n + 0 != NR || length(n) != 4) bad = 1 } END { exit bad || NR != 22 }' &&
	echo "  ok: then 22 patches, fajita-0001 to fajita-0022, in order" ||
	{ echo "  FAIL: the rest of the series is not fajita-0001 to fajita-0022"; FAILS=$((FAILS + 1)); }
[ "$(LC_ALL=C ls "$P" | grep '\.patch$' | sort)" = "$(sort "$P/series")" ] && echo "  ok: series and the patch files match" ||
	{ echo "  FAIL: series and the patch files differ"; FAILS=$((FAILS + 1)); }
# five of the six lens shading patches are libcamera's own commits, cherry-picked with -x
k=0
for f in "$P"/fajita-001[1-6]-*.patch; do grep -q '^(cherry picked from commit ' "$f" && k=$((k + 1)); done
[ $k = 5 ] && echo "  ok: five of the six lens shading patches (0011-0016) are cherry-picked with -x" ||
	{ echo "  FAIL: $k of the lens shading patches name their upstream commit, want 5"; FAILS=$((FAILS + 1)); }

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

# awb dark: Awb::process()'s lines from the channel sums to greyB, with just enough around them to compile; it prints
# "R B" (the grey-world gains), or "kept" when the code returns before computing them. The frames are never settling
# ones here (that is the settle and provisional checks' ground), so the lines run as they do once the white balance
# has settled; the later patches' constants come from awb.h
cat > "$W/awb_dark.cpp" <<'EOF'
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
struct Sum {
	uint64_t v[3];
	uint64_t r() const { return v[0]; }
	uint64_t g() const { return v[1]; }
	uint64_t b() const { return v[2]; }
};
struct Stats { uint64_t neutralCount; };
struct Ctx { struct { struct { float gains[3]; } awb; } activeState; };
struct Null { template<class T> Null &operator<<(const T &) { return *this; } };
#define LOG(category, level) Null()
static bool printed;
struct Awb {
#include "consts.inc"
	unsigned int startFrames_ = 0, settleWait_ = 0, lockedFrames_ = 0;
	void f(Ctx &context, const Stats *stats, bool neutral, uint64_t nPixels, const Sum &sum)
	{
		const bool settling = false;
#include "snippet.inc"
		(void)gains;
		std::printf("%.4f %.4f\n", greyR, greyB);
		printed = true;
	}
};
int main(int, char **argv)
{
	Ctx context{};
	Awb a;
	Stats stats{ std::strtoull(argv[6], nullptr, 10) };
	Sum sum{ { std::strtoull(argv[1], nullptr, 10), std::strtoull(argv[2], nullptr, 10),
		   std::strtoull(argv[3], nullptr, 10) } };
	a.f(context, &stats, argv[5][0] == '1', std::strtoull(argv[4], nullptr, 10), sum);
	if (!printed)
		std::printf("kept\n");
}
EOF
check_awb_dark() {
	a=$S/src/ipa/simple/algorithms/awb.cpp
	awk 'f { print } /: stats->sum_\.max\(offset \+ minValid\) - offset;/ { f = 1 } f && /const float greyB/ { exit }' "$a" \
		> "$W/snippet.inc"
	grep -q 'const float greyB' "$W/snippet.inc" || { echo "FAIL: no gain computation found in $a"; exit 1; }
	grep 'static constexpr' "$S/src/ipa/simple/algorithms/awb.h" > "$W/consts.inc"
	"$CXX" -std=c++17 -w -I"$W" -o "$W/awb_dark" "$W/awb_dark.cpp" ||
		{ echo "FAIL: the harness does not compile from $a"; exit 1; }
	n=0
	while IFS='|' read -r l s p want; do
		got=$("$W/awb_dark" $s $p)
		[ "$got" = "$want" ] && echo "  ok: $l" || { echo "  FAIL: $l: got '$got', want '$want'"; n=$((n + 1)); }
	done <<'EOF'
dark frame (green within a level of black, blue noise): gains kept|60 1 30|1000 0 0|kept
ordinary frame: grey-world gains|50000 100000 80000|1000 0 0|2.0000 1.2500
strongly red frame: red gain clamped to 1/4|1000000 100000 100000|1000 0 0|0.2500 1.0000
almost no red: red gain clamped to 4|1000 100000 100000|1000 0 0|4.0000 1.0000
near-neutral pixels lit: their own gains|200 500 400|1000 1 100|2.5000 1.2500
near-neutral pixels dark: gains kept|20 50 40|1000 1 100|kept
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
struct Ctl { int id; };
namespace controls { Ctl Gamma{ 1 }, Contrast{ 2 }, Saturation{ 3 }; }
struct ControlInfo { float def = 0; ControlInfo() = default; ControlInfo(float, float, float d) : def(d) {} };
struct IPAConfigInfo {};
struct IPAContext {
	bool ccmEnabled = true;
	std::map<const Ctl *, ControlInfo> ctrlMap;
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
struct Adjust {
#ifdef CTOR_IN_SNIPPET
	Adjust();
#endif
	int init(IPAContext &context, const ValueNode &tuningData);
	int configure(IPAContext &context, const IPAConfigInfo &configInfo);
	float defaultGamma_, defaultContrast_, defaultSaturation_;
};
#include "snippet.inc"
static const char *arg(const char *a) { return a[0] == '-' && !a[1] ? nullptr : a; }
int main(int, char **argv)
{
	IPAContext ctx;
	ctx.ccmEnabled = argv[4][0] == '1';
	ValueNode t{ arg(argv[1]), arg(argv[2]), arg(argv[3]) };
	Adjust a;
	int rc = a.init(ctx, t);
	if (rc) { std::printf("%d\n", rc); return 0; }
	a.configure(ctx, IPAConfigInfo());
	auto d = [&](const Ctl &c) { auto i = ctx.ctrlMap.find(&c); return i == ctx.ctrlMap.end() ? -1.0f : i->second.def; };
	std::printf("0 ctl %g %g %g knob %g %g %g\n", d(controls::Gamma), d(controls::Contrast), d(controls::Saturation),
		    ctx.activeState.knobs.gamma, ctx.activeState.knobs.contrast.value_or(1.0f),
		    ctx.activeState.knobs.saturation.value_or(1.0f));
}
EOF
# the tunings, as "LABEL|GAMMA CONTRAST SATURATION CCM|WANT" ("-" for a value the tuning leaves out)
check_adjust() {
	a=$S/src/ipa/simple/algorithms/adjust.cpp
	awk '/^(Adjust::Adjust\(\)|int Adjust::init)/ { f = 1 } /^void Adjust::queueRequest/ { exit } f { print }' "$a" \
		> "$W/snippet.inc"
	grep -q 'Adjust::configure' "$W/snippet.inc" || { echo "FAIL: no Adjust::configure() found in $a"; exit 1; }
	d=; grep -q 'Adjust::Adjust()' "$W/snippet.inc" && d=-DCTOR_IN_SNIPPET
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

# agc target: everything of agc.cpp from the histogram's bin count to the end of updateExposure(), with mocks for the
# tuning node, the context and the frame context; it prints the status of init() and the exposure, analogue gain and
# digital gain updateExposure() leaves
cat > "$W/agc_target.cpp" <<'EOF'
#include <algorithm>
#include <cerrno>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
struct Null { template<class T> Null &operator<<(const T &) { return *this; } };
#define LOG(category, level) Null()
struct Node {
	const char *v = nullptr;
	template<class T> T get(T def) const { return v ? static_cast<T>(std::atof(v)) : def; }
};
struct ValueNode {
	const char *target;
	Node operator[](const std::string &k) const { Node n; if (k == "target") n.v = target; return n; }
};
struct IPAContext {
	struct {
		struct {
			double againMin = 1, again10 = 1, againMax = 16, againMinStep = 0.1;
			int32_t exposureMin = 1, exposureMax = 1000;
		} agc;
	} configuration;
	struct { struct { int32_t exposure = 100; double again = 1, digitalGain = 1; bool valid = true; } agc; } activeState;
};
struct IPAFrameContext { struct { int32_t exposure = 100; double gain = 1; } sensor; };
namespace ipa::soft::algorithms {
struct Agc {
	Agc();
	int init(IPAContext &context, const ValueNode &tuningData);
	void updateExposure(IPAContext &context, IPAFrameContext &frameContext, double exposureMSV, double mean);
	double exposureOptimal_ = 0, meanOptimal_ = 0, maxDigitalGain_ = 0;
};
#include "snippet.inc"
}
int main(int, char **argv)
{
	IPAContext ctx;
	IPAFrameContext fc;
	ipa::soft::algorithms::Agc a;
	int rc = 0;
#ifdef HAVE_INIT
	rc = a.init(ctx, ValueNode{ argv[1][0] == '-' && !argv[1][1] ? nullptr : argv[1] });
	if (rc) { std::printf("%d\n", rc); return 0; }
#endif
	a.updateExposure(ctx, fc, std::atof(argv[2]), std::atof(argv[3]));
	std::printf("%d %d %g %g\n", rc, fc.sensor.exposure, fc.sensor.gain, ctx.activeState.agc.digitalGain);
}
EOF
# the tunings and frames, as "LABEL|TARGET MSV MEAN|WANT" (TARGET "-" for a tuning without one), from an exposure of 100
# at unity gain; WANT is "STATUS EXPOSURE GAIN DIGITAL" or the status of a rejected tuning
check_agc_target() {
	a=$S/src/ipa/simple/algorithms/agc.cpp
	awk '/^static constexpr unsigned int kExposureBinsCount/ { f = 1 } /^void Agc::process\(/ { exit } f { print }' "$a" \
		> "$W/snippet.inc"
	grep -q 'Agc::updateExposure' "$W/snippet.inc" || { echo "FAIL: no Agc::updateExposure() found in $a"; exit 1; }
	d=; grep -q 'Agc::init(' "$W/snippet.inc" && d=-DHAVE_INIT
	"$CXX" -std=c++17 -w $d -I"$W" -o "$W/agc_target" "$W/agc_target.cpp" ||
		{ echo "FAIL: the harness does not compile from $a"; exit 1; }
	n=0
	while IFS='|' read -r l s want; do
		got=$("$W/agc_target" $s)
		[ "$got" = "$want" ] && echo "  ok: $l" || { echo "  FAIL: $l: got '$got', want '$want'"; n=$((n + 1)); }
	done <<'EOF'
no target, a frame on the default of 2.0: nothing changes|- 2.0 0.3|0 100 1 1
target 1.7, a frame at 2.0 is too bright: exposure down|1.7 2.0 0.3|0 98 1 1
target 1.7, a frame at 1.7 is on target: nothing changes|1.7 1.7 0.3|0 100 1 1
target 3.0, a frame at 2.0 is far below it: jump to the target's mean|3.0 2.0 0.25|0 200 1 1
target 1.7, a dark frame: jump to the target's mean|1.7 1.0 0.05|0 480 1 1
target below the histogram's range is rejected|0.5 2.0 0.3|-22
target above the histogram's range is rejected|5.5 2.0 0.3|-22
EOF
	return $n
}

# awb settle and awb provisional share one harness: the lines of Awb::process() from the settling decision to the
# grey-world gains, with the constants of awb.h. It is fed runs of frames ("COUNT:R,G,B" is COUNT frames of those mean
# levels above black, 1000 pixels, none near-neutral). Mode "s" prints the first frame that counted towards settling
# (startFrames_ went up) with the gains of that frame, or "never"; mode "p" prints the last red and blue estimate of any
# frame and the number of estimates counted towards settling, or "kept"
cat > "$W/awb_frames.cpp" <<'EOF'
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
struct Null { template<class T> Null &operator<<(const T &) { return *this; } };
#define LOG(category, level) Null()
template<class T> struct RGB {
	T v[3];
	T r() const { return v[0]; } T g() const { return v[1]; } T b() const { return v[2]; }
	RGB max(T m) const { RGB o; for (int i = 0; i < 3; i++) o.v[i] = std::max(v[i], m); return o; }
	RGB operator-(T m) const { RGB o; for (int i = 0; i < 3; i++) o.v[i] = v[i] - m; return o; }
};
struct Stats { uint64_t neutralCount; RGB<uint64_t> sum_, sumNeutral_; };
struct Ctx {
	struct {
		struct {
			struct { float v[3]; float r() const { return v[0]; } float b() const { return v[2]; } } gains;
		} awb;
	} activeState;
};
struct Awb {
#include "consts.inc"
	unsigned int startFrames_ = 0, settleWait_ = 0, lockedFrames_ = 0;
	Ctx context;
	bool ok = false, counted = false;
	float R = 0, B = 0;
	void step(const Stats *stats)
	{
		const uint8_t blackLevel = 0;
		const uint64_t nPixels = 1000, offset = 0, minValid = 1;
		const unsigned int framesBefore = startFrames_;
		ok = counted = false;
#include "snippet.inc"
		(void)gains;
		R = greyR; B = greyB; ok = true; counted = startFrames_ > framesBefore;
	}
};
int main(int argc, char **argv)
{
	Awb a;
	const bool settleMode = argv[1][0] == 's';
	int frame = 0;
	bool any = false;
	float R = 0, B = 0;
	for (int i = 2; i < argc; i++) {
		int n; double r, g, b;
		std::sscanf(argv[i], "%d:%lf,%lf,%lf", &n, &r, &g, &b);
		while (n--) {
			frame++;
			Stats s{ 0, { { (uint64_t)(r * 1000), (uint64_t)(g * 1000), (uint64_t)(b * 1000) } }, {} };
			s.sumNeutral_ = s.sum_;
			a.step(&s);
			if (settleMode && a.counted) { std::printf("frame %d %.4f %.4f\n", frame, a.R, a.B); return 0; }
			if (a.ok) { any = true; R = a.R; B = a.B; }
		}
	}
	if (settleMode)
		std::printf("never\n");
	else if (any)
		std::printf("%.4f %.4f %u\n", R, B, a.startFrames_);
	else
		std::printf("kept\n");
}
EOF
# build_awb_frames: the harness from the tree's awb.cpp and awb.h as $W/awb_frames
build_awb_frames() {
	a=$S/src/ipa/simple/algorithms/awb.cpp
	awk '/const bool settling = startFrames_/ { f = 1 } f { print } f && /const float greyB/ { exit }' "$a" > "$W/snippet.inc"
	grep -q 'const float greyB' "$W/snippet.inc" || { echo "FAIL: no gain computation found in $a"; exit 1; }
	grep 'static constexpr' "$S/src/ipa/simple/algorithms/awb.h" > "$W/consts.inc"
	"$CXX" -std=c++17 -w -I"$W" -o "$W/awb_frames" "$W/awb_frames.cpp" ||
		{ echo "FAIL: the harness does not compile from $a"; exit 1; }
}
# awb settle: the runs of frames, as "LABEL|FRAMES|WANT". The old frames-to-gains reading ("the first frame that
# produced gains") no longer holds once the provisional estimates of 0018 give a dark frame gains of its own, so the
# harness reads the frame that counted towards settling instead; on the tree before 0009 that is the first frame
# that reaches the gain computation, as it was
check_awb_settle() {
	build_awb_frames
	n=0
	while IFS='|' read -r l s want; do
		got=$("$W/awb_frames" s $s)
		[ "$got" = "$want" ] && echo "  ok: $l" || { echo "  FAIL: $l: got '$got', want '$want'"; n=$((n + 1)); }
	done <<'EOF'
a well exposed first frame: grey world at once|1:50,100,57|frame 1 2.0000 1.7544
a dark first frame is skipped, the second is well exposed|1:8,10,9 1:50,100,57|frame 2 2.0000 1.7544
ten dark frames are skipped|10:8,10,9 1:50,100,57|frame 11 2.0000 1.7544
a scene that stays dark settles after 30 frames|40:8,10,9|frame 31 1.2500 1.1111
a frame just under 24 levels is still too dark|1:20,23,21 1:50,100,57|frame 2 2.0000 1.7544
a frame at 24 levels settles|1:20,24,21|frame 1 1.2000 1.1429
EOF
	return $n
}
# awb provisional: the runs of frames, as "LABEL|FRAMES|WANT"
check_awb_provisional() {
	build_awb_frames
	n=0
	while IFS='|' read -r l s want; do
		got=$("$W/awb_frames" p $s)
		[ "$got" = "$want" ] && echo "  ok: $l" || { echo "  FAIL: $l: got '$got', want '$want'"; n=$((n + 1)); }
	done <<'EOF'
a frame 3 levels above black is balanced at once, not counted|1:2.5,3,1|1.2000 3.0000 0
a frame under 2 levels keeps the gains|1:1.5,1.5,1.5|kept
the gains of a dark frame stay when a darker one follows|1:2.5,3,1 1:1.5,1.5,1.5|1.2000 3.0000 0
five dark frames are balanced and none counted|5:2.5,3,1|1.2000 3.0000 0
a well exposed frame after dark ones settles in full|5:2.5,3,1 1:32,40,20|1.2500 2.0000 1
after 30 dark frames the next one counts|30:2.5,3,1 1:2.5,3,1|1.2000 3.0000 1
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
		if awk '/pow\(rgb, vec3\(gamma\)\)/ { g = NR } /rgb\.r = apply_contrast\(rgb\.r\)/ { c = NR } END { exit !(g && c && g < c) }' \
			"$S/src/libcamera/shaders/$s.frag"; then echo "  ok: $s.frag applies gamma before contrast"
		else echo "  FAIL: $s.frag applies contrast before gamma"; n=$((n + 1)); fi
	done
	return $n
}

# lsc: Lsc::interpolate() with just enough around it to compile; two sets (3000 K and 6000 K, constant over the grid) are
# interpolated for a colour temperature and the first and the last cell of the table are printed as
# "R G B PADDING R G B PADDING", UQ<2, 6> values
cat > "$W/lsc.cpp" <<'EOF'
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <iterator>
#include <map>
#include <vector>
struct DebayerParams {
	static constexpr unsigned int kLscGridSize = 17;
	static constexpr unsigned int kLscValuesPerCell = 4;
	using LscLookupTable = std::array<uint8_t, kLscGridSize * kLscGridSize * kLscValuesPerCell>;
};
constexpr unsigned int kGridSize = DebayerParams::kLscGridSize;
struct Lsc {
	using Components = std::array<std::vector<uint8_t>, 3>;
	void interpolate(unsigned int ct, DebayerParams::LscLookupTable &lut) const;
	std::map<unsigned int, Components> sets_;
};
#include "snippet.inc"
int main(int, char **argv)
{
	Lsc l;
	const unsigned int n = kGridSize * kGridSize;
	l.sets_[3000] = { std::vector<uint8_t>(n, 100), std::vector<uint8_t>(n, 64), std::vector<uint8_t>(n, 40) };
	l.sets_[6000] = { std::vector<uint8_t>(n, 70), std::vector<uint8_t>(n, 64), std::vector<uint8_t>(n, 80) };
	DebayerParams::LscLookupTable lut;
	lut.fill(0xff);
	l.interpolate(std::atoi(argv[1]), lut);
	const unsigned int e = (n - 1) * DebayerParams::kLscValuesPerCell;
	std::printf("%d %d %d %d %d %d %d %d\n", lut[0], lut[1], lut[2], lut[3], lut[e], lut[e + 1], lut[e + 2], lut[e + 3]);
}
EOF
# the interpolated table for a colour temperature, as "LABEL|CT|WANT" (a stub that prints "absent" where there is no
# lsc.cpp); then both shaders must carry the correction (APPLY_LSC and the lsc_tex sampler)
check_lsc() {
	a=$S/src/ipa/simple/algorithms/lsc.cpp
	if [ ! -e "$a" ]; then
		printf '#!/bin/sh\necho absent\n' > "$W/lsc"; chmod +x "$W/lsc"
	else
		awk '/^void Lsc::interpolate/ { f = 1 } f { print } f && /^}/ { exit }' "$a" > "$W/snippet.inc"
		grep -q 'Lsc::interpolate' "$W/snippet.inc" || { echo "FAIL: no Lsc::interpolate() found in $a"; exit 1; }
		"$CXX" -std=c++17 -w -I"$W" -o "$W/lsc" "$W/lsc.cpp" ||
			{ echo "FAIL: the harness does not compile from $a"; exit 1; }
	fi
	n=0
	while IFS='|' read -r l s want; do
		got=$("$W/lsc" $s)
		[ "$got" = "$want" ] && echo "  ok: $l" || { echo "  FAIL: $l: got '$got', want '$want'"; n=$((n + 1)); }
	done <<'EOF'
exactly the first set's temperature|3000|100 64 40 0 100 64 40 0
exactly the second set's temperature|6000|70 64 80 0 70 64 80 0
halfway between the sets|4500|85 64 60 0 85 64 60 0
a quarter of the way (92.5 rounds up)|3750|93 64 50 0 93 64 50 0
below the first set: its table|2000|100 64 40 0 100 64 40 0
above the last set: its table|9000|70 64 80 0 70 64 80 0
EOF
	for s in bayer_1x_packed bayer_unpacked; do
		f=$S/src/libcamera/shaders/$s.frag
		if grep -q 'APPLY_LSC' "$f" && grep -q 'lsc_tex' "$f"; then echo "  ok: $s.frag applies the shading tables"
		else echo "  FAIL: $s.frag does not apply shading tables"; n=$((n + 1)); fi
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
cat > "$W/mock/libcamera/base/span.h" <<'EOF'
#pragma once
#include <span>
namespace libcamera { template<typename T> using Span = std::span<T>; }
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

# agc dark: Agc::updateExposure() as it is, with the constants of agc.cpp; it is fed a target and a run of frames
# ("MSV:MEAN:EXP" is one frame of that mean sample value and mean above black, taken at exposure EXP at unity gain) and
# prints the exposure asked for after the last one
cat > "$W/agc_dark.cpp" <<'EOH'
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
struct Null { template<class T> Null &operator<<(const T &) { return *this; } };
#define LOG(category, level) Null()
struct IPAContext {
	struct {
		struct {
			int32_t exposureMin, exposureMax;
			double againMin, againMax, again10, againMinStep;
		} agc;
	} configuration;
	struct { struct { int32_t exposure; double again; bool valid; double digitalGain = 1.0; } agc; } activeState;
};
struct IPAFrameContext { struct { int32_t exposure; double gain; } sensor; };
#include "consts.inc"
struct Agc {
	double exposureOptimal_, meanOptimal_, maxDigitalGain_ = 4.0;
	void updateExposure(IPAContext &context, IPAFrameContext &frameContext, double exposureMSV, double mean);
};
#include "update.inc"
int main(int argc, char **argv)
{
	Agc agc;
	agc.exposureOptimal_ = std::atof(argv[1]);
	agc.meanOptimal_ = std::max((agc.exposureOptimal_ - 0.5) / 5, 0.05);
	IPAContext context{ { { 4, 3000, 1.0, 16.0, 1.0, 0.06 } }, {} };
	int32_t asked = 0;
	for (int i = 2; i < argc; i++) {
		double msv, mean; int exp;
		std::sscanf(argv[i], "%lf:%lf:%d", &msv, &mean, &exp);
		if (i == 2)
			context.activeState.agc = { exp, 1.0, true, 1.0 };
		IPAFrameContext fc{ { exp, 1.0 } };
		agc.updateExposure(context, fc, msv, mean);
		asked = fc.sensor.exposure;
	}
	std::printf("%d\n", asked);
}
EOH
# the runs of frames, as "LABEL|TARGET FRAMES|WANT"
check_agc_dark() {
	a=$S/src/ipa/simple/algorithms/agc.cpp
	awk '/^void Agc::updateExposure\(/ { f = 1 } f { print } f && /^}/ { exit }' "$a" > "$W/update.inc"
	grep -q '^}' "$W/update.inc" || { echo "FAIL: no Agc::updateExposure() found in $a"; exit 1; }
	grep '^static constexpr' "$a" > "$W/consts.inc"
	"$CXX" -std=c++17 -w -I"$W" -o "$W/agc_dark" "$W/agc_dark.cpp" ||
		{ echo "FAIL: the harness does not compile from $a"; exit 1; }
	n=0
	while IFS='|' read -r l s want; do
		got=$("$W/agc_dark" $s)
		[ "$got" = "$want" ] && echo "  ok: $l" || { echo "  FAIL: $l: got '$got', want '$want'"; n=$((n + 1)); }
	done <<'EOC'
target 1.1: an all-dark frame asks for 8x the exposure|1.1 1:0.008:100|800
target 1.3: an all-dark frame asks for 8x the exposure|1.3 1:0.008:100|800
target 1.1: the jump is asked for again until the sensor delivers it|1.1 1:0.008:100 1:0.008:100|800
target 1.1: delivered, a frame at the floor at 62% of the target's mean jumps again|1.1 1:0.008:100 1:0.075:800|1280
target 1.3: delivered, a frame at the floor at 62% of the target's mean jumps again|1.3 1:0.008:100 1:0.1:800|1280
target 1.1: a frame at the target changes nothing|1.1 1.1:0.137:800|800
target 1.1: above the floor a low mean (a few highlights) is left to the MSV|1.1 1.2:0.05:800|800
target 2: an all-dark frame jumps as before|2 1:0.008:100|800
EOC
	return $n
}

# tuning files: the three tuning files in the tree $1 (default $S), against that tree's soft ISP
check_tuning() {
	n=0 d=${1:-$S}/src/ipa/simple/data a=${1:-$S}/src/ipa/simple/algorithms
	for f in imx371 imx376 imx519; do
		y=$d/$f.yaml
		[ -f "$y" ] || { echo "  FAIL: no $f.yaml"; n=$((n + 1)); continue; }
		grep -q "'$f.yaml'" "$d/meson.build" || { echo "  FAIL: $f.yaml is not installed"; n=$((n + 1)); }
		for algo in $(sed -n 's/^  - \([A-Za-z]*\):.*/\1/p' "$y"); do
			src=$(grep -l "REGISTER_IPA_ALGORITHM([A-Za-z]*, \"$algo\")" "$a"/*.cpp)
			[ -n "$src" ] || { echo "  FAIL: $f.yaml: the soft ISP has no $algo"; n=$((n + 1)); continue; }
			for k in $(awk -v A="$algo" '/^  - / { on = ($0 ~ "^  - " A ":") }
			    on && /^      [A-Za-z]+:/ { sub(/^ +/, ""); sub(/:.*/, ""); print }' "$y"); do
				grep -q "tuningData\[\"$k\"\]" $src ||
					{ echo "  FAIL: $f.yaml: $algo does not read $k"; n=$((n + 1)); }
			done
		done
		g=$(awk '/^          [rgb]: \[/ { on = 1; c = 0; next } on && /\]/ { print c; on = 0; next }
		    on { c += gsub(/[0-9]+/, "&") }' "$y")
		[ -n "$g" ] && [ $(($(echo "$g" | wc -l) % 3)) = 0 ] && ! echo "$g" | grep -qv '^289$' ||
			{ echo "  FAIL: $f.yaml: the lens shading grids are not 17x17 per channel"; n=$((n + 1)); }
		awk '/^  - Agc:/ { on = 1; next } /^  - / { on = 0 } on && /^      target:/ { t = $2 }
		    END { exit !(t >= 1 && t <= 5) }' "$y" || { echo "  FAIL: $f.yaml: no exposure target in [1, 5]"; n=$((n + 1)); }
	done
	return $n
}

# low bits: the packed raw shader's rawpx() and rawpair() compiled as C++ over a texture of two rows of 16 packed
# pixels (RAW10P: 4 high bytes and one byte of low bits per 4 pixels, RAW12P: 2 and 1 per 2) whose values cover every
# combination of low bits; prints the pixels rawpx() and rawpair() read wrong as "RAWPX RAWPAIR" ("absent" for none)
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
static vec2 operator/(vec2 a, vec2 b) { return { a.x / b.x, a.y / b.y }; }
static vec2 operator/(vec2 a, double b) { return { a.x / b, a.y / b }; }
struct vec4 { float r; };
struct sampler2D {};
static double mod(double a, double b) { return a - b * std::floor(a / b); }
static const int kWidth = 16, kRows = 2, kStride = kWidth / kGroup * (kGroup + 1);
static std::vector<unsigned char> tex(kStride * kRows);
static sampler2D tex_y;
static vec2 tex_step(1.0 / (kStride - 1), 1.0 / (kRows - 1));
/* nearest sampling of a GL_LUMINANCE texture as wide as the stride */
static vec4 texture2D(sampler2D, vec2 c)
{
	return { tex[static_cast<int>(std::floor(c.y * kRows)) * kStride + static_cast<int>(std::floor(c.x * kStride))] /
		 255.0f };
}
#include "rawpx.inc"
#ifndef NO_RAWPAIR
#include "rawpair.inc"
#endif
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
	int px = 0, pair = 0;
	for (int y = 0; y < kRows; y++) {
		for (int x = 0; x < kWidth; x++) {
			if (std::fabs(rawpx(vec2(x, y)) * scale - v[y][x]) > 0.05)
				px++;
#ifndef NO_RAWPAIR
			if (x % 2 == 0) {
				vec2 r = rawpair(vec2(x, y));
				pair += (std::fabs(r.x * scale - v[y][x]) > 0.05) + (std::fabs(r.y * scale - v[y][x + 1]) > 0.05);
			}
#endif
		}
	}
#ifndef NO_RAWPAIR
	std::printf("%d %d\n", px, pair);
#else
	std::printf("%d absent\n", px);
#endif
}
EOH
# both formats must read every pixel whole through rawpx() and rawpair(); the full resolution path must fetch its
# pixels through rawpx(), the 2x2 binning path its quads through rawpair()
check_lowbits() {
	sh=$S/src/libcamera/shaders/bayer_1x_packed.frag n=0
	awk '/^float rawpx\(/ { f = 1 } f { print } f && /^}/ { exit }' "$sh" > "$W/rawpx.inc"
	grep -q '^}' "$W/rawpx.inc" || { echo "FAIL: no rawpx() found in $sh"; exit 1; }
	awk '/^vec2 rawpair\(/ { f = 1 } f { print } f && /^}/ { exit }' "$sh" > "$W/rawpair.inc"
	for m in RAW10P RAW12P; do
		np=; [ -s "$W/rawpair.inc" ] || np=-DNO_RAWPAIR
		"$CXX" -std=c++17 -w -I"$W" -D$m $np -o "$W/lowbits" "$W/lowbits.cpp" ||
			{ echo "FAIL: the harness does not compile from $sh"; exit 1; }
		got=$("$W/lowbits")
		[ "${got% *}" = 0 ] && echo "  ok: $m: rawpx() reads all bits of the 32 pixels" ||
			{ echo "  FAIL: $m: rawpx() reads ${got% *} of the 32 pixels wrong"; n=$((n + 1)); }
		case ${got#* } in
		0) echo "  ok: $m: rawpair() reads all bits of the 32 pixels";;
		absent) echo "  FAIL: $m: no rawpair()"; n=$((n + 1));;
		*) echo "  FAIL: $m: rawpair() reads ${got#* } of the 32 pixels wrong"; n=$((n + 1));;
		esac
	done
	grep -q '^[[:space:]]*#define fetch(x, y) rawpx(' "$sh" && echo "  ok: the full resolution path fetches through rawpx()" ||
		{ echo "  FAIL: the full resolution path does not fetch through rawpx()"; n=$((n + 1)); }
	awk '/^vec3 quad\(/ { f = 1 } f { print } f && /^}/ { exit }' "$sh" | grep -q 'rawpair(' &&
		echo "  ok: the binning path reads its quads through rawpair()" ||
		{ echo "  FAIL: the binning path does not read its quads through rawpair()"; n=$((n + 1)); }
	return $n
}

# digital gain: agc.cpp as in agc target, with a tuning of TARGET and MAX ("-" for none); after init() the sensor is at
# its longest exposure and highest analogue gain with the ISP's digital gain at DIGITAL, updateExposure() is fed frames
# "MSV:MEAN", and the harness prints the digital gain after the last one, or the status of a rejected tuning
cat > "$W/agc_dgain.cpp" <<'EOF'
#include <algorithm>
#include <cerrno>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
struct Null { template<class T> Null &operator<<(const T &) { return *this; } };
#define LOG(category, level) Null()
struct Node {
	const char *v = nullptr;
	template<class T> T get(T def) const { return v ? static_cast<T>(std::atof(v)) : def; }
};
struct ValueNode {
	const char *target, *maxDigitalGain;
	Node operator[](const std::string &k) const
	{
		Node n;
		n.v = k == "target" ? target : k == "maxDigitalGain" ? maxDigitalGain : nullptr;
		return n;
	}
};
struct IPAContext {
	struct {
		struct {
			double againMin = 1, again10 = 1, againMax = 16, againMinStep = 0.06;
			int32_t exposureMin = 4, exposureMax = 3000;
		} agc;
	} configuration;
	struct { struct { int32_t exposure; double again, digitalGain; bool valid; } agc; } activeState;
};
struct IPAFrameContext { struct { int32_t exposure; double gain; } sensor; };
namespace ipa::soft::algorithms {
struct Agc {
	Agc();
	int init(IPAContext &context, const ValueNode &tuningData);
	void updateExposure(IPAContext &context, IPAFrameContext &frameContext, double exposureMSV, double mean);
	double exposureOptimal_ = 0, meanOptimal_ = 0, maxDigitalGain_ = 0;
};
#include "snippet.inc"
}
static const char *opt(const char *a) { return std::strcmp(a, "-") ? a : nullptr; }
int main(int argc, char **argv)
{
	IPAContext ctx;
	ipa::soft::algorithms::Agc a;
	int rc = a.init(ctx, ValueNode{ opt(argv[1]), opt(argv[2]) });
	if (rc) { std::printf("%d\n", rc); return 0; }
	ctx.activeState.agc = { 3000, 16.0, std::atof(argv[3]), true };
	for (int i = 4; i < argc; i++) {
		double msv, mean;
		std::sscanf(argv[i], "%lf:%lf", &msv, &mean);
		IPAFrameContext fc{ { 3000, 16.0 } };
		a.updateExposure(ctx, fc, msv, mean);
	}
	std::printf("%.1f\n", ctx.activeState.agc.digitalGain);
}
EOF
# the tunings and frames, as "LABEL|TARGET MAX DIGITAL FRAMES|WANT"; then the imx371 and imx376 files must set 16
check_digital_gain() {
	a=$S/src/ipa/simple/algorithms/agc.cpp d=$S/src/ipa/simple/data
	awk '/^static constexpr unsigned int kExposureBinsCount/ { f = 1 } /^void Agc::process\(/ { exit } f { print }' "$a" \
		> "$W/snippet.inc"
	grep -q 'Agc::init(' "$W/snippet.inc" || { echo "FAIL: no Agc::init() found in $a"; exit 1; }
	"$CXX" -std=c++17 -w -I"$W" -o "$W/agc_dgain" "$W/agc_dgain.cpp" ||
		{ echo "FAIL: the harness does not compile from $a"; exit 1; }
	n=0
	while IFS='|' read -r l s want; do
		got=$("$W/agc_dgain" $s)
		[ "$got" = "$want" ] && echo "  ok: $l" || { echo "  FAIL: $l: got '$got', want '$want'"; n=$((n + 1)); }
	done <<'EOC'
maxDigitalGain 16: all-dark frames jump the digital gain to 16|1.1 16 1 1:0.008 1:0.008 1:0.008|16.0
no maxDigitalGain: the same frames stop at 4, as before|1.1 - 1 1:0.008 1:0.008 1:0.008|4.0
maxDigitalGain 16: dim frames step the digital gain on past 4|1.1 16 4 0.75:0.1 0.75:0.1 0.75:0.1 0.75:0.1 0.75:0.1|4.3
no maxDigitalGain: the same frames leave it at 4|1.1 - 4 0.75:0.1 0.75:0.1 0.75:0.1 0.75:0.1 0.75:0.1|4.0
maxDigitalGain 1: the ISP adds no digital gain|1.1 1 1 1:0.008 1:0.008|1.0
maxDigitalGain 0.5 is rejected|1.1 0.5 1 1:0.008|-22
EOC
	for f in imx371 imx376; do
		awk '/^  - Agc:/ { on = 1; next } /^  - / { on = 0 } on && /^      maxDigitalGain:/ { m = $2 }
		    END { exit m != 16 }' "$d/$f.yaml" 2>/dev/null && echo "  ok: $f.yaml sets maxDigitalGain 16" ||
			{ echo "  FAIL: $f.yaml does not set maxDigitalGain 16"; n=$((n + 1)); }
	done
	return $n
}

# the tree -----------------------------------------------------------------------------------------------------------
S=$W/libcamera-0.7.2
mkdir "$S" && tar -C "$S" --strip-components=1 -xzf "$C/libcamera_0.7.2.orig.tar.gz" &&
	tar -C "$S" -xJf "$C/libcamera_0.7.2-1.debian.tar.xz" || { echo "FAIL: cannot unpack the source"; exit 1; }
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

# the series one patch at a time; the first OnePlus 6T patch finds the image's libcamera (+surya20, +surya21)
while read -r PATCH <&3; do
	NUM=
	case $PATCH in fajita-*) NUM=${PATCH#fajita-}; NUM=${NUM%%-*};; esac
	if [ -n "$NUM" ]; then
		for STEP in $STEPS; do
			[ "${STEP%%:*}" = "$NUM" ] && before "$STEP"
		done
		[ "$NUM" = 0001 ] && cp -a "$S" "$W/surya"
	fi
	(cd "$S" && patch -s -N -p1 --no-backup-if-mismatch < "$P/$PATCH") || { echo "  FAIL: $PATCH does not apply"; exit 1; }
done 3< "$P/series"
echo "  ok: the series applies to Debian's 0.7.2-1, one patch at a time"

# the whole series: every check passes
for st in $STEPS; do
	fn=${st#*:} fn=${fn%%:*}
	"$fn" || FAILS=$((FAILS + $?))
done

# tuning files, second half: the image's libcamera (+surya20 with +surya21, copied before 0001) with the finished tree's
# files copied in must still fail the check, for what only the 6T patches add: Lsc, the target, contrast and saturation
cp "$S"/src/ipa/simple/data/imx3*.yaml "$S"/src/ipa/simple/data/imx519.yaml "$S"/src/ipa/simple/data/meson.build \
	"$W/surya/src/ipa/simple/data/"
check_tuning "$W/surya" > "$W/surya.out"
missing=$(sed -n 's/.*: \([A-Za-z]* does not read [a-z]*\|the soft ISP has no [A-Za-z]*\)$/\1/p' "$W/surya.out" |
	sort -u | paste -sd, - | sed 's/,/, /g')
grep -q FAIL "$W/surya.out" && echo "  ok: on +surya20 with +surya21 the files need what only the 6T patches add: $missing" ||
	{ echo "  FAIL: +surya20 with +surya21 reads the files as well"; FAILS=$((FAILS + 1)); }
[ $FAILS = 0 ] && echo "all ok" || { echo "$FAILS failed"; exit 1; }
