#!/bin/sh
# speech-models.sh DEBDIR [SERVICE CLI]: the debs atoll/speech-models/build.sh makes (atoll-speech-moonshine,
# atoll-speech-vosk and atoll-speech-model-en, -de, -es, -fr, -it, -ru), for the architecture of this machine
# (amd64 or arm64), and atoll-speech recognising speech with them.
#
#   DEBDIR        where the debs are
#   SERVICE, CLI  the built atoll-speech and atoll-speech-recognize; by default atoll/speech is built with meson in a
#                 temporary directory (needs meson, a C compiler, libglib2.0-dev, libjson-glib-dev)
#
# Checked: each deb's name, architecture, Depends, Enhances, maintainer and files (the libraries in
# /usr/lib/<multiarch>/atoll-speech, a model in /usr/share/atoll-speech/models/<directory> with the files
# atoll-speech needs, the copyright and changelog); nothing in VibeOS's directories. Then, with the debs unpacked into a
# temporary root, a REAL recognition on a session bus of its own (dbus-run-session): espeak-ng speaks a sentence, it is
# resampled to 16 kHz mono 16-bit, and atoll-speech-recognize has atoll-speech turn it back into text, with Moonshine
# (en, de) and Vosk (fr). The text must hold one of the sentence's expected words. Without the libraries or without
# the models the same call must fail. Needs dpkg-deb, espeak-ng, sox or ffmpeg, dbus-run-session and gdbus.
#
# Which words: each sentence below was spoken by espeak-ng in two voices at two speeds (en-us and en-gb, de and de+f3,
# at 140 and 160 words a minute) or, for French, in one voice at two speeds, and recognised from these debs on amd64.
# "appointment" and "tomorrow" came out right in all four English runs, "termin" and "morgen" in all four German runs,
# "bonjour" and "demain" in both French runs. Other words of the sentences failed in at least one run ("mother" came
# out as "murder", "nice" as "iced"): the tiny models are not good enough to expect more. Measure before adding a word.
set -eu

abs() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }

here=$(cd "$(dirname "$0")" && pwd)
debdir=$(cd "${1:?usage: speech-models.sh DEBDIR [SERVICE CLI]}" && pwd)
service=
cli=
if [ $# -ge 3 ]; then
	service=$(abs "$2")
	cli=$(abs "$3")
fi

if [ -z "${ATOLL_SPEECH_MODELS_TEST_BUS:-}" ]; then
	for c in dpkg-deb dbus-run-session gdbus espeak-ng; do
		command -v "$c" >/dev/null || { echo "speech-models.sh: needs $c" >&2; exit 2; }
	done
	command -v sox >/dev/null || command -v ffmpeg >/dev/null || { echo "speech-models.sh: needs sox or ffmpeg" >&2; exit 2; }
	if [ -z "$service" ]; then
		for c in meson cc; do
			command -v "$c" >/dev/null || { echo "speech-models.sh: needs $c (or SERVICE and CLI)" >&2; exit 2; }
		done
	fi
	exec env ATOLL_SPEECH_MODELS_TEST_BUS=1 dbus-run-session -- sh "$0" "$debdir" ${service:+"$service" "$cli"}
fi

FAILS=0
ok() { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }

t=$(mktemp -d)
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; rm -rf "${t:?}"' EXIT

arch=$(dpkg --print-architecture)
case $arch in
amd64) multiarch=x86_64-linux-gnu ;;
arm64) multiarch=aarch64-linux-gnu ;;
*) echo "speech-models.sh: no packages for $arch" >&2; exit 2 ;;
esac
libdir=usr/lib/$multiarch/atoll-speech
modeldir=usr/share/atoll-speech/models
maintainer="Pascal Garber <pascal@artandcode.studio>"

# deb NAME: the deb of that package for this machine, or nothing
deb() {
	for f in "$debdir/$1"_*_"$arch.deb" "$debdir/$1"_*_all.deb; do
		[ -f "$f" ] && { echo "$f"; return; }
	done
	return 0
}
field() { dpkg-deb -f "$1" "$2"; }
files() { dpkg-deb -c "$1" | awk '{ print $6 }'; }

