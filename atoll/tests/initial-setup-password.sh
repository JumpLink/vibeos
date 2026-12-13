#!/bin/sh
# initial-setup-password.sh [DIR]: atoll-initial-setup-password (password/), the program the first-start setup's
# password page runs, with stand-ins for pkexec, atoll-set-own-password and atoll-keyring-rekey that write down what
# they get. DIR is the directory with the program (password/ next to tests/ by default). Nothing privileged runs.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
prog=${1:-$here/../password}/atoll-initial-setup-password
FAILS=0
check() { if [ "$2" = yes ]; then echo "  ok: $1"; else echo "  FAIL: $1"; FAILS=$((FAILS + 1)); fi; }
t=$(mktemp -d)
trap 'rm -rf "${t:?}"' EXIT
cat > "$t/pkexec" <<EOS
#!/bin/sh
echo "\$*" > "$t/pkexec.args"
exec "\$@"
EOS
cat > "$t/helper" <<EOS
#!/bin/sh
cat > "$t/helper.in"
[ -z "\${HELPER_STATUS:-}" ] || { echo "a wrong call" >&2; exit \$HELPER_STATUS; }
EOS
cat > "$t/rekey" <<EOS
#!/bin/sh
echo "\$*" > "$t/rekey.args"
cat > "$t/rekey.in"
[ -z "\${REKEY_STATUS:-}" ] || { echo "the login keyring is locked" >&2; exit \$REKEY_STATUS; }
EOS
chmod 755 "$t/pkexec" "$t/helper" "$t/rekey"
export ATOLL_ISP_TEST=1 ATOLL_ISP_PKEXEC=$t/pkexec ATOLL_ISP_HELPER=$t/helper ATOLL_ISP_REKEY=$t/rekey
run() { # INPUT (printf format): the program's status in $st, its stderr in $t/err
	rm -f "$t"/*.in "$t"/*.args
	st=0
	printf "$1" | "$prog" 2> "$t/err" || st=$?
}
is() { [ "$1" = "$2" ] && echo yes || echo no; }
same() { cmp -s "$1" "$2" && echo yes || echo no; }

echo "atoll-initial-setup-password:"
run '2580'
check "a PIN: exit 0" "$(is $st 0)"
check "the helper runs through pkexec" "$(is "$(cat "$t/pkexec.args")" "$t/helper")"
printf '\0002580\000' > "$t/want"
check "the helper gets an empty current secret, NUL, the PIN, NUL" "$(same "$t/helper.in" "$t/want")"
check "the keyring is rekeyed with --current-empty" "$(is "$(cat "$t/rekey.args")" --current-empty)"
printf '2580\n\n' > "$t/want"
check "the rekey gets the PIN and an empty line" "$(same "$t/rekey.in" "$t/want")"

run 'a long password'
printf '\000a long password\000' > "$t/want"
check "a password with spaces gets to the helper as it is" "$(same "$t/helper.in" "$t/want")"

HELPER_STATUS=3 run '2580'
check "the helper refuses (no first-boot mark): exit 1" "$(is $st 1)"
check "... with the helper's message on stderr" "$(grep -q "exited 3: a wrong call" "$t/err" && echo yes || echo no)"
check "... and the keyring is left alone" "$([ ! -e "$t/rekey.in" ] && echo yes || echo no)"

REKEY_STATUS=2 run '2580'
check "the keyring cannot be rekeyed: still exit 0, the PIN is set" "$(is $st 0)"
check "... and stderr says so" "$(grep -q "the login keyring not" "$t/err" && echo yes || echo no)"

for input in '' '25\n80' '25\00080'; do
	run "$input"
	check "refused before anything runs: '$input'" "$([ $st = 2 ] && [ ! -e "$t/helper.in" ] && echo yes || echo no)"
done

[ $FAILS -eq 0 ] && echo "all ok" || echo "$FAILS failed"
exit $FAILS
