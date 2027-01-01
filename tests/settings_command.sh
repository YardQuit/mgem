#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks "mgem settings", "get", "set" and "unset" without a session: what they print and how they end, every setting
# set and put back, two at a time, and what is done with a settings file that is a link, a pipe, damaged or closed.
# What the values may be is in tst_command.qml. The program stands in a scratch folder as the package installs it,
# with a made-up home. Needs no screen: "dev run tests/settings_command.sh".
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
cd "$(dirname "$0")/.." || exit 1
project=$PWD failed=0
work="$(mktemp -d)"
trap 'chmod -R u+rwx "$work"; rm -rf "$work"' EXIT

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

mkdir -p "$work"/{bin,share/mgem,home,run}
cp bin/mgem "$work/bin/"
sed -i "s|/usr/share/mgem|$work/share/mgem|g" "$work/bin/mgem"
cp -r qml apps themes "$work/share/mgem/"
export HOME="$work/home" XDG_RUNTIME_DIR="$work/run" QML_IMPORT_PATH="$work/share/mgem/qml" PATH="$work/bin:$PATH"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME MGEM_USUAL
config=$HOME/.config/mgem file=$HOME/.config/mgem/settings.json

# What a command prints, what it says on standard error and how it ends, on one line.
ran() {
    local out code=0
    out=$(mgem "$@" 2> "$work/errors") || code=$?
    echo "$out|$(cat "$work/errors")|$code"
}
# Prints what a Python expression makes of the JSON on standard input, which it has as "j", as compact JSON.
json() {
    python3 -c 'import json, sys
j = json.load(sys.stdin)
print(json.dumps(eval(sys.argv[1]), sort_keys=True, separators=(",", ":")))' "$1"
}
holds() { json j < "$file"; }
write() { mkdir -p "$config" && printf '%s' "$1" > "$file"; }

check "without a folder all is usual" "$(ran get fontSize)" "14||0"
check "reading makes none" "$([ -e "$config" ] && echo there)" ""
check "a change is made" "$(ran set fontSize 16)" "||0"
check "in the file" "$(holds)" '{"fontSize":16}'
check "and read" "$(ran get fontSize)" "16||0"
check "a value that is not right" "$(ran set fontSize 30)" \
    "|mgem: fontSize cannot be 30. It is a whole number from 10 to 20.|1"
check "changes nothing" "$(holds)" '{"fontSize":16}'
check "a name that there is not" "$(ran get fontsiz)" \
    "|mgem: there is no setting \"fontsiz\". Near it: fontSize, barFontSize, fixedFontSize, terminalFontSize.$(
    )"' "mgem settings" lists them all.|1'
check "a theme that there is not" "$(ran set theme none-such)" '|mgem: there is no theme "none-such"|1'
check "a theme that there is" "$(ran set theme mono)$(ran get theme)" "||0mono||0"
check "a list" "$(ran set barParts '[{"name": "clock", "zone": "left"}]')$(ran get barParts)" \
    '||0[{"name":"clock","zone":"left"}]||0'
check "a text with spaces and signs of the shell" \
    "$(ran set font 'A $(touch '"$work"'/pwned) `b` %s *')$(ran get font)" '||0A $(touch '"$work"'/pwned) `b` %s *||0'
check "is not run" "$(ls "$work/pwned" 2> /dev/null)" ""
long=$(json '[{"name": "program %d %s" % (n, "x" * 80), "show": "keep"} for n in range(64)]' <<< 0)
check "a long list comes through whole" "$(ran set notices "$long")$(mgem get notices)" "||0$long"
check "no control sign reaches the terminal" \
    "$(ran set wallpaper $'/a\e]0;b\a')" \
    "|mgem: wallpaper cannot be \"/a\\u001b]0;b\\u0007\". $(
    )It is the path of a picture, / and up to 4000 signs after it, or empty.|1"
write '{"pointers": [{"name": "a\u009b\u001b[2J"}]}'
check "nor from the file" "$(mgem settings 2>&1 | LC_ALL=C grep -c $'[\x01-\x08\x1b\x7f]\\|\xc2[\x80-\x9f]')" 0
check "it is listed" "$(mgem settings | grep -c '^\* pointers .*a\\u009b\\u001b')" 1
write '{"fontSize": 99}'
check "a mistake in the file is told" "$(ran get fontSize)" '20|mgem: "fontSize" cannot be 99, so it is 20|0'
# The status of a command whose output is not looked at.
ends() { "$@" > /dev/null 2>&1; echo $?; }
check "an option that there is not" "$(ends mgem get dark --all) $(ends mgem settings --all)" "2 2"
check "the words" "$(ran get firstMenu --values | tr '\n' ' ')" "logo name both||0 "
check "JSON" "$(mgem settings --json 2> /dev/null | json '[j["fontSize"], j["gap"]]')" \
    '[{"changed":true,"usual":14,"value":20},{"changed":false,"usual":10,"value":10}]'

