#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how PDFs are read and shown. The parts:
#   pdf.sh file     the script that reads them, and its sandbox, in "dev session"
#   pdf.sh text     selecting, copying and finding in the window, in "dev session"
#   pdf.sh place    keeping the place, and selecting beyond the edge
#   pdf.sh links    links, and zooming
#   pdf.sh locked   a file with a password
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This makes files, so it runs only in the container." >&2; exit 2; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
python3 "$(dirname "$0")/made_up_pdf.py" "$work"
reader=/usr/share/mgem/qml/Mgem/Pdf/read.py

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Asks the reader about a file, one request to a word, and prints what jq makes of all the answers.
ask() {
    local file="$1" filter="$2"; shift 2
    mkdir -p "$work/out"; rm -rf "$work/out"/*
    printf '%s\n' "$@" | python3 -I "$reader" "$file" "$work/out" 2> "$work/errors" | jq -sc "$filter"
}
# Prints the colour of a point in a picture of the reader's.
colour() { python3 -c 'import gi; gi.require_version("GdkPixbuf", "2.0"); from gi.repository import GdkPixbuf; import sys
p = GdkPixbuf.Pixbuf.new_from_file(sys.argv[1]); at = int(sys.argv[3]) * p.get_rowstride() + int(sys.argv[2]) * p.get_n_channels()
print(p.get_pixels()[at:at + 3].hex())' "$@"; }

file() {
    local open='{"do":"open"}' plain="$work/plain.pdf"
    check "the pages have their sizes" \
        "$(ask "$plain" '.[0] | [(.pages | map(map(floor))), .title]' \
            "$open")" '[[[400,600],[600,400],[400,600]],"A plain one"]'
    check "a page is drawn" \
        "$(ask "$plain" '.[1].picture' "$open" '{"do":"draw","page":0,"width":800,"height":1200}')" 1
    check "and gone when the reader ends" "$(ls "$work/out")" ""
    (printf '%s\n' "$open" '{"do":"draw","page":0,"width":800,"height":1200}'; sleep 2) \
        | python3 -I "$reader" "$plain" "$work/out" > /dev/null &
    sleep 1.5
    check "in its colours" "$(colour "$work/out"/*/1.bmp 660 1060)" ff0000
    check "on white" "$(colour "$work/out"/*/1.bmp 5 5)" ffffff
    wait $!
    check "it is taken away when it is done with" \
        "$(ask "$plain" 'length' \
            "$open" '{"do":"draw","page":0,"width":80,"height":120}' '{"do":"drop","picture":1}') $(ls "$work/out"/*)" \
            "3 "
    check "a link leads to a page" \
        "$(ask "$plain" '.[1].links | map(select(.page)) | map([.page, (.top | . > 200 and . < 320)])' \
            "$open" '{"do":"links","page":0}')" "[[2,true]]"
    check "one to the web is told" \
        "$(ask "$plain" '.[1].links | map(.uri // empty)' \
            "$open" '{"do":"links","page":0}')" '["https://example.org/a?b=c"]'
    check "and where it is" \
        "$(ask "$plain" '.[1].links | map(select(.uri))[0].area | [.[0] > 30, .[0] < 45, .[1] > 170, .[1] < 200] | all' \
            "$open" '{"do":"links","page":0}')" true
    check "text is taken by letters" \
        "$(ask "$plain" '.[1].text' \
            "$open" '{"do":"select","page":0,"start":[78,55],"end":[125,55],"style":"letters"}')" '"quick"'
    check "and by words" \
        "$(ask "$plain" '.[1].text' \
            "$open" '{"do":"select","page":0,"start":[95,55],"end":[100,55],"style":"words"}')" '"quick"'
    check "words are found on their page" \
        "$(ask "$plain" '.[1:] | map(.areas | length)' \
            "$open" '{"do":"find","page":0,"text":"FOX"}' '{"do":"find","page":1,"text":"fox"}' '{"do":"find","page":2,"text":"fox"}')" \
            "[1,1,0]"
    check "nothing but the web and mail is followed" \
        "$(ask "$work/tricks.pdf" '.[1].links | [(map(select(.refused)) | length), (map(.uri // empty))]' \
            "$open" '{"do":"links","page":0}')" \
        '[10,["HTTPS://example.org/fine"]]'

    check "a locked one asks for its password" \
        "$(ask "$work/locked.pdf" 'map(.problem // (.pages | length))' \
            "$open" '{"do":"open","password":"wrong"}' '{"do":"open","password":"sesame"}')" '["password","password",1]'
    head -c 3000 "$plain" > "$work/half.pdf"; echo "no PDF" > "$work/text.pdf"; mkfifo "$work/pipe.pdf"
    check "another kind of file" "$(ask "$work/text.pdf" '.[0].problem' "$open")" '"broken"'
    check "half a file does not stop it" "$(ask "$work/half.pdf" 'length' "$open" "$open")" 2
    check "a pipe is not waited for" "$(ask "$work/pipe.pdf" '.[0].problem' "$open")" '"missing"'
    check "no such file" "$(ask "$work/none.pdf" '.[0].problem' "$open")" '"missing"'
    check "a page that is not there" \
        "$(ask "$plain" '.[1:] | map(.problem // "fine")' \
            "$open" '{"do":"draw","page":9,"width":10,"height":10}' '{"do":"links","page":0}')" '["broken","fine"]'
    check "too large a picture" \
        "$(ask "$plain" '.[1:] | map(.problem // "fine")' \
            "$open" '{"do":"draw","page":0,"width":60000,"height":60000}' '{"do":"links","page":0}')" \
            '["broken","fine"]'

    # Something else in the sandbox in place of inside.py, to see what it could reach, and what is made of its answers.
    mkdir "$work/other"; cp "$reader" "$work/other/"; echo secret > ~/secret
    other() { cat > "$work/other/inside.py"; reader="$work/other/read.py" ask "$plain" "$1" "$open" "${@:2}"; }
    check "the sandbox sees no files of one's own, and no network" "$(other '.[0].title' <<'PY'