# check_deb NAME ARCHITECTURE DEPENDS_REGEX: the deb's control and its docs; the path of the deb in $d
check_deb() {
	d=$(deb "$1")
	if [ -z "$d" ]; then
		fail "no $1 deb for $arch in $debdir"
		return 1
	fi
	if [ "$(field "$d" Package)" = "$1" ] && [ "$(field "$d" Architecture)" = "$2" ]; then
		ok "$1 is a $2 package"
	else
		fail "$1: Package/Architecture are $(field "$d" Package)/$(field "$d" Architecture)"
	fi
	case $(field "$d" Version) in
	*-0+atoll[0-9]*) ok "$1's version ends in -0+atoll<N>: $(field "$d" Version)" ;;
	*) fail "$1's version is $(field "$d" Version)" ;;
	esac
	if [ "$(field "$d" Maintainer)" = "$maintainer" ]; then ok "$1's maintainer is Pascal Garber"; else fail "$1's maintainer is $(field "$d" Maintainer)"; fi
	if field "$d" Depends | grep -Eq "$3"; then ok "$1 Depends: $(field "$d" Depends)"; else fail "$1 Depends: $(field "$d" Depends), expected $3"; fi
	if [ "$(field "$d" Enhances)" = atoll-speech ]; then ok "$1 Enhances atoll-speech"; else fail "$1 Enhances: $(field "$d" Enhances)"; fi
	files "$d" > "$t/files"
	for f in "./usr/share/doc/$1/copyright" "./usr/share/doc/$1/changelog.Debian.gz"; do
		if grep -qx "$f" "$t/files"; then ok "$1 has $f"; else fail "$1 lacks $f"; fi
	done
	if grep -q 'vibeos' "$t/files"; then fail "$1 has files in a VibeOS directory"; else ok "$1 has nothing of VibeOS's"; fi
	if grep -v -e '^\./usr/' -e '^\./$' "$t/files" | grep -q .; then fail "$1 has files outside /usr"; fi
}

# has_file DEB PATH
has_file() {
	if files "$1" | grep -qx "./$2"; then ok "$(field "$1" Package) has $2"; else fail "$(field "$1" Package) lacks $2"; fi
}

echo "the recogniser packages"
if check_deb atoll-speech-moonshine "$arch" 'libc6'; then
	has_file "$d" "$libdir/libmoonshine.so"
	has_file "$d" "$libdir/libonnxruntime.so.1"
	has_file "$d" "usr/share/doc/atoll-speech-moonshine/licenses/LICENSE"
fi
if check_deb atoll-speech-vosk "$arch" 'libc6'; then
	has_file "$d" "$libdir/libvosk.so"
	has_file "$d" "usr/share/doc/atoll-speech-vosk/licenses/vosk-COPYING"
fi

echo "the model packages"
for lang in en de es; do
	if check_deb "atoll-speech-model-$lang" all '^atoll-speech-moonshine$'; then
		for f in streaming_config.json tokenizer.bin encoder.ort decoder_kv.ort adapter.ort cross_kv.ort \
			frontend.model.ort frontend.weights.ort; do
			has_file "$d" "$modeldir/tiny-streaming-$lang/$f"
		done
	fi
done
for lang in fr it ru; do
	if check_deb "atoll-speech-model-$lang" all '^atoll-speech-vosk$'; then
		has_file "$d" "$modeldir/vosk-small-$lang/am/final.mdl"
		has_file "$d" "$modeldir/vosk-small-$lang/conf/model.conf"
	fi
done

if [ "$FAILS" -gt 0 ]; then
	echo "speech-models.sh: $FAILS failed (layout)" >&2
	exit 1
fi

echo "recognition"
root=$t/root
mkdir -p "$root"
for name in atoll-speech-moonshine atoll-speech-vosk atoll-speech-model-en atoll-speech-model-de \
	atoll-speech-model-fr; do
	dpkg-deb -x "$(deb "$name")" "$root"
done

if [ -z "$service" ]; then
	meson setup "$t/build" "$here/../speech" >"$t/meson.log" 2>&1 || { cat "$t/meson.log"; exit 1; }
	meson compile -C "$t/build" >>"$t/meson.log" 2>&1 || { cat "$t/meson.log"; exit 1; }
	service=$t/build/atoll-speech
	cli=$t/build/atoll-speech-recognize
fi