# Every setting, two at a time into one file: none is lost. The sizes that windows keep are not set by a command.
rm "$file"
mgem settings --json > "$work/all"
mapfile -t names < <(python3 -c 'import json, sys
for name, one in json.load(sys.stdin).items():
    if "kept" not in one: print(name)' < "$work/all")
check "the settings are there" "$((${#names[@]} > 100)) $(json 'len(j)' < "$work/all")" "1 $((${#names[@]} + 2))"
usual=$(json '{name: one["usual"] for name, one in j.items() if "kept" not in one}' < "$work/all")
# The usual value of a setting, as it is typed.
usual_of() {
    python3 -c 'import json, sys
value = json.load(sys.stdin)[sys.argv[1]]["usual"]
print(value if isinstance(value, str) else json.dumps(value))' "$1" < "$work/all"
}
one_of_two() { # command and the first of every other name
    local at name
    for ((at = $2; at < ${#names[@]}; at += 2)); do
        name=${names[at]}
        if [[ $1 == set ]]; then
            mgem set "$name" "$(usual_of "$name")"
        else
            mgem unset "$name"
        fi || echo "$1 $name failed"
    done
}
said=$( (one_of_two set 0 & one_of_two set 1 & wait) 2>&1)
check "every setting can be set to its usual value" "$said" ""
check "and two at a time lose nothing" "$(holds)" "$usual"
said=$( (one_of_two unset 0 & one_of_two unset 1 & wait) 2>&1)
check "every setting can be put back" "$said" ""
# Older settings would speak for these two if they were not there.
check "which leaves what older settings need" "$(holds)" '{"depth":[],"firstMenu":"logo"}'
write '{"sizeFramed": true, "dark": true}'
check "what a window keeps is not set" "$(ran set sizeFramed false | grep -c 'is kept by')" 1
check "but put back" "$(ran unset sizeFramed)$(holds)" '||0{"dark":true}'

# Files that are not as they should be.
write '{"dark": true}'
mv "$file" "$work/real.json" && ln -s "$work/real.json" "$file"
check "through a link" "$(ran set gap 4)$([ -L "$file" ] && echo link) $(holds)" '||0link {"dark":true,"gap":4}'
rm "$file" && mkfifo "$file"
start=$SECONDS
# Whether a command fails with these words.
fails() { ran "${@:2}" | grep -c "$1.*|1"; }
check "a pipe is not waited on" \
    "$(fails 'no ordinary file' set gap 4) $(fails 'no ordinary file' get gap) $((SECONDS - start < 5))" "1 1 1"
check "and stays" "$([ -p "$file" ] && echo pipe)" pipe
rm "$file" && mkdir "$file"
check "nor a folder written over" "$(fails 'no ordinary file' set gap 4)" 1
rmdir "$file"
write '{ no'
check "a damaged file is told of" "$(ran get gap)" "10|mgem: settings.json is not valid JSON and is not used|0"
check "and left as it is" "$(fails 'has a mistake' set gap 4) $(fails 'has a mistake' unset gap) $(cat "$file")" \
    "1 1 { no"
write '{"collections": "all", "gap": 4}'
check "a list kept whole with a mistake too" \
    "$(ran set collections '[]' | grep -c 'is left as it is.*|1') $(cat "$file")" '1 {"collections": "all", "gap": 4}'
write '{"dark": true}'
chmod 200 "$file"
check "a file that cannot be read is not taken for an empty one" \
    "$(fails 'cannot be read' set gap 4) $(fails 'cannot be read' get gap)" "1 1"
chmod 600 "$file"
check "and stays as it was" "$(cat "$file")" '{"dark": true}'
chmod 000 "$config"
check "nothing is changed in a closed folder" "$(fails 'cannot be read' set gap 4)" 1
chmod 500 "$config"
check "a folder that cannot be written" "$(ran set gap 4 | grep -c 'cannot be written.*|1')" 1
chmod 700 "$config"

# In a session that has the usual settings they are in a folder of its own.
mkdir "$work/usual"
check "the usual settings of a session" \
    "$(MGEM_USUAL="$work/usual" ran set gap 2)$(json j < "$work/usual/settings.json") $(cat "$file")" \
    '||0{"gap":2} {"dark": true}'
check "without a folder to run in" "$(XDG_RUNTIME_DIR= ran get dark)" "true||0"
chmod 000 "$config"
check "nor is one read that is closed" "$(fails 'cannot be read' get dark)" 1
chmod 700 "$config"
mkdir "$work/closed" && echo '{"dark": true}' > "$work/closed/settings.json"
mv "$file" "$work/kept" && ln -s "$work/closed/settings.json" "$file" && chmod 000 "$work/closed"
check "nor through a link into a closed folder" \
    "$(fails 'cannot be read' get dark) $(fails 'cannot be read' set gap 4)" "1 1"
chmod 700 "$work/closed" && rm "$file" && mv "$work/kept" "$file"

# With no room for a single byte, as on a full disk.
write '{"gap": 4}'
full() { (trap '' XFSZ; ulimit -f 0; "$@" 2>&1; echo "|$?") | cat; }
check "a change without room is not said to be made" "$(full mgem set corners 3 | tr -d '\n')" \
    "mgem: $file cannot be written, so nothing is changed.|1"
check "and the file stays" "$(cat "$file")" '{"gap": 4}'

# As root with another's HOME: what is not one's own is not written in, and /tmp is root's.
mkdir "$work/other" && ln -s /tmp "$work/other/mgem"
check "a folder of another is not written in" \
    "$(XDG_CONFIG_HOME="$work/other" fails 'belongs to another user' set gap 4) $(ls /tmp/settings.json 2> /dev/null)" \
    "1 "
check "nor one made in it" \
    "$(HOME=/tmp fails 'belongs to another user' set gap 4) $(ls -d /tmp/.config 2> /dev/null)" "1 "
check "and reading leaves nothing there" "$(HOME=/tmp ran get gap) $(ls -d /tmp/.cache 2> /dev/null)" "10||0 "
mv "$file" "$work/kept" && ln -s /etc/os-release "$file"
check "nor is a file of another that a link leads to" "$(fails 'belongs to another user' set gap 4)" 1
rm "$file" && mv "$work/kept" "$file"

mkdir "$work/cwd"
homeless() { (cd "$work/cwd" && env -u HOME "$work/bin/mgem" "$@" 2>&1; echo "|$?"); }
check "without HOME nothing is guessed" \
    "$(homeless set gap 5 | tr -d '\n') $(homeless get gap | tr -d '\n') $(ls "$work/cwd")" \
    "mgem: HOME is not set, so it is not known where the settings are|1 $(
    )mgem: HOME is not set, so it is not known where the settings are|1 "

# The lock.
write '{}'
mkdir "$work/flock" && printf '#!/bin/sh\nexit 66\n' > "$work/flock/flock" && chmod 755 "$work/flock/flock"
check "a lock that cannot be taken is told as that" "$(PATH="$work/flock:$PATH" fails 'cannot be locked' set gap 4)" 1
# As a terminal shows it: standard error is one.
in_terminal() {
    timeout 60 python3 -c 'import os, subprocess, sys
reading, writing = os.openpty()
code = subprocess.call(sys.argv[1:], stderr=writing)
os.set_blocking(reading, False)
print(os.read(reading, 4096).decode().replace("\r\n", "|") + str(code))' "$@"
}
exec 8< "$config"
flock 8
start=$SECONDS
check "while another holds it a command waits, says so and gives up" "$(in_terminal mgem set gap 4)" \
    "mgem: waiting for another command that changes the settings|$(
    )mgem: nothing is changed, as another command does not finish|1"
check "after half a minute" "$((SECONDS - start >= 30 && SECONDS - start < 45))" 1
check "reading needs no lock" "$(ran get gap)" "10||0"
exec 8<&-

# C-c, which a terminal sends to all that it has in front, while Quickshell does not answer.
mkdir "$work/hang" && printf '#!/bin/sh\nexec sleep 30\n' > "$work/hang/quickshell" && chmod 755 "$work/hang/quickshell"
interrupted() {
    PATH="$work/hang:$PATH" timeout 60 python3 -c 'import os, signal, subprocess, sys, time
run = subprocess.Popen(sys.argv[1:], start_new_session=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
time.sleep(1)
start = time.monotonic()
os.killpg(run.pid, signal.SIGINT)
said = run.communicate()[0].decode()
quick = time.monotonic() - start < 3
time.sleep(0.2)
try:
    os.killpg(run.pid, 0)
    left = "running"
except ProcessLookupError:
    left = "gone"
print(run.returncode, quick, left, repr(said))' "$@"
}
for command in "set gap 7" "get gap" "colours"; do
    check "C-c ends \"$command\" at once" "$(interrupted mgem $command)" "-2 True gone ''"
done
check "and nothing is changed by then" "$(json j < "$file")" '{}'
# It can come while the folder of the run is taken away.
printf '#!/bin/sh\n' > "$work/hang/quickshell"
printf '#!/bin/sh\nsleep 2\nexec /usr/bin/rm "$@"\n' > "$work/hang/rm" && chmod 755 "$work/hang/rm"
interrupted mgem get gap > /dev/null
check "nor does a late one leave that behind" "$(ls -A "$work/run")" ""

check "no log is left behind" "$(ls -A "$work/run")" ""
exit "$failed"
