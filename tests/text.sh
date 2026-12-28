#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the text editor. The parts:
#   text.sh file     the script that reads and saves, in "dev session"
#   text.sh window   the window and a file, and
#   text.sh new      a text that has none yet,
#   text.sh slow     a drive that takes its time, and
#   text.sh stuck    one that does not answer, in a session on a screen of 1280 x 720 at scale 1, started by
#                    "dev session", which gives it "point", "click" and "type"
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This makes files, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

file_part() {
    local work; work="$(mktemp -d)"; cd "$work" || exit 1
    ask() { python3 -I /mgem/qml/Mgem/Text/file.py "$@"; }
    # Prints one word of an answer.
    word() { python3 -I -c 'import json, sys; print(json.load(sys.stdin).get(sys.argv[1], "-"))' "$1"; }
    # Saves a file just as it was read.
    again() { ask read "$1" | python3 -I -c 'import json, sys; a = json.load(sys.stdin); json.dump({"text": a["text"], "crlf": a["crlf"]}, sys.stdout)' > given
        ask save "$1" "$(ask read "$1" | word tag)" < given | word problem; }

    local kind before
    printf 'one\ntwo\n' > plain; printf 'no end' > noend; : > empty; printf 'one\r\ntwo\r\n' > dos
    printf 'a\302\240b\342\200\250c\tT\357\273\277\360\237\230\200\n' > signs; printf '\357\273\277mark\n' > mark
    for kind in plain noend empty dos signs mark; do
        before="$(md5sum < "$kind")"
        check "$kind comes back as it was" "$(again "$kind") $(md5sum < "$kind")" "- $before"
    done

    printf 'one\r\ntwo\n' > mixed; printf 'one\rtwo' > mac; printf 'a\342\200\251b' > paragraph; echo text > closed; chmod 444 closed
    for kind in mixed:ends mac:ends paragraph:signs closed:denied plain:; do
        check "whether ${kind%:*} is only for reading" "$(ask read "${kind%:*}" | word locked)" "${kind#*:}"
    done
    printf 'a\0b' > zero; printf 'caf\351' > latin; head -c 2000001 /dev/zero | tr '\0' '\n' > large
    head -c 20001 /dev/zero | tr '\0' x > long; mkfifo pipe; mkdir folder; echo x > secret; chmod 0 secret
    for kind in zero:kind latin:encoding large:large long:lines pipe:kind folder:kind secret:denied none:missing /dev/zero:kind; do
        check "${kind%:*} is refused" "$(timeout 5 python3 -I /mgem/qml/Mgem/Text/file.py read "${kind%:*}" | word problem)" "${kind#*:}"
    done
    check "a file is told by its URI" "$(ask read "a b%.txt" | word uri)" "file://$work/a%20b%25.txt"

    local tag; tag="$(ask read plain | word tag)"
    echo other > plain
    check "what another program wrote stays" "$(echo '{"text": "mine", "crlf": false}' | ask save plain "$tag" | word problem) $(cat plain)" "changed other"
    check "unless it is to go" "$(echo '{"text": "mine", "crlf": false}' | ask save plain any | word problem) $(cat plain)" "- mine"
    check "a new file does not take the place of another" "$(echo '{"text": "x", "crlf": false}' | ask save dos new | word problem) $(head -c 3 dos)" "exists one"
    check "and is made where there is none" "$(echo '{"text": "x", "crlf": false}' | ask save fresh new | word problem) $(cat fresh)" "- x"
    check "a text that was cut off is not saved" "$(printf '{"text": "x' | ask save plain any | word problem) $(cat plain)" "failed mine"
    chmod 750 plain; ln -s plain link; again link > /dev/null
    check "a link stays, and so do the permissions" "$(readlink link) $(stat -c %a plain)" "plain 750"
    # A limit on the size of files stands for a full drive: writing stops halfway.
    fails() { (ulimit -f 100; ask save "$1" "$2" < "$work/big" | word problem); }
    python3 -c 'import json; print(json.dumps({"text": "n" * 150000, "crlf": False}))' > big
    local name
    for name in whole linked hard marked; do head -c 180000 /dev/zero | tr '\0' o > "$name"; done
    before="$(md5sum < whole)"; ln -s linked tolinked; ln hard hard2; python3 -c 'import os; os.setxattr("marked", "user.mark", b"yes")'
    for name in whole tolinked hard marked; do
        check "a save that fails leaves $name as it was" "$(fails "$name" any) $(md5sum < "$name")" "failed $before"
    done
    check "and no part of a new file" "$(fails part new) $(ls part 2>&1 | grep -c 'No such')" "failed 1"
    ask save hard any < big > /dev/null; ask save marked any < big > /dev/null
    check "both names of a file have the new text" "$(stat -c %s hard hard2 | xargs)" "150000 150000"
    check "what is noted on a file stays" "$(python3 -c 'import os; print(os.getxattr("marked", "user.mark").decode())') $(stat -c %s marked)" "yes 150000"
    echo short > remote
    python3 -c 'import errno, os, runpy, sys
def none(path): raise OSError(errno.ENOTSUP, "")
os.listxattr = none; sys.argv = ["file.py", "save", "remote", "any"]
runpy.run_path("/mgem/qml/Mgem/Text/file.py", run_name="__main__")' < big > /dev/null
    check "a drive that cannot have notes is no hindrance" "$(stat -c %s remote)" 150000
    check "a pipe is not written to" "$(timeout 5 python3 -I /mgem/qml/Mgem/Text/file.py save pipe any < big | word problem)" kind
    check "nor a folder" "$(ask save folder any < big | word problem)" kind
    check "nor a file that is only for reading" "$(ask save closed any < big | word problem) $(cat closed)" "denied text"
    tag="$(ask read plain | word tag)"; rm plain
    check "a file that is gone is not made unasked" "$(ask save plain "$tag" < big | word problem) $(ls plain 2>&1 | grep -c 'No such')" "missing 1"
    check "nothing is left beside the files" "$(find . -name '.*' -not -name . | wc -l)" 0
}