# speak VOICE SPEED TEXT FILE: 0.5 s of silence, the sentence as 16 kHz mono S16LE, 2 s of silence
speak() {
	espeak-ng -v "$1" -s "$2" --stdout "$3" >"$t/spoken.wav"
	if command -v sox >/dev/null; then
		sox -v 0.8 "$t/spoken.wav" -r 16000 -c 1 -b 16 -e signed-integer -t raw "$t/spoken.raw"
	else
		ffmpeg -loglevel error -y -i "$t/spoken.wav" -af volume=0.8 -ar 16000 -ac 1 -f s16le "$t/spoken.raw"
	fi
	{ head -c 16000 /dev/zero; cat "$t/spoken.raw"; head -c 64000 /dev/zero; } >"$4"
}

speak de 160 "Ich möchte einen Termin für morgen vereinbaren." "$t/de.raw"
speak en-us 160 "I would like to make an appointment for tomorrow." "$t/en.raw"
speak fr 160 "Bonjour, il fait beau aujourd'hui." "$t/fr.raw"
for l in de en fr; do
	if [ "$(wc -c <"$t/$l.raw")" -gt 100000 ]; then ok "espeak-ng spoke the $l sentence"; else fail "no audio for $l"; fi
done

bus_name=org.atollos.Speech.Recognizer
mkdir -p "$t/empty"

# start ENV=VALUE...: the service in the background (no test recogniser), until it has its name
start() {
	env -u ATOLL_SPEECH_TEST XDG_DATA_HOME="$t/empty" XDG_DATA_DIRS="$t/empty" ATOLL_SPEECH_IDLE_SECONDS=300 "$@" \
		"$service" >"$t/service.log" 2>&1 &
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
stop() {
	kill "$pid" 2>/dev/null || true
	wait "$pid" 2>/dev/null || true
	pid=
}
models() {
	gdbus call --session --dest $bus_name --object-path /org/atollos/Speech/Recognizer \
		--method org.freedesktop.DBus.Properties.Get org.atollos.Speech.Recognizer Models
}

# expect LANG WORD...: the recognised text of $t/LANG.raw holds one of the words, in any case
expect() {
	lang=$1
	shift
	if ! text=$("$cli" --lang "$lang" "$t/$lang.raw" 2>"$t/err"); then
		fail "$lang: the client failed: $(tail -n 3 "$t/err")"
		return
	fi
	lower=$(echo "$text" | tr '[:upper:]' '[:lower:]')
	for w in "$@"; do
		case $lower in
		*"$w"*) ok "$lang: \"$text\" holds \"$w\""; return ;;
		esac
	done
	fail "$lang: \"$text\" holds none of: $*"
}

# refuse WHAT: every language's recognition fails and prints nothing
refuse() {
	for l in de en fr; do
		rc=0
		"$cli" --lang "$l" "$t/$l.raw" >"$t/out" 2>"$t/err" || rc=$?
		if [ "$rc" != 0 ] && [ ! -s "$t/out" ]; then
			ok "$l: $1, no recognition ($(tail -n 1 "$t/err"))"
		else
			fail "$l: recognised although $1: $(cat "$t/out")"
		fi
	done
}

start ATOLL_SPEECH_LIBRARY_PATH="$root/$libdir" ATOLL_SPEECH_MODEL_PATH="$root/$modeldir"
m=$(models)
for id in tiny-streaming-de tiny-streaming-en vosk-small-fr; do
	case $m in
	*"'$id'"*) ok "Models lists $id" ;;
	*) fail "Models lacks $id: $m" ;;
	esac
done
expect de termin morgen
expect en appointment tomorrow
expect fr bonjour demain
stop

echo "without the libraries or the models"
start ATOLL_SPEECH_LIBRARY_PATH="$t/empty" ATOLL_SPEECH_MODEL_PATH="$root/$modeldir"
refuse "the libraries are missing"
stop
start ATOLL_SPEECH_LIBRARY_PATH="$root/$libdir" ATOLL_SPEECH_MODEL_PATH="$t/empty"
refuse "the models are missing"
stop

if [ "$FAILS" -gt 0 ]; then
	echo "speech-models.sh: $FAILS failed" >&2
	exit 1
fi
echo "speech-models.sh: all passed"