import ctypes, json, os, socket, sys
seen = [path for path in (os.environ.get("X", "/home"), "/mgem", "/run/user", "/etc/passwd", "/var", "/root") if os.path.exists(path)]
def attempt(what):
    try: what(); return True
    except OSError: return False
seen.append(attempt(lambda: open("/usr/new", "w")))
seen.append(attempt(lambda: open(sys.argv[1], "r+b")))
seen.append(attempt(lambda: os.chmod(sys.argv[1], 0o777)))
seen.append(attempt(lambda: os.utime(sys.argv[1])))
seen.append(attempt(lambda: socket.socket(socket.AF_INET)))
seen.append(attempt(lambda: socket.socket(socket.AF_VSOCK)))
libc = ctypes.CDLL(None, use_errno=True)
seen.append([libc.ptrace(0, 0, 0, 0), libc.syscall(ctypes.c_long(250), 0, -3, 0), libc.unshare(0x10000000)])
seen.append(sorted(int(fd) for fd in range(3, 64) if attempt(lambda: os.fstat(fd))))
seen.append(sorted(set(os.environ) - {"LC_CTYPE", "PWD"}))
sys.stdin.readline(); print(json.dumps({"pages": [[1, 1]], "title": json.dumps(seen), "bytes": 0}), flush=True)
PY
)" '"[false, false, false, false, false, false, [-1, -1, -1], [], [\"HOME\", \"LANG\", \"PATH\"]]"'
    say='import json, sys
def answer(**what): print(json.dumps(what), flush=True)
sys.stdin.readline(); answer(pages=[[100, 100]], title="", bytes=0); sys.stdin.readline()'
    links='{"do":"links","page":0}'
    check "a link to a page that is not there" "$(other '.[1].problem' "$links" <<< "$say
answer(links=[{'area': [0, 0, 1, 1], 'page': 5, 'top': 0}], bytes=0)")" '"broken"'
    check "a place that is no number" "$(other '.[1].problem' "$links" <<< "$say
answer(links=[{'area': [0, 0, float('nan'), 1]}], bytes=0)")" '"broken"'
    check "more bytes than asked for" "$(other '.[1].problem' "$links" <<< "$say
answer(links=[], bytes=5); print('12345', flush=True)")" '"broken"'
    check "fewer points than the picture has" \
        "$(other '.[1].problem' '{"do":"draw","page":0,"width":10,"height":10}' <<< "$say
answer(bytes=400); sys.stdout.write('short')")" '"broken"'
    check "sizes of the wrong kind" "$(other '.[1:] | map(.problem)' "$links" "$links" <<< "$say
print('{\"bytes\": 0.0, \"links\": []}', flush=True)")" '["broken","broken"]'
    check "a number without end" "$(other '.[1].problem' "$links" <<< "$say
print('{\"bytes\": 0, \"links\": [{\"area\": [0, 0, 0, 1' + '0' * 400 + ']}]}', flush=True)")" '"broken"'
    check "more links than can be shown" "$(other '.[1].problem' "$links" <<< "$say
answer(links=[{'area': [0, 0, 1, 1]}] * 20001, bytes=0)")" '"broken"'
    sed -i 's/^PATIENCE = 20/PATIENCE = 2/' "$work/other/read.py"
    check "one that does not answer is given up" "$(other '.[1].problem' "$links" <<< "$say
while True: pass")" '"slow"'
    check "so is one that takes no questions" \
        "$(other '.[1].problem' "{\"do\":\"find\",\"page\":0,\"text\":\"$(head -c 200000 /dev/zero | tr '\0' a)\"}" <<< "import json, sys, time
sys.stdin.readline(); print(json.dumps({'pages': [[1, 1]], 'title': '', 'bytes': 0}), flush=True)
time.sleep(60)")" '"slow"'
    sleep 0.3
    check "and ended" "$(cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' '\n' | grep -c '^/run/inside.py$')" 0
}

# Opens a PDF. The window of 820 x 692 is at 230, 28 then, and the first page of plain.pdf at 372, 94.
show() {
    hyprctl dismissnotify > /dev/null
    mgem-pdf "$1" > /tmp/pdf.log 2>&1 &
    sleep 2.5
}
# Prints where a place on that first page is on the screen, at the size it is shown in.
at() { echo $((372 + $1 * 1295 / 1000)) $((94 + $2 * 1295 / 1000)); }
info() { mark 230 59 800 18; }
# Prints a mark for what is in a part of the screen: X Y WIDTH HEIGHT. Only light and dark count, since the
# graphics card does not draw every point the same each time.
mark() {
    grim -g "$1,$2 $3x$4" -t ppm - | tail -c $(($3 * $4 * 3)) \
        | python3 -c 'import sys; print("".join("01"[byte > 128] for byte in sys.stdin.buffer.read()))' | md5sum
}
titles() { hyprctl -j clients | jq -r '.[].title' | sort | paste -sd ,; }
seen() { grim /tmp/seen.png; cp /tmp/seen.png "/mgem/.project/tools/check/tmp/$1.png" 2> /dev/null; colour /tmp/seen.png "$2" "$3"; }
complaints() { grep -E 'WARN|ERROR|rror' /tmp/pdf.log | grep -v locale; }

text() {
    show "$work/plain.pdf"
    drag $(at 79 55) $(at 124 55); sleep 0.6
    check "what is selected has a colour" "$(seen pdf-selected $(at 80 47))" d5e7ff
    wtype -M ctrl c; sleep 0.6
    check "the mouse selects, and it is copied" "$(timeout 2 wl-paste -n)" quick
    point $(at 100 85); click; click; sleep 0.5; wtype -M ctrl c; sleep 0.6
    check "two clicks take a word" "$(timeout 2 wl-paste -n)" over
    point $(at 200 85); sleep 0.8; click; click; click; sleep 0.5; wtype -M ctrl c; sleep 0.6
    check "three a line" "$(timeout 2 wl-paste -n)" "jumps over the lazy dog"
    wtype -M ctrl a; sleep 0.4; wtype -M ctrl c; sleep 1
    check "all pages are copied" \
        "$(timeout 2 wl-paste -n | grep -cE '^(The quick brown fox|A wide page with another fox|The end)$')" 3
    wtype -k Escape; sleep 0.3; before="$(info)"
    wtype -M ctrl f; sleep 0.5; wtype fox; wtype -k Return; sleep 0.8
    check "the first one found has a frame" "$(seen pdf-found $(at 193 55))" 000000
    wtype -k Return; sleep 0.8
    check "the next is on another page" "$([ "$(info)" != "$before" ] && echo yes)" yes
    wtype -k Return; sleep 0.8
    check "after the last comes the first" "$(info)" "$before"
    wtype zebra; wtype -k Return; sleep 0.8
    drag $(at 79 55) $(at 124 55); sleep 0.4; wtype -M ctrl c; sleep 0.6
    check "with the bar open text can be copied too" "$(timeout 2 wl-paste -n)" quick
    wtype -M ctrl f; sleep 0.3
    check "what is not there is told" "$([ "$(info)" != "$before" ] && echo yes)" yes
    wtype -k Escape; sleep 0.3; check "Escape closes the bar first" "$(titles)" plain.pdf
    wtype -k Escape; sleep 0.3; check "then nothing is selected" "$(titles)" plain.pdf
    wtype -k Escape; sleep 0.8; check "then the window" "$(titles)" ""
    check "no pictures stay" "$(ls "$XDG_RUNTIME_DIR" | grep -c mgem-pdf)" 0
    check "there are no complaints" "$(complaints)" ""
}

# Prints a mark for the number of the page in the info line.
number() {
    local x y
    IFS=, builtin read -r x y < <(hyprctl -j clients | jq -r '.[0].at | "\(.[0]),\(.[1])"')
    mark $((x + 10)) $((y + 31)) 88 18
}

place() {
    show "$work/plain.pdf"; one="$(number)"
    wtype l; sleep 0.5; two="$(number)"; wtype l; sleep 0.5; three="$(number)"
    check "L goes a page on each time" "$(printf '%s\n' "$one" "$two" "$three" | sort -u | wc -l)" 3
    hyprctl dispatch 'hl.dsp.window.resize({ x = 480, y = 692, relative = false })' > /dev/null; sleep 1
    seen pdf-narrow 0 0 > /dev/null
    check "a narrower window stays at its page" "$(number)" "$three"
    wtype -M ctrl w; sleep 0.8; show "$work/plain.pdf"
    for _ in 1 2 3 4 5 6 7 8; do wtype -- -; sleep 0.1; done; sleep 0.6; seen pdf-small 0 0 > /dev/null
    check "small ones begin with the first" "$(number)" "$one"
    wtype l; sleep 0.5; check "with all pages in sight L goes on too" "$(number)" "$two"
    wtype l; sleep 0.5; check "and on" "$(number)" "$three"
    wtype h; sleep 0.5; check "and H back" "$(number)" "$two"
    wtype -M ctrl w; sleep 0.8; show "$work/plain.pdf"
    # Down to the edge of the screen, and still there.
    point $(at 42 47); outer_hold 0 600 3500
    wtype -M ctrl c; sleep 1
    check "a drag goes on beyond the edge while it is held" \
        "$(timeout 2 wl-paste -n | grep -cE '^(The quick|A wide page)')" 2
    wtype -k Escape; sleep 0.3; point $(at 98 85); wtype -k Home; sleep 0.5; click
    point $(at 132 85); sleep 0.6; wtype -M shift -s 1500 -m shift & sleep 0.6; click; wait $!
    wtype -M ctrl c; sleep 0.6; check "Shift and a click select from the last click" "$(timeout 2 wl-paste -n)" over
    wtype -M ctrl w; sleep 0.8
    check "there are no complaints" "$(complaints)" ""
}

links() {
    mkdir -p "$work/bin"
    printf '#!/bin/sh\n[ "$1" != open ] || { echo "$2" >> /tmp/opened; exit; }\nexec /usr/bin/gio "$@"\n' > "$work/bin/gio"
    chmod +x "$work/bin/gio"; export PATH="$work/bin:$PATH"; : > /tmp/opened
    show "$work/plain.pdf"; first="$(info)"
    point $(at 60 195); click; sleep 0.8; seen pdf-question 0 0 > /dev/null
    check "a link to the web asks" "$(titles)" "Leave the document,plain.pdf"
    wtype -k Escape; sleep 0.5; check "no is no" "$(titles) $(cat /tmp/opened)" "plain.pdf "
    point $(at 61 195); click; sleep 0.8; wtype -k Return; sleep 0.8
    check "yes opens it" "$(titles) $(cat /tmp/opened)" "plain.pdf https://example.org/a?b=c"
    point 1200 500; sleep 0.3; before="$(info)"
    point $(at 60 295); click; sleep 0.8; point 1200 500; sleep 0.4
    check "a link in the document goes there" "$([ "$(info)" != "$before" ] && echo yes)" yes
    wtype -M alt -k Left; sleep 0.6; check "and back again" "$(info)" "$before"
    wtype 1; sleep 0.8; check "a key changes the size" "$([ "$(info)" != "$before" ] && echo yes)" yes
    wtype 0; sleep 0.8; check "and fits it again" "$(info)" "$before"
    wtype -k q -M ctrl w; sleep 0.8
    show "$work/tricks.pdf"; wtype 1; sleep 0.6
    # The links are 40 units of length apart, the last one uppermost.
    for link in $(seq 0 9); do point 497 $((667 - 40 * link)); click; sleep 0.25; done; sleep 0.4
    check "no other link opens anything" "$(titles) $(wc -l < /tmp/opened)" "tricks.pdf 1"
    point 497 267; click; sleep 0.6; check "the one that may be asks" "$(titles)" "Leave the document,tricks.pdf"
    check "there are no complaints" "$(complaints)" ""
}

locked() {
    show "$work/locked.pdf"; check "a locked one asks" "$(titles)" "Password,locked.pdf"
    wtype wrong; wtype -k Return; sleep 0.8; check "and once more" "$(titles)" "Password,locked.pdf"
    wtype sesame; wtype -k Return; sleep 1.2; check "the password opens it" "$(titles) $(seen pdf-locked 640 400)" "locked.pdf ffffff"
    empty="$(mark 260 110 700 560)"; wtype -k F5; sleep 1; wtype sesame; wtype -k Return; sleep 1.2
    check "it can be read again" "$(titles) $(mark 260 110 700 560)" "locked.pdf $empty"
    check "there are no complaints" "$(complaints)" ""
}

case "${1:-}" in
    file | text | place | links | locked) "$@" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