window_start() {
    title() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" / ")'; }
    ctrl() { type -M ctrl -k "$1" -m ctrl; }
    export XDG_CURRENT_DESKTOP=MGEM:Hyprland
    mkdir -p ~/t
}

window_part() {
    printf 'one\302\240two\nthree\n' > ~/t/a.txt; chmod 640 ~/t/a.txt
    gio open ~/t/a.txt > /tmp/text.log 2>&1; sleep 2.5
    check "a text opens in the editor" "$(title)" a.txt
    type "zero "
    check "a change is marked" "$(title)" "a.txt *"
    ctrl s; sleep 0.8
    check "it is saved as it was, with the change" "$(title) $(md5sum < ~/t/a.txt) $(stat -c %a ~/t/a.txt)" \
        "a.txt $(printf 'zero one\302\240two\nthree\n' | md5sum) 640"

    type "x"; type -k Escape; hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.8
    check "closed from outside, it asks" "$(title)" "Not saved / a.txt *"
    type -k Escape; sleep 0.5
    check "Cancel keeps the text" "$(title)" "a.txt *"

    echo "from elsewhere" > ~/t/a.txt
    ctrl s; sleep 0.8
    check "what another program wrote is not lost unasked" "$(title) $(cat ~/t/a.txt)" "Changed elsewhere / a.txt * from elsewhere"
    type -k Return; sleep 0.8
    check "but may be" "$(title) $(head -c 6 ~/t/a.txt)" "a.txt zero x"

    type "y"; type -M ctrl -k w -m ctrl; sleep 0.6; type -k Return; sleep 1.2
    check "saved and closed in one" "$(title) $(head -c 7 ~/t/a.txt)" " zero xy"

    printf 'one\r\ntwo\n' > ~/t/mixed.txt
    gio open ~/t/mixed.txt >> /tmp/text.log 2>&1; sleep 2
    type -M ctrl -M shift -k s -m shift -m ctrl; sleep 0.8; type -k Return; sleep 1.2
    check "a text that is only shown is saved beside itself" "$(title) $(ls ~/t | grep mixed | tr '\n' ' ')$(md5sum < ~/t/mixed.txt)" \
        "mixed.copy.txt mixed.copy.txt mixed.txt $(printf 'one\r\ntwo\n' | md5sum)"

    check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/text.log | grep -vE 'locale|textinput')" ""
}

