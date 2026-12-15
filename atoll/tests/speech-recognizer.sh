#!/bin/sh
# speech-recognizer.sh [SERVICE CLI [DIR]]: atoll-speech, the session D-Bus service org.atollos.Speech.Recognizer, with
# its test recogniser (ATOLL_SPEECH_TEST=1: no model, no library, no network), on a session bus of its own
# (dbus-run-session).
#
#   SERVICE, CLI  the built atoll-speech and atoll-speech-recognize (build/speech/ next to tests/ by default)
#   DIR           where org.atollos.Speech.Recognizer.service is (next to CLI by default; the unpacked package's
#                 usr/share/dbus-1/services)
#
# Checked: the Models property lists the test model and the models found through $ATOLL_SPEECH_MODEL_PATH and
# $XDG_DATA_DIRS; two tone bursts with silence between them give two final results, --once only the first; interim
# results; a WAV file, raw samples and standard input; an unknown model and a language no model has are D-Bus errors,
# silence is "no-speech"; a caller that closes its results early leaves the service alive and working; the service
# ends by itself when idle; the D-Bus service file names the service and its systemd unit (none with
# ATOLL_SPEECH_UNIT=none, for a build without one). Needs python3 (the audio),
# dbus-run-session and gdbus.
set -eu

abs() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }

here=$(cd "$(dirname "$0")" && pwd)
service=$(abs "${1:-$here/../build/speech/atoll-speech}")
cli=$(abs "${2:-$here/../build/speech/atoll-speech-recognize}")
files=$(cd "${3:-$(dirname "$cli")}" && pwd)

if [ -z "${ATOLL_SPEECH_TEST_BUS:-}" ]; then
	for c in dbus-run-session python3 gdbus; do
		command -v "$c" >/dev/null || { echo "speech-recognizer.sh: needs $c" >&2; exit 2; }
	done
	exec env ATOLL_SPEECH_TEST_BUS=1 dbus-run-session -- sh "$0" "$service" "$cli" "$files"
fi

FAILS=0
ok() { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }

t=$(mktemp -d)
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; rm -rf "${t:?}"' EXIT

# 300 Hz and 700 Hz bursts (not a plain 440 Hz) with silence around and between them
python3 - "$t" <<'EOF'
import math, struct, sys, wave
R = 16000
def tone(f, s): return [int(12000 * math.sin(2 * math.pi * f * i / R)) for i in range(int(s * R))]
def quiet(s): return [0] * int(s * R)
def raw(name, samples): open(sys.argv[1] + "/" + name, "wb").write(struct.pack("<%dh" % len(samples), *samples))
def wav(name, samples, rate):
    w = wave.open(sys.argv[1] + "/" + name, "wb")
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
    w.writeframes(struct.pack("<%dh" % len(samples), *samples)); w.close()
two = quiet(.5) + tone(300, 1) + quiet(1.5) + tone(700, 1) + quiet(1.5)
raw("two.raw", two)
wav("two.wav", two, R)
wav("wrong-rate.wav", two, 44100)
raw("silence.raw", quiet(2))
EOF

mkdir -p "$t/mp/test-de" "$t/share/atoll-speech/models/test-en"
: > "$t/mp/test-de/test.model"
: > "$t/share/atoll-speech/models/test-en/test.model"
# a Vosk model whose library is nowhere: not offered, and the log names the package that has it. Only on a host
# without libvosk.so anywhere the service looks (CI's), where the model cannot be loaded either way.
vosk_missing=
if ! ls /usr/lib/vibeos-dictate/libvosk.so /usr/lib/*/atoll-speech/libvosk.so /usr/local/lib*/atoll-speech/libvosk.so \
	/usr/local/lib/*/atoll-speech/libvosk.so >/dev/null 2>&1 &&
	! /sbin/ldconfig -p 2>/dev/null | grep -q 'libvosk\.so '; then
	vosk_missing=1
	mkdir -p "$t/mp/vosk-small-fr/am" "$t/mp/vosk-small-fr/conf"
	: > "$t/mp/vosk-small-fr/am/final.mdl"
	: > "$t/mp/vosk-small-fr/conf/model.conf"
fi

bus_name=org.atollos.Speech.Recognizer
dbus_call() { gdbus call --session --dest "$1" --object-path "$2" --method "$3" "${@:4}"; }

# start ENV=VALUE...: the service in the background, until it has its name
start() {
	env ATOLL_SPEECH_TEST=1 "$@" "$service" >"$t/service.log" 2>&1 &
	pid=$!
	i=0
	until gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
		--method org.freedesktop.DBus.NameHasOwner $bus_name 2>/dev/null | grep -q true; do
		i=$((i + 1))
		if [ "$i" -ge 100 ] || ! kill -0 "$pid" 2>/dev/null; then
			fail "the service did not get its name on the bus"
			cat "$t/service.log"
			pid=
			exit 1
		fi
		sleep 0.1
	done
}

props() {
	gdbus call --session --dest $bus_name --object-path /org/atollos/Speech/Recognizer \
		--method org.freedesktop.DBus.Properties.Get org.atollos.Speech.Recognizer "$1"
}

echo "the D-Bus service file"
sf=$files/$bus_name.service
if [ "${ATOLL_SPEECH_UNIT:-}" = none ]; then
	# a build without the user unit (-Dsystemd_user_unit=false, the Flatpak's): the file must not name one
	if grep -qx "Name=$bus_name" "$sf" && grep -q '^Exec=/.*atoll-speech$' "$sf" && ! grep -q '^SystemdService=' "$sf"
	then
		ok "$bus_name.service names the service and its Exec=, and no systemd unit"
	else
		fail "$sf lacks Name= or Exec=, or names a systemd unit this build does not have"
	fi
elif grep -qx "Name=$bus_name" "$sf" && grep -q '^Exec=/.*atoll-speech$' "$sf" &&
	grep -qx 'SystemdService=atoll-speech.service' "$sf"; then
	ok "$bus_name.service names the service, its Exec= and its systemd unit"
else
	fail "$sf lacks Name=, Exec= or SystemdService="
fi

echo "the service"
start ATOLL_SPEECH_IDLE_SECONDS=300 ATOLL_SPEECH_MODEL_PATH="$t/mp" XDG_DATA_DIRS="$t/share"
models=$(props Models)
case $models in
*"'test', uint64 1, ['de', 'en']"*) ok "Models lists the test model, features INTERIM, languages de and en" ;;
*) fail "Models has no test model: $models" ;;
esac
if echo "$models" | grep -Eq "'test-de', (uint64 )?1, \['de'\]"; then ok "Models lists a model found through \$ATOLL_SPEECH_MODEL_PATH"; else fail "no test-de from ATOLL_SPEECH_MODEL_PATH: $models"; fi
if echo "$models" | grep -Eq "'test-en', (uint64 )?1, \['en'\]"; then ok "Models lists a model found through \$XDG_DATA_DIRS (atoll-speech/models)"; else fail "no test-en from XDG_DATA_DIRS: $models"; fi
if [ -n "$vosk_missing" ]; then
	case $models in
	*vosk-small-fr*) fail "Models lists vosk-small-fr although libvosk.so is missing: $models" ;;
	*) ok "Models leaves out vosk-small-fr, whose library is missing" ;;
	esac
	if grep -q "vosk-small-fr: not offered, Vosk's library is missing (package atoll-speech-vosk)" "$t/service.log"; then
		ok "the log names atoll-speech-vosk for the left-out model"
	else
		fail "the log does not name atoll-speech-vosk: $(cat "$t/service.log")"
	fi
else
	echo "  skip: libvosk.so is installed here, so no model can lack it"
fi
case $(props Name) in
*"'"*"'"*) ok "Name is set" ;;
*) fail "Name is empty" ;;
esac

out=$("$cli" --lang de "$t/two.raw" 2>"$t/err") || fail "the client failed on two.raw: $(cat "$t/err")"
if [ "$out" = "wort 1
wort 2" ]; then ok "two bursts give two final results (raw samples)"; else fail "two.raw gave: $out"; fi

out=$("$cli" --lang en "$t/two.wav" 2>"$t/err") || fail "the client failed on two.wav: $(cat "$t/err")"
if [ "$out" = "wort 1
wort 2" ]; then ok "the same from a WAV file"; else fail "two.wav gave: $out"; fi

out=$("$cli" --model test-de - <"$t/two.raw" 2>"$t/err") || fail "the client failed on stdin: $(cat "$t/err")"
if [ "$out" = "wort 1
wort 2" ]; then ok "the same from standard input, with a model chosen by its identifier"; else fail "stdin gave: $out"; fi

out=$("$cli" --once "$t/two.raw" 2>"$t/err") || fail "the client failed with --once: $(cat "$t/err")"
if [ "$out" = "wort 1" ]; then ok "--once stops after the first final result"; else fail "--once gave: $out"; fi

"$cli" --interim "$t/two.raw" >/dev/null 2>"$t/err" || true
if grep -q 'eins…' "$t/err"; then ok "--interim shows the interim results"; else fail "no interim result: $(cat "$t/err")"; fi
"$cli" "$t/two.raw" >/dev/null 2>"$t/err" || true
if ! grep -q 'eins…' "$t/err"; then ok "no interim results without --interim"; else fail "interim results although not asked for"; fi

rc=0
"$cli" --model nope "$t/two.raw" >/dev/null 2>"$t/err" || rc=$?
if [ "$rc" = 1 ] && grep -q 'org.atollos.Speech.Recognizer.Error.UnknownModel' "$t/err"; then
	ok "an unknown model is a D-Bus error of the call"
else
	fail "unknown model: exit $rc, $(cat "$t/err")"
fi

rc=0
"$cli" --lang fr "$t/two.raw" >/dev/null 2>"$t/err" || rc=$?
if [ "$rc" = 1 ] && grep -q 'org.atollos.Speech.Recognizer.Error.LanguageNotSupported' "$t/err"; then
	ok "a language no model has is a D-Bus error of the call"
else
	fail "unsupported language: exit $rc, $(cat "$t/err")"
fi

rc=0
out=$("$cli" "$t/silence.raw" 2>"$t/err") || rc=$?
if [ "$rc" = 1 ] && [ -z "$out" ] && grep -q 'no-speech' "$t/err"; then
	ok "silence ends with the error no-speech"
else
	fail "silence: exit $rc, out '$out', $(cat "$t/err")"
fi

rc=0
"$cli" "$t/wrong-rate.wav" >/dev/null 2>"$t/err" || rc=$?
if [ "$rc" = 2 ]; then ok "the client refuses a WAV file that is not 16 kHz"; else fail "44.1 kHz WAV: exit $rc"; fi

# the caller closes its results after the first line while the audio goes on
{ head -c 80000 "$t/two.raw"; sleep 2; } | "$cli" --abort-after 1 - >/dev/null 2>"$t/err" || true
sleep 0.5
if kill -0 "$pid" 2>/dev/null; then ok "the service is alive after an abort"; else fail "the service died on an abort"; fi
out=$("$cli" --lang de "$t/two.raw" 2>/dev/null) || true
if [ "$out" = "wort 1
wort 2" ]; then ok "and recognises again"; else fail "after the abort: $out"; fi

kill "$pid"
wait "$pid" 2>/dev/null || true
pid=

echo "idle exit"
start ATOLL_SPEECH_IDLE_SECONDS=2
"$cli" --lang de "$t/two.raw" >/dev/null 2>&1 || fail "no recognition on the idle instance"
i=0
while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 100 ]; do
	i=$((i + 1))
	sleep 0.1
done
if kill -0 "$pid" 2>/dev/null; then
	fail "the service still runs 10 s after its last recognition with an idle time of 2 s"
else
	rc=0
	wait "$pid" || rc=$?
	if [ "$rc" = 0 ]; then ok "the service ends by itself when idle (status 0)"; else fail "the idle exit's status is $rc"; fi
fi
pid=

# the image: fetch.sh's package loop carries atoll-speech, and check-image.sh really checks it (rules runs this, so the
# package build fails on a tree that drops either)
if awk '/^for p in atoll-apps/,/; do$/' "$here/../image/fetch.sh" | grep -qw atoll-speech; then
	ok "fetch.sh's package loop carries atoll-speech onto the image"
else
	fail "fetch.sh's package loop does not carry atoll-speech"
fi
if grep -qF 'dpkg --verify atoll-speech' "$here/../image/check-image.sh"; then ok "check-image.sh really checks atoll-speech"; else fail "check-image.sh does not check atoll-speech"; fi

if [ "$FAILS" -gt 0 ]; then
	echo "speech-recognizer.sh: $FAILS failed" >&2
	exit 1
fi
echo "speech-recognizer.sh: all passed"