new_part() {
    echo "zero xy" > ~/t/a.txt
    mgem-text > /tmp/text2.log 2>&1 & sleep 2
    type "new"; ctrl s; sleep 0.6
    check "a new text asks for a name" "$(title)" "New text * / Save as"
    type -M ctrl -k a -m ctrl; type "t/a.txt"; type -k Return; sleep 0.8
    check "the name of another file is asked about" "$(title) $(head -c 7 ~/t/a.txt)" "New text * / Save as zero xy"
    type -k Escape; sleep 0.4; ctrl s; sleep 0.5; type -M ctrl -k a -m ctrl; type "t/b.txt"; type -k Return; sleep 0.8
    check "and a free one taken" "$(title) $(cat ~/t/b.txt)" "b.txt new"
    ctrl w; sleep 0.8
    check "nothing to save, nothing to ask" "$(title)" ""

    mgem-text >> /tmp/text2.log 2>&1 & sleep 1.5
    type "last"; ctrl w; sleep 0.5; type -k Return; sleep 0.5; type -M ctrl -k a -m ctrl; type "t/c.txt"; type -k Return; sleep 1
    check "closing a new text saves it by a name and closes" "$(title) $(cat ~/t/c.txt)" " last"
    check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/text2.log | grep -vE 'locale|textinput')" ""
}

# Saving takes two seconds here, as on a slow drive.
slow_start() {
    cp -r /usr/share/mgem/qml /tmp/slow
    sed -i 's/^def save(file, tag):/&\n    __import__("time").sleep(2)/' /tmp/slow/Mgem/Text/file.py
    start() { MGEM_TEXT="$1" QML_IMPORT_PATH=/tmp/slow quickshell --path /usr/share/mgem/apps/text.qml >> /tmp/text3.log 2>&1 & sleep 1.8; }
}

slow_part() {
    printf 'end' > ~/t/a.txt; start ~/t/a.txt
    type "A"; ctrl s; sleep 0.3; type "B"; type -M ctrl -M shift -k s -m shift -m ctrl; sleep 0.4
    type -M ctrl -k a -m ctrl; type "b.txt"; type -k Return; sleep 4.4
    check "Save as during a save comes after it" "$(title) $(cat ~/t/a.txt) $(cat ~/t/b.txt)" "b.txt Aend ABend"

    type "C"; ctrl s; sleep 0.3; type "D"; sleep 2.4
    check "what is typed during a save is not taken for saved" "$(title) $(cat ~/t/b.txt)" "b.txt * ABCend"
    type -M ctrl -k z -m ctrl; type -M ctrl -k z -m ctrl; type -M ctrl -k z -m ctrl; sleep 0.3
    check "nor is the text as it was before" "$(title)" "b.txt *"

    type "E"; ctrl s; sleep 0.3; echo "from elsewhere" > ~/t/b.txt
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 2.6
    check "a window closed during a save comes back to ask" "$(title)" "Changed elsewhere / b.txt *"
    type -k Return; sleep 0.3; ctrl w; sleep 2.8
    check "closed during a save, it goes after it" "$(title)" ""
    check "with all of the text" "$(grep -c E ~/t/b.txt)" 1
    check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/text3.log | grep -vE 'locale|textinput')" ""
}

stuck_part() {
    printf 'x' > ~/t/c.txt; start ~/t/c.txt
    type "F"; ctrl s; sleep 0.2; type -M ctrl -M shift -k s -m shift -m ctrl; sleep 0.4
    type -M ctrl -k a -m ctrl; type "d.txt"; type -k Return; sleep 0.2; ctrl s; sleep 4.4
    check "another Ctrl+S does not undo a Save as" "$(title) $(cat ~/t/d.txt)" "d.txt Fx"
    ctrl w; sleep 0.5

    sed -i 's/sleep(2)/sleep(30)/' /tmp/slow/Mgem/Text/file.py; sed -i 's/patience: 60000/patience: 1500/' /tmp/slow/Mgem/Text/TextFile.qml
    start ~/t/c.txt; type "G"; ctrl s; sleep 2.2
    check "a drive that does not answer is given up, and the text is still there" "$(title) $(cat ~/t/c.txt)" "c.txt * Fx"
    check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/text3.log | grep -vE 'locale|textinput')" ""
}

case "$1" in
    file) file_part ;;
    window) window_start; window_part ;;
    new) window_start; new_part ;;
    slow) window_start; slow_start; slow_part ;;
    stuck) window_start; slow_start; stuck_part ;;
esac
exit "$failed"
