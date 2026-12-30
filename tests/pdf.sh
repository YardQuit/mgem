#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how PDFs are read and shown. The parts:
#   pdf.sh file     the script that reads them, and its sandbox, in "dev session"
#   pdf.sh text     selecting, copying and finding in the window, in "dev session"
#   pdf.sh place    keeping the place, and selecting beyond the edge
#   pdf.sh links    links, and zooming
#   pdf.sh locked   a file with a password
#   pdf.sh save     the script that writes the pages in another order, and its sandbox
#   pdf.sh form     filling in forms by the script, and saving them
#   pdf.sh fields   filling in forms in the window
#   pdf.sh undo     taking that back, and what is asked before it is lost
#   pdf.sh notes    highlighting and notes by the script, and saving them
#   pdf.sh drawn    a signature drawn by hand, by the script, and saving it
#   pdf.sh signed   checking signatures by the script
#   pdf.sh sign     signing with a certificate by the script
#   pdf.sh unsigned what is not signed, and with what
#   pdf.sh lies     what is made of a sandbox that lies while a document is signed, and of a full disk
#   pdf.sh added    what is added to a document for a signature, when it is more than that
#   pdf.sh compared pages that are not the same after it
#   pdf.sh tricks   documents that were made to be signed for something else, and files changed meanwhile
#   pdf.sh private  the copy of a document that is shown and signed, and no room for it
#   pdf.sh given    giving it up, and how far it is
#   pdf.sh keys     which certificate is taken of several, and what is sent of the others
#   pdf.sh look     how a signature is seen on the page, and changes that are signed with it
#   pdf.sh window   signing in the window
#   pdf.sh asking   what is asked before signing in the window
#   pdf.sh escape   giving up signing there
#   pdf.sh closing  signing with a drawing, and the window closed meanwhile
#   pdf.sh signer   what the window tells of them
#   pdf.sh redact   what is left in a file that was redacted by the script
#   pdf.sh marks    highlighting and notes in the window
#   pdf.sh hand     drawing a signature in the window, keeping it and putting it on a page
#   pdf.sh forget   forgetting it again
#   pdf.sh black    marking what is to be redacted in the window, and saving that
#   pdf.sh theirs   changing and removing the notes of another program there
#   pdf.sh late     what is typed while the name is asked for, or while the reader has stopped
#   pdf.sh pages    moving, turning and taking out pages in the window
#   pdf.sh several  doing so with several at once
#   pdf.sh keep     saving them there, and what is asked before
#   pdf.sh replace  saving them in place of the document
#   pdf.sh lost     giving up the changes while a name is asked for
#   pdf.sh cancel   giving them up by Cancel and by the window's own button
#   pdf.sh stopped  a reader that stops, and closing the window from outside
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This makes files, so it runs only in the container." >&2; exit 2; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
python3 "$(dirname "$0")/made_up_pdf.py" "$work"
scripts=/usr/share/mgem/qml/Mgem
reader="$scripts/Pdf/read.py"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Asks the reader about a file, one request to a word, and prints what jq makes of all the answers.
ask() {
    local file="$1" filter="$2"; shift 2
    mkdir -p "$work/out"; rm -rf "$work/out"/*
    printf '%s\n' "$@" | python3 -I "$reader" "$file" "$work/out" 2> "$work/errors" | jq -sc "$filter"
}
# Draws a page of a file as "$work/page.bmp", so wide and high, after some requests.
drawing() { local file="$1" page="$2" wide="$3" high="$4"; shift 4; rm -f "$work/page.bmp"; mkdir -p "$work/out"
    (printf '%s\n' '{"do":"open"}' "$@" "{\"do\":\"draw\",\"page\":$page,\"width\":$wide,\"height\":$high}"
     for _ in $(seq 100); do ls "$work/out"/*/1.bmp > /dev/null 2>&1 && break; sleep 0.05; done; sleep 0.2
     cp "$work/out"/*/1.bmp "$work/page.bmp") | python3 -I "$reader" "$file" "$work/out" > /dev/null; }
# Prints the colours at places of a page that is drawn so.
shown() { local places="$5"; drawing "${@:1:4}" "${@:6}"; colour "$work/page.bmp" $places; }
# Prints the colour of a point in a picture of the reader's, or of several: x y x y...
colour() { python3 -c 'import gi; gi.require_version("GdkPixbuf", "2.0"); from gi.repository import GdkPixbuf; import sys
p = GdkPixbuf.Pixbuf.new_from_file(sys.argv[1]); data, places = p.get_pixels(), [int(side) for side in sys.argv[2:]]
places = (y * p.get_rowstride() + x * p.get_n_channels() for x, y in zip(places[::2], places[1::2]))
print(*(data[at:at + 3].hex() for at in places))' "$@"; }

file() {
    local open='{"do":"open"}' plain="$work/plain.pdf"
    check "the pages have their sizes" \
        "$(ask "$plain" '.[0] | [(.pages | map(map(floor))), .title]' \
            "$open")" '[[[400,600],[600,400],[400,600]],"A plain one"]'
    check "a page is drawn" \
        "$(ask "$plain" '.[1].picture' "$open" '{"do":"draw","page":0,"width":800,"height":1200}')" 1
    check "and gone when the reader ends" "$(ls "$work/out")" ""
    (printf '%s\n' "$open" '{"do":"draw","page":0,"width":800,"height":1200}'; sleep 4) \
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
        "$(ask "$plain" '.[1:] | map(.places | length)' \
            "$open" '{"do":"find","page":0,"text":"FOX"}' '{"do":"find","page":1,"text":"fox"}' '{"do":"find","page":2,"text":"fox"}')" \
            "[1,1,0]"
    check "also where the line ends, or is divided there" "$(ask "$work/divided.pdf" '.[1].places | map(length)' "$open" \
        '{"do":"find","page":0,"text":"alice smith"}')" "[1,2,2]"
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
    mkdir -p "$work/other/Pdf"; cp "$scripts/Pdf/"*.py "$work/other/Pdf/"; cp -r "$scripts/Files" "$work/other/"; echo secret > ~/secret
    other() { cat > "$work/other/Pdf/inside.py"; reader="$work/other/Pdf/read.py" ask "$plain" "$1" "$open" "${@:2}"; }
    check "the sandbox sees no files of one's own, and no network" "$(other '.[0].title' <<'PY'
import ctypes, json, os, socket, sys
seen = [path for path in (os.environ.get("X", "/home"), "/mgem", "/run/user", "/etc/passwd", "/var", "/root") if os.path.exists(path)]
def attempt(what):
    try: what(); return True
    except OSError: return False
seen.append(any(attempt(lambda: open(place + "/new", "w")) for place in ("/usr", "/run", "/dev", "/dev/shm", "")))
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
    sed -i 's/^PATIENCE = 20/PATIENCE = 2/' "$work/other/Files/sandbox.py"
    check "one that does not answer is given up" "$(other '.[1].problem' "$links" <<< "$say
while True: pass")" '"slow"'
    check "so is one that takes no questions" \
        "$(other '.[1].problem' "{\"do\":\"find\",\"page\":0,\"text\":\"$(head -c 200000 /dev/zero | tr '\0' a)\"}" <<< "import json, sys, time
sys.stdin.readline(); print(json.dumps({'pages': [[1, 1]], 'title': '', 'bytes': 0}), flush=True)
time.sleep(60)")" '"slow"'
    sleep 0.3
    check "and ended" "$(cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' '\n' | grep -c '^/run/inside.py$')" 0
}

save() {
    local open='{"do":"open"}' marked="$work/marked.pdf" new="$work/new.pdf"
    # Saves pages of a file as another one, new.pdf unless there is a third word, and prints what was wrong.
    keep() { ask "$1" '.[-1].problem // "fine"' "${unlock:-$open}" \
        "{\"do\":\"save\",\"pages\":$2,\"uri\":\"file://${3:-$new}\",\"how\":\"${4:-any}\"}" | tr -d '"'; }
    # Prints the words of each page of the new file.
    words() { ask "$new" '[.[1:][].text] | join(",")' "${unlock:-$open}" $(for page in "$@"; do
        echo "{\"do\":\"select\",\"page\":$page,\"start\":[0,0],\"end\":[300,300],\"style\":\"letters\"}"; done) | tr -d '"'; }
    # Prints the bookmarks: the title, its page or -, and those below it, with a + when they are seen.
    marks() { qpdf --json=2 --json-key=outlines "$new" | jq -r 'def all: map("\(.title):\(.destpageposfrom1 // "-")"
        + if .kids == [] then "" else (if .open then "+" else "" end) + "(\(.kids | all))" end) | join(" "); .outlines | all'; }

    check "pages are moved and taken out" "$(keep "$marked" '[[3,0],[0,0],[2,0]]') $(words 0 1 2)" "fine Number 4,Number 1,Number 3"
    check "what was on the others is gone" "$(qpdf --qdf "$new" - | grep -ac 'Number 2')" 0
    check "so are their bookmarks" "$(marks)" "First:2+(Web:-) Third:3 Second again:-(Fourth:1)"
    check "how many are seen is right" "$(qpdf --json=2 "$new" | jq -c '[.qpdf[1][].value | select(type == "object" and has("/Count")
        and (has("/Kids") | not)) | ."/Count"] | sort')" "[-1,1,4]"
    check "the file is sound" "$(qpdf --check "$new" > /dev/null 2>&1; echo $?)" 0
    keep "$marked" '[[1,0]]' > /dev/null
    check "a heading stays while there is something below it" "$(marks)" "First:-+(Second:1 Web:-) Second again:1"
    qpdf --object-streams=generate "$work/long.pdf" "$work/packed.pdf"; keep "$work/packed.pdf" '[[100,0],[7,0]]' > /dev/null
    check "nor do they stay where its objects are packed together" "$(marks)" "Mark 7:2 Mark 100:1"
    check "which they are again" "$(qpdf --show-xref "$new" | grep -q compressed && echo yes)" yes
    keep "$work/plain.pdf" '[[1,90],[0,180],[2,270]]' > /dev/null
    check "pages are turned" "$(ask "$new" '.[0].pages | map(map(floor))' "$open")" "[[400,600],[400,600],[600,400]]"
    keep "$marked" '[[3,90],[0,0]]' > /dev/null
    check "one that was turned before goes on from there" \
        "$(ask "$new" '.[0].pages | map(map(floor))' "$open") $(qpdf --json=2 "$new" | jq -c '[.qpdf[1][].value."/Rotate"? // empty]')" \
        "[[200,300],[200,300]] [180]"
    check "a signature is told" "$(ask "$marked" '.[1].signed' "$open" '{"do":"signed"}')" true
    check "and that there is none" "$(ask "$work/plain.pdf" '.[1].signed' "$open" '{"do":"signed"}')" false
    unlock='{"do":"open","password":"sesame"}'
    check "a locked one can be changed" "$(keep "$work/locked.pdf" '[[0,90]]')" fine
    unlock=""; check "and stays locked" "$(ask "$new" 'map(.problem // "open")' "$open" '{"do":"open","password":"sesame"}')" '["password","open"]'

    echo mine > "$new"; ln -s real.pdf "$work/link.pdf"; cp "$marked" "$work/real.pdf"; chmod 640 "$work/real.pdf"
    check "another file is not replaced unasked" "$(keep "$marked" '[[0,0]]' "$new" new) $(cat "$new")" "exists mine"
    check "a link and the permissions stay" "$(keep "$work/link.pdf" '[[0,0]]' "$work/link.pdf" unchanged) $(readlink "$work/link.pdf") $(
        stat -c %a "$work/real.pdf")" "fine real.pdf 640"
    # Another program puts a new file in the place of the old one, or writes into it.
    swap() { cp "$1" "$1.new"; echo "% more" >> "$1.new"; mv "$1.new" "$1"; }
    into() { echo "% more" >> "$1"; }
    changed() { (echo "$open"; sleep 1; ${2:-swap} "$work/real.pdf"
        echo "{\"do\":\"save\",\"pages\":[[0,0]],\"uri\":\"file://$work/${3:-real}.pdf\",\"how\":\"$1\"}") \
        | python3 -I "$reader" "$work/real.pdf" "$work/out" | jq -r '.problem // "fine"' | tail -1; }
    check "what another program wrote stays" "$(changed unchanged) $(tail -n 1 "$work/real.pdf")" "changed % more"
    check "also when it is named by a link" "$(changed unchanged swap link)" changed
    check "pages that another program wrote over are not saved as the old ones" "$(changed any into)" altered
    check "unless it is to go" "$(changed any) $(tail -n 1 "$work/real.pdf")" "fine %%EOF"
    mkdir "$work/shut"; chmod 500 "$work/shut"
    check "a folder that is not one's own" "$(keep "$marked" '[[0,0]]' "$work/shut/a.pdf" new)" denied
    for wrong in '[]' '[[0,0],[0,0]]' '[[4,0]]' '[[-1,0]]' '[[0,45]]'; do
        check "no pages such as $wrong" "$(keep "$marked" "$wrong" "$work/wrong.pdf") $(ls "$work/wrong.pdf" 2> /dev/null)" "broken "
    done

    keep "$work/shared.pdf" '[[0,0]]' > /dev/null
    check "a drawing that only a page taken out shows is gone" "$(qpdf --qdf "$new" - | grep -ac 'Hidden')" 0
    check "words in a document are none for qpdf" "$(keep "$work/words.pdf" '[[0,0]]' "$work/wrong.pdf")" broken
    chmod 600 "$work/plain.pdf"; keep "$work/plain.pdf" '[[0,0]]' "$work/private.pdf" new > /dev/null
    check "the copy of a private file is private" "$(stat -c %a "$work/private.pdf")" 600
    check "a link is told, with what it leads to" "$(ask "$marked" '.[1] | [.problem, .target, .own]' "$open" \
        "{\"do\":\"save\",\"pages\":[[0,0]],\"uri\":\"file://$work/link.pdf\",\"how\":\"new\"}")" \
        "[\"exists\",\"$work/real.pdf\",false]"

    # Ended while it writes into a file with two names, which cannot be replaced by another. With a session bus GIO
    # has threads, and any of them can be the one that is told to end.
    mkdir -p "$work/slow"; cp -r "$scripts/Pdf" "$scripts/Files" "$work/slow/"
    sed -i 's/^        at += os.pwrite(fd, data\[at:\], at)/        at += os.pwrite(fd, data[at:at + 600], at); __import__("time").sleep(0.3)/' \
        "$work/slow/Files/saving.py"
    cp "$marked" "$work/twice.pdf"; ln "$work/twice.pdf" "$work/twice2.pdf"
    (echo "$open"; echo "{\"do\":\"save\",\"pages\":[[1,0],[0,0]],\"uri\":\"file://$work/twice.pdf\",\"how\":\"any\"}"; sleep 6) \
        | dbus-run-session -- sh -c 'echo $$ > "$0"; exec python3 -I "$@"' "$work/ending" "$work/slow/Pdf/read.py" \
            "$marked" "$work/out" > /dev/null 2>&1 &
    for _ in $(seq 60); do cmp -s "$marked" "$work/twice.pdf" || break; sleep 0.05; done
    kill -TERM "$(cat "$work/ending")"; wait $!
    check "a save goes on to its end when the program is ended" \
        "$(qpdf --check "$work/twice.pdf" > /dev/null 2>&1; echo $?) $(numbers "$work/twice.pdf")" "0 2H 1H"

    # Something else in the sandbox in place of rewrite.py. What it says is not saved unless it is what was asked for.
    mkdir -p "$work/other"; cp -r "$scripts/Pdf" "$scripts/Files" "$work/other/"
    other() { cat > "$work/other/Pdf/rewrite.py"; reader="$work/other/Pdf/read.py" keep "$marked" '[[0,0]]' "$work/real.pdf"; }
    before="$(md5sum < "$work/real.pdf")"
    check "what is no PDF" "$(other <<< 'print("no PDF")')" broken
    check "another number of pages" "$(other <<< 'import sys; sys.stdout.write(open(sys.argv[1]).read())')" broken
    check "output without end" "$(other <<< 'while True: print("x" * 1000000)')" broken
    cat > "$work/other/Pdf/rewrite.py" <<< 'import subprocess, sys
subprocess.run(["qpdf", "--password=sesame", "--decrypt", sys.argv[1], "-"])'
    check "a locked one that came out open" "$(unlock='{"do":"open","password":"sesame"}' reader="$work/other/Pdf/read.py" \
        keep "$work/locked.pdf" '[[0,0]]' "$work/real.pdf")" broken
    check "one that fails" "$(other <<< 'import sys; sys.exit(1)')" broken
    sed -i 's/^LONG_PATIENCE = 300/LONG_PATIENCE = 2/' "$work/other/Files/sandbox.py"
    check "one that never ends" "$(other <<< 'while True: pass')" slow
    check "the old file is as it was after all that" "$(md5sum < "$work/real.pdf")" "$before"
    check "nothing is left behind" "$(ls -A /var/tmp | grep -c mgem) $(find "$work" -name '.mgem-*' | wc -l)" "0 0"
}

form() {
    local open='{"do":"open"}' blank="$work/form.pdf" new="$work/new.pdf"
    fields() { ask "$1" ".[-1].fields | $2" "${unlock:-$open}" "${@:3}" '{"do":"fields","page":0}'; }
    # The number of a field, by its name and its place among those of the same name.
    id() { ask "$blank" "[.[1:][].fields[] | select(.name == \"$1\")][${2:-0}].field" "$open" '{"do":"fields","page":0}' \
        '{"do":"fields","page":1}'; }
    name="$(id "Your name")"; story="$(id story)"; agree="$(id agree)"; red="$(id colour)"; blue="$(id colour 1)"
    land="$(id land)"; many="$(id many)"; own="$(id own)"; turned="$(id turned)"
    fill() { echo "{\"do\":\"fill\",\"changes\":[$1]}"; }
    store() { echo "{\"do\":\"save\",\"uri\":\"file://${2:-$new}\",\"how\":\"any\"${1:+,\"pages\":$1}}"; }
    values='map(.value)'
    full="[$name,\"Žofie 日本\"],[$story,\"One\nTwo\"],[$agree,true],[$red,true],[$blue,true],[$land,[2]],[$many,[0,2]],[$own,\"Mine\"]"
    filled='["Žofie 日本","One\nTwo",true,false,true,[2],[0,2],"Fixed","Mine",false,""]'

    check "the fields are told in their order" "$(fields "$blank" 'map(.name + ":" + .kind) | join(" ")')" \
        '"Your name:text story:lines agree:check colour:radio colour:radio land:choice many:choice fixed:text own:choice send:push secret:secret"'
    check "with what is in them" "$(fields "$blank" "$values")" '["","Old",false,false,false,[0],[],"Fixed","",false,""]'
    check "and what may be" "$(fields "$blank" '[.[0].most, .[5].choices, .[6].several, .[8].own, (map(select(.fixed)) | length)]')" \
        '[20,["Here","There","Far"],true,true,1]'
    check "where they are" "$(fields "$blank" '.[0].area | map(floor)')" "[20,20,180,20]"
    check "on a turned page too" "$(ask "$blank" '.[1].fields[0].area | map(floor)' "$open" '{"do":"fields","page":1}')" "[340,10,20,180]"
    check "a document without a form has none" "$(fields "$work/plain.pdf" length)" 0
    check "a form is filled in" "$(fields "$blank" "$values" "$(fill "$full")")" "$filled"
    check "one change after the other" "$(fields "$blank" "[.[0,2].value]" "$(fill "[$name,\"A\"]")" \
        "$(fill "[$name,\"A\"],[$agree,true]")")" '["A",true]'
    check "with a shorter list a round button is off again" "$(fields "$blank" "[.[0,3,4].value]" \
        "$(fill "[$name,\"A\"],[$red,true]")" "$(fill "[$name,\"A\"]")")" '["A",false,false]'
    before="$(md5sum < "$blank")"
    check "the file stays as it is" "$(ask "$blank" '.[-1]' "$open" "$(fill "$full")") $(md5sum < "$blank")" "{} $before"
    draw='{"do":"draw","page":0,"width":300,"height":400}'
    (printf '%s\n' "$open" "$(fill "[$agree,true]")" "$draw"; sleep 4) | python3 -I "$reader" "$blank" "$work/out" > /dev/null &
    sleep 1.5; check "it is seen on the page" "$(colour "$work/out"/*/1.bmp 30 130)" 000000; wait $!
    check "a field that is not there" "$(ask "$blank" '[.[2].problem, .[3].fields[0].value]' "$open" "$(fill "[$name,\"A\"]")" \
        "$(fill "[$name,\"A\"],[$agree,true],[999,\"B\"]")" '{"do":"fields","page":0}' | jq -c .)" '["broken","A"]'
    for wrong in "[-1,true]" "[$name,{}]" "[$name,5]" "[$many,[0.5e9]]"; do
        check "no change such as $wrong" "$(ask "$blank" '.[1].problem' "$open" "$(fill "$wrong")")" '"broken"'
    done

    check "it is saved" "$(ask "$blank" '.[-1].path' "$open" "$(fill "$full,[$turned,\"T\"]")" "$(store)")" "\"$new\""
    check "and there when it is opened again" "$(fields "$new" "$values")" "$filled"
    check "after what was in the file" "$(cmp -n "$(stat -c %s "$blank")" "$blank" "$new" && echo same)" same
    check "sound" "$(qpdf --check "$new" > /dev/null 2>&1; echo $?)" "$(qpdf --check "$blank" > /dev/null 2>&1; echo $?)"
    check "without a change there is nothing to save" "$(ask "$blank" '.[-1].problem' "$open" "$(store "" "$work/wrong.pdf")") $(
        ls "$work/wrong.pdf" 2> /dev/null)" '"broken" '
    ask "$blank" . "$open" "$(fill "[$name,\"A\"],[$turned,\"T\"]")" "$(store "[[1,90],[0,0]]")" > /dev/null
    check "together with pages that were moved" "$(ask "$new" '[(.[0].pages[0] | map(floor)), .[1].fields[0].value, .[2].fields[0].value]' \
        "$open" '{"do":"fields","page":0}' '{"do":"fields","page":1}')" '[[280,370],"T","A"]'
    letters() { qpdf --qdf "$new" - 2> /dev/null | grep -ac Annabel; }
    ask "$blank" . "$open" "$(fill "[$name,\"Annabel\"]")" "$(store "[[1,0],[0,0]]")" > /dev/null; there="$(letters)"
    ask "$blank" . "$open" "$(fill "[$name,\"Annabel\"]")" "$(store "[[1,0]]")" > /dev/null
    check "what is on a page taken out goes with it" "$([ "$there" -gt 0 ] && echo yes) $(letters)" "yes 0"
    qpdf --warning-exit-0 --encrypt sesame sesame 256 -- "$blank" "$work/shut.pdf" 2> /dev/null
    unlock='{"do":"open","password":"sesame"}'
    ask "$work/shut.pdf" . "$unlock" "$(fill "[$name,\"Hidden\"]")" "$(store)" > /dev/null
    check "a locked form can be filled in" "$(fields "$new" '.[0].value')" '"Hidden"'
    unlock=""; check "and stays locked" "$(ask "$new" '.[0].problem' "$open") $(grep -ac Hidden "$new")" '"password" 0'

    # The sandbox is ended between two requests, as after an answer that takes too long.
    mkdir -p "$work/other"; cp -r "$scripts/Pdf" "$scripts/Files" "$work/other/"
    sed -i 's/^        name = request\["do"\]$/&\n        if name == "links": self.sandbox.stop()/' "$work/other/Pdf/read.py"
    check "a new sandbox has what was filled in" "$(reader="$work/other/Pdf/read.py" fields "$blank" "$values" "$(fill "$full")" \
        '{"do":"links","page":0}')" "$filled"
    # Something else writes the document than what was asked for.
    sed -i 's/^    reader.fill(request\["changes"\])$/    pass/' "$work/other/Pdf/inside.py"
    echo mine > "$work/real.pdf"
    check "a form that came out otherwise is not saved" "$(reader="$work/other/Pdf/read.py" ask "$blank" '.[-1].problem' "$open" \
        "$(fill "[$name,\"A\"]")" "$(store "" "$work/real.pdf")") $(cat "$work/real.pdf")" '"broken" mine'
    cat > "$work/other/Pdf/inside.py" <<'PY'
import json, sys
def answer(**what): print(json.dumps({**what, "bytes": 0}), flush=True)
sys.stdin.readline(); answer(pages=[[100, 100]], title="")
good = {"field": 1, "area": [0, 0, 1, 1], "kind": "choice", "name": "", "fixed": False, "value": [0], "choices": ["a"]}
wrong = [{"kind": "file"}, {"field": -1}, {"area": 5}, {"value": [1]}, {"value": [0, 0], "choices": ["a", "b"]}, {"value": True}, {"choices": [5]}, {"name": None}, {}]
for line, part in zip(sys.stdin, wrong): answer(fields=[{**good, **part}])
PY
    check "a field that makes no sense" "$(for part in 0 1 2 3 4 5 6 7 8; do
        sed "s/wrong = \[\(.*\)\]\$/wrong = [\1][$part:]/" "$work/other/Pdf/inside.py" > "$work/part.py"
        mkdir -p "$work/part/Pdf"; cp -r "$scripts/Files" "$work/part/"; cp "$scripts/Pdf/"*.py "$work/part/Pdf/"; cp "$work/part.py" "$work/part/Pdf/inside.py"
        reader="$work/part/Pdf/read.py" ask "$blank" '.[1].problem // "fine"' "$open" '{"do":"fields","page":0}'; done | tr -d '"' | paste -sd ' ')" \
        "broken broken broken broken broken broken broken broken fine"
    cat > "$work/part/Pdf/inside.py" <<'PY'
import json, sys
with open(sys.argv[1], "rb") as file: whole = file.read()
if sys.argv[2:] == ["write"]:
    wish = json.loads(sys.stdin.readline())["changes"][0][1]
    if wish == "other start": whole = b"%PDF-1.4" + whole[8:-1] + b"?"
    sys.stdout.buffer.write(whole + b"\n% " + wish.encode() + (b"\n%%EO" if wish == "cut" else b"\n%%EOF\n")); sys.exit()
for line in sys.stdin:
    asked = json.loads(line)["do"]
    what = {"values": ["same"]} if asked == "filled" else {}
    if asked == "open": what = {"pages": [[612, 792] if b"% unreadable" in whole else [300, 400]], "title": ""}
    print(json.dumps({**what, "bytes": 0}), flush=True)
PY
    for wish in good unreadable "other start" cut; do
        check "a new file that is $wish" "$(reader="$work/part/Pdf/read.py" ask "$blank" '.[-1].problem // "fine"' "$open" \
            "$(fill "[1,\"$wish\"]")" "$(store "" "$work/part.pdf")")" "$([ "$wish" = good ] && echo '"fine"' || echo '"broken"')"
    done
    # The table of a PDF's objects is lost, and poppler has to put it together again.
    sed 's/^startxref/startxxxx/' "$blank" > "$work/damaged.pdf"
    ask "$work/damaged.pdf" . "$open" "$(fill "[$name,\"Mended\"]")" "$(store)" > /dev/null
    check "a damaged form can be filled in" "$(fields "$new" '.[0].value')" '"Mended"'
    mkdir /var/tmp/mgem-pdf-old /var/tmp/mgem-pdf-now; touch /var/tmp/mgem-pdf-old/filled.pdf; touch -d "2 hours ago" /var/tmp/mgem-pdf-old
    ask "$blank" . "$open" > /dev/null
    check "what a save that was killed left is cleared away" "$(ls /var/tmp | grep mgem)" mgem-pdf-now; rmdir /var/tmp/mgem-pdf-now
    check "nothing is left behind" "$(ls -A /var/tmp | grep -c mgem)" 0
}

notes() {
    local open='{"do":"open"}' plain="$work/plain.pdf" theirs="$work/notes.pdf" new="$work/new.pdf"
    fill() { echo "{\"do\":\"fill\",\"changes\":[$1]}"; }
    store() { echo "{\"do\":\"save\",\"uri\":\"file://${2:-$new}\",\"how\":\"any\"${1:+,\"pages\":$1}}"; }
    # What jq makes of the marks on the first page, or on the page $page.
    marks() { ask "$1" ".[-1].marks | $2" "${unlock:-$open}" "${@:3}" "{\"do\":\"marks\",\"page\":${page:-0}}"; }
    light() { echo "{\"mark\":\"highlight\",\"style\":\"letters\",\"text\":\"${2:-}\",\"parts\":[$1]}"; }
    note() { echo "{\"mark\":\"note\",\"page\":$1,\"at\":[$2],\"text\":\"$3\"}"; }
    quick='{"page":0,"start":[79,55],"end":[124,55]}'; wide='{"page":1,"start":[0,0],"end":[600,400]}'
    brief='map(.kind + ":" + .text) | join(" ")'

    check "the marks of another program are told" "$(marks "$theirs" 'map([.kind, .text, .fixed])')" \
        '[["note","Theirs",false],["note","Locked",true],["underline","",false]]'
    check "and where they are" "$(marks "$theirs" 'map(.area | map(floor))')" "[[50,76,24,24],[50,276,24,24],[50,380,100,20]]"
    check "words are highlighted" "$(marks "$plain" "$brief" "$(fill "$(light "$quick" "Žofie 日本")")")" '"highlight:Žofie 日本"'
    check "just those" "$(marks "$plain" '.[0].area | .[0] > 70 and .[0] < 82 and .[2] > 40 and .[2] < 60 and .[3] < 30' \
        "$(fill "$(light "$quick")")")" true
    check "on several pages, with the words on the first" "$(marks "$plain" "$brief" "$(fill "$(light "$quick,$wide" Here)")") $(
        page=1 marks "$plain" "$brief" "$(fill "$(light "$quick,$wide" Here)")")" '"highlight:Here" "highlight:"'
    check "words where there is no text become a note" "$(marks "$plain" '.[0] | [.kind, .text, (.area[:2] | map(floor))]' \
        "$(fill "$(light '{"page":0,"start":[300,400],"end":[310,410]}' Kept)")")" '["note","Kept",[300,400]]'
    check "one that poppler cannot change is locked, and so is a long one" "$(marks "$work/loose.pdf" \
        'map([(.text | length), .fixed])')" '[[4,false],[5,true],[100000,true]]'
    check "none is larger than the page" "$(marks "$work/loose.pdf" '.[0].area | map(floor)')" "[0,576,400,24]"
    for what in remove 'text","text":"New'; do
        check "a loose one is not changed by $what" "$(ask "$work/loose.pdf" '.[1].problem' "$open" \
            "$(fill "{\"page\":0,\"place\":1,\"mark\":\"$what\"}")")" '"broken"'
    done
    check "one after it is found" "$(marks "$work/loose.pdf" 'map(.text | length)' "$(fill "$(note 0 9,9 abc)")" \
        "$(fill "$(note 0 9,9 abc),{\"mark\":\"remove\",\"page\":0,\"place\":0}")")" "[5,100000,3]"
    state="$(ask "$theirs" '.[0].state' "$open")"
    again() { echo "{\"do\":\"open\",\"state\":$state,\"changes\":[${1:-}]}"; }
    check "it is opened again with its changes" "$(unlock="$(again "$(note 0 9,9 New)")" marks "$theirs" "$brief")" \
        '"note:Theirs note:Locked underline: note:New"'
    cp "$theirs" "$work/kept.pdf"; echo "% more" >> "$theirs"
    check "but not when it is another file" "$(ask "$theirs" '.[0].problem' "$(again)")" '"altered"'; mv "$work/kept.pdf" "$theirs"
    check "where there is no text nothing is" "$(ask "$plain" '[.[1].problem, .[2].marks]' "$open" \
        "$(fill "$(light '{"page":0,"start":[300,400],"end":[310,410]}')")" '{"do":"marks","page":0}')" '["broken",[]]'
    draw='{"do":"draw","page":0,"width":400,"height":600}'
    (printf '%s\n' "$open" "$(fill "$(light "$quick")")" "$draw"; sleep 4) | python3 -I "$reader" "$plain" "$work/out" > /dev/null &
    sleep 1.5; check "it is seen on the page, and only there" "$(colour "$work/out"/*/1.bmp 100 47) $(
        colour "$work/out"/*/1.bmp 60 47)" "ffea00 ffffff"; wait $!
    check "a note has its place" "$(marks "$plain" '.[0] | [(.area | map(floor)), .text]' "$(fill "$(note 0 100,200 "One\nTwo")")")" \
        '[[100,200,24,24],"One\nTwo"]'
    check "and stays on the page" "$(marks "$plain" 'map(.area[:2] | map(floor))' "$(fill "$(note 0 399,599 a),$(note 0 -5,-5 b)")")" "[[376,576],[0,0]]"
    check "on a turned page too" "$(page=1 marks "$work/form.pdf" '.[0].area | map(floor)' "$(fill "$(note 1 100,200 a)")")" "[100,200,24,24]"
    check "other words" "$(marks "$theirs" "$brief" "$(fill '{"mark":"text","page":0,"place":0,"text":"Mine"}')")" \
        '"note:Mine note:Locked underline:"'
    gone='{"mark":"remove","page":0,"place":0}'
    check "a mark is taken away" "$(marks "$theirs" "$brief" "$(fill "$gone")")" '"note:Locked underline:"'
    check "and is there again with a shorter list" "$(marks "$theirs" "$brief" "$(fill "$gone")" "$(fill "")")" \
        '"note:Theirs note:Locked underline:"'
    check "places are those of the list by then" "$(marks "$theirs" "$brief" "$(fill "$gone,$gone,$(note 0 9,9 New),$gone")")" '"note:New"'
    for wrong in '{"mark":"note","page":9,"at":[1,1],"text":"a"}' '{"mark":"note","page":0,"at":[1],"text":"a"}' \
        '{"mark":"remove","page":0,"place":-1}' '{"mark":"remove","page":0,"place":7}' '{"mark":"text","page":0,"place":0}' \
        '{"mark":"draw"}' '{"mark":"highlight","style":"other","parts":[],"text":""}' '{}' '5'; do
        check "no change such as $wrong" "$(ask "$theirs" '[.[1].problem, (.[2].marks | length)]' "$open" "$(fill "$wrong")" \
            '{"do":"marks","page":0}')" '["broken",3]'
    done

    all="$(light "$quick,$wide" "Žofie 日本"),$(note 0 100.123,200.456 "One\nTwo")"
    kept='"highlight:Žofie 日本 note:One\nTwo"'
    check "they are saved" "$(ask "$plain" '.[-1].path' "$open" "$(fill "$all")" "$(store)")" "\"$new\""
    check "and there when it is opened again" "$(marks "$new" "$brief") $(page=1 marks "$new" "$brief")" "$kept \"highlight:\""
    check "after what was in the file" "$(cmp -n "$(stat -c %s "$plain")" "$plain" "$new" && echo same)" same
    check "sound" "$(qpdf --check "$new" > /dev/null 2>&1; echo $?)" 0
    check "without a name of anybody" "$(qpdf --qdf "$new" - | grep -acE '^ */T ')" 0
    ask "$plain" . "$open" "$(fill "$all")" "$(store "[[1,90],[0,0]]")" > /dev/null
    check "together with pages that were moved" "$(marks "$new" "$brief") $(page=1 marks "$new" "$brief")" "\"highlight:\" $kept"
    ask "$theirs" . "$open" "$(fill "$gone")" "$(store "[[0,0]]")" > /dev/null
    check "what was taken away is gone from the pages" "$(marks "$new" "$brief") $(qpdf --qdf "$new" - | grep -ac Theirs)" \
        '"note:Locked underline:" 0'
    field="$(ask "$work/form.pdf" '.[-1].fields[0].field' "$open" '{"do":"fields","page":0}')"
    ask "$work/form.pdf" . "$open" "$(fill "[$field,\"A\"],$(note 0 9,9 New)")" "$(store)" > /dev/null
    check "together with a form" "$(marks "$new" "$brief") $(ask "$new" '.[-1].fields[0].value' "$open" '{"do":"fields","page":0}')" \
        '"note:New" "A"'
    unlock='{"do":"open","password":"sesame"}'
    ask "$work/locked.pdf" . "$unlock" "$(fill "$(note 0 9,9 Secret)")" "$(store)" > /dev/null
    check "in a locked document too" "$(marks "$new" "$brief") $(grep -ac Secret "$new")" '"note:Secret" 0'; unlock=""

    # The sandbox is ended between two requests, and then another document comes out than what was asked for.
    mkdir -p "$work/other"; cp -r "$scripts/Pdf" "$scripts/Files" "$work/other/"
    sed -i 's/^        name = request\["do"\]$/&\n        if name == "links": self.sandbox.stop()/' "$work/other/Pdf/read.py"
    check "a new sandbox has them" "$(reader="$work/other/Pdf/read.py" marks "$plain" "$brief" "$(fill "$all")" \
        '{"do":"links","page":0}')" "$kept"
    sed -i 's/^    reader.fill(request\["changes"\])$/    pass/' "$work/other/Pdf/inside.py"
    # Both sandboxes leave out what was asked for.
    cp -r "$work/other" "$work/both"; cp "$scripts/Pdf/inside.py" "$work/both/Pdf/"
    sed -i 's/^        page.add_annot(mark)$/        pass/; s/^        loose.append(False)$/        pass/' "$work/both/Pdf/inside.py"
    check "nor are words that were lost on the way" "$(reader="$work/both/Pdf/read.py" ask "$plain" '.[-1].problem' "$open" \
        "$(fill "$(note 0 9,9 Lost)")" "$(store "" "$work/wrong.pdf")")" '"broken"'
    check "a document that came out without them is not saved" "$(reader="$work/other/Pdf/read.py" ask "$plain" '.[-1].problem' "$open" \
        "$(fill "$all")" "$(store "" "$work/wrong.pdf")") $(ls "$work/wrong.pdf" 2> /dev/null)" '"broken" '
    cat > "$work/other/Pdf/inside.py" <<'PY'
import json, sys
def answer(**what): print(json.dumps({**what, "bytes": 0}), flush=True)
sys.stdin.readline(); answer(pages=[[100, 100]], title="")
good = {"area": [0, 0, 1, 1], "kind": "note", "text": "", "fixed": False}
for line, part in zip(sys.stdin, [PART]): answer(marks=[{**good, **part}])
PY
    for part in '{"kind": "file"}' '{"area": 5}' '{"text": None}' '{}'; do
        cp -r "$work/other" "$work/part"; sed -i "s/PART/$part/" "$work/part/Pdf/inside.py"
        check "a mark with $part" "$(reader="$work/part/Pdf/read.py" ask "$plain" '.[1].problem // "fine"' "$open" \
            '{"do":"marks","page":0}')" "$([ "$part" = '{}' ] && echo '"fine"' || echo '"broken"')"; rm -r "$work/part"
    done
    check "nothing is left behind" "$(ls -A /var/tmp | grep -c mgem)" 0
}

drawn() {
    local open='{"do":"open"}' new="$work/drawn.pdf" ink marks='{"do":"marks","page":0}'
    # One long line from the upper left corner of an area of a page to the lower right one, and a short one.
    ink() { echo "{\"mark\":\"ink\",\"page\":$1,\"area\":$2,\"strokes\":[[[0,0],[1,1]],[[0,1],[0.1,0.9]]],\"line\":4}"; }
    fill() { echo "{\"do\":\"fill\",\"changes\":[$1]}"; }
    keep() { echo "{\"do\":\"save\",\"uri\":\"file://${1:-$new}\",\"how\":\"any\"}"; }
    mkdir -p "$work/out"
    check "a drawing is on the page where it was put" "$(shown "$work/plain.pdf" 0 400 600 "150 420 199 459 101 381 199 381" \
        "$(fill "$(ink 0 '[100,380,100,80]')")")" "000000 000000 000000 ffffff"
    ask "$work/plain.pdf" . "$open" "$(fill "$(ink 0 '[100,380,100,80]')")" "$(keep)" > /dev/null
    check "and in the saved file" "$(shown "$new" 0 400 600 "150 420 199 459 101 381 199 381")" "000000 000000 000000 ffffff"
    check "as lines, which are printed" "$(qpdf --json=2 "$new" | jq -c '[.qpdf[1][].value? | select(."/Subtype"? == "/Ink")
        | [(."/InkList" | map(length)), ."/F"]]')" '[[[4,4],4]]'
    check "after all that was there" "$(cmp -n "$(stat -c %s "$work/plain.pdf")" "$work/plain.pdf" "$new" && echo same)" same
    check "it is told as a mark, and can be taken away" "$(ask "$new" 'map(.marks // empty | map(.kind))' "$open" "$marks" \
        "$(fill '{"mark":"remove","page":0,"place":0}')" "$marks")" '[["ink"],[]]'
    check "it is undone" "$(ask "$work/plain.pdf" 'map(.marks // empty | map(.kind))' "$open" \
        "$(fill "$(ink 0 '[100,380,100,80]')")" "$marks" "$(fill "")" "$marks")" '[["ink"],[]]'
    # The last page of marked.pdf is turned, and seen as 300 wide and 200 high.
    ask "$work/marked.pdf" . "$open" "$(fill "$(ink 3 '[200,100,60,40]')")" "$(keep)" > /dev/null
    check "on a turned page it stands as it is seen" "$(shown "$new" 3 300 200 "230 120 201 101 259 101")" "000000 000000 ffffff"
    ask "$work/plain.pdf" . "$open" "$(fill "$(ink 0 '[100,380,100,80]'),{\"mark\":\"redact\",\"places\":[{\"page\":1,\"areas\":[[10,10,20,20]]}]}")" \
        "$(keep)" > /dev/null
    check "it stays when another page is redacted" "$(shown "$new" 0 400 600 "150 420 199 459 199 381")" "000000 000000 ffffff"
    rm -f "$work/wrong.pdf"
    for wrong in '"strokes":[]' '"strokes":[[[0,0]]]' '"strokes":[[[0,0],[2,1]]]' '"strokes":[[[0,0],["a",1]]]' '"area":[0,0,0,10]' '"line":0'; do
        check "no drawing with $wrong" "$(ask "$work/plain.pdf" '.[1].problem' "$open" \
            "$(fill "$(ink 0 '[100,380,100,80]' | sed "s/}\$/,${wrong//\//}}/")")")" '"broken"'
    done
}

signed() {
    prepare; local checking="$reader" reader="$scripts/Pdf/read.py" all='{"do":"signatures"}'
    # Prints for each signature of a file its state, whether something came later, the trust and the name.
    signs() { reader="$checking" ask "$work/$1.pdf" '.[-1] | .problem // (.signatures | map("\(.state) \(.later) \(.trust) \(.signer.name)"))' \
        "${2:-$open}" "$all"; }
    times() { reader="$checking" ask "$work/$1.pdf" '.[-1].signatures | map(.time)' "$open" "$all"; }
    local open='{"do":"open"}' none='["unchecked true null null"]' whole='["unchecked false null null"]'

    check "a signature is checked" "$(reader="$checking" ask "$work/anna.pdf" '.[-1].signatures[0]' "$open" "$all")" \
        '{"state":"unchanged","trust":"trusted","signer":{"name":"Anna Åberg","firm":"Firm, Ltd","mail":"anna@example.org"},"issuer":"Made-up Issuer","later":false,"time":"2026-12-24T18:00:00+01:00"}'
    check "one for mail is good too" "$(signs mail)" '["unchanged false trusted Bo Ek"]'
    check "the issuer has to be known" "$(ask "$work/anna.pdf" '.[-1].signatures[0].trust' "$open" "$all")" '"unknown"'
    check "and not only its name" "$(signs other)" '["unchanged false unknown Anna Åberg"]'
    check "someone with a certificate cannot issue others" "$(signs below)" '["unchanged false unknown The King"]'
    check "a web site is no person" "$(signs web)" '["unchanged false unknown example.org"]'
    check "one that is over is told" "$(signs old)" '["unchanged false expired Old One"]'
    check "a name is one line that goes one way" "$(signs odd)" "[\"unchanged false trusted Anna\\\\0ATrusted by all $(printf 'x%.0s' {1..38})...\"]"
    check "and none of its parts poses as another" "$(signs posing)" '["unchanged false trusted Mallory"]'
    check "a key that is not for signing is not taken" "$(signs sealed)" '["unchanged false unknown Cy"]'
    check "nor an issuer for web sites" "$(signs between)" '["unchanged false unknown Di"]'
    check "nor digits that were moved" "$(signs moved)" '["unchecked true null null","unchecked false null null"]'
    check "nor those of a file that can have been signed without them in it" \
        "$(for one in inserted covered emptied misled; do signs $one; done | sort -u)" '["unchecked false null null"]'
    ask "$work/twice.pdf" . "$open" '{"do":"fill","changes":[{"mark":"note","page":0,"at":[50,50],"text":"Seen"}]}' \
        "{\"do\":\"save\",\"uri\":\"file://$work/noted.pdf\",\"how\":\"any\"}" > /dev/null
    check "a note that is saved leaves the signatures whole" "$(signs noted)" \
        '["unchanged true trusted Anna Åberg","unchanged true trusted Bo Ek"]'
    check "and is added after all that was there" \
        "$(head -c "$(stat -c %s "$work/twice.pdf")" "$work/noted.pdf" | cmp - "$work/twice.pdf" 2>&1)" ""
    check "a mark at the end does not hide that a page was changed" "$(signs bent)" '["unchecked true null null","altered true null null"]'
    check "nor is a good one certain then" "$(signs doubted)" '["unchecked true null null","unchecked true null null"]'
    check "the digits themselves are not on the page" "$(shown "$work/painted.pdf" 0 300 300 "150 285")" ffffff
    check "nor is one whose digits are a part of a table, or the words of a mark" "$(signs tabled) $(signs worded)" "$whole $whole"
    check "even when nothing that is shown hangs on them" "$(signs covering) $(signs hybrid)" "$whole $whole"
    check "a table before the first one at 0 is none" "$(signs rooted)" '["unchanged false trusted Anna Åberg"]'
    check "a signature whose digits are a part of a picture is not certain" "$(signs painted) $(signs trapped)" "$whole $whole"
    check "nor a PDF within something else" "$(signs quoted)" "$none"
    check "an impossible time is none" "$(times zone)" '[""]'
    check "nor is one from a later part" "$(times dated)" '["","2026-12-24T18:00:00+01:00"]'
    check "a later part cannot hide a signature" "$(signs hidden)" '["unchanged true trusted Anna Åberg"]'
    check "nor another signature a spoilt one" "$(signs spoilt)" '["unchecked true null null","unchanged false trusted Bo Ek"]'
    check "a changed page is noticed" "$(signs altered)" '["altered false null null"]'
    check "and a changed signature" "$(signs forged)" '["altered false null null"]'
    check "what was added later is told" "$(signs added)" '["unchanged true trusted Anna Åberg"]'
    check "the oldest of two comes first" "$(signs twice)" \
        '["unchanged true trusted Anna Åberg","unchanged false trusted Bo Ek"]'
    check "one on no page is found" "$(signs nowhere) $(ask "$work/nowhere.pdf" '.[-1].signed' "$open" '{"do":"signed"}')" \
        '["unchanged false trusted Anna Åberg"] true'
    check "a locked file is read with its password" "$(signs locked '{"do":"open","password":"sesame"}')" \
        '["unchanged false trusted Anna Åberg"]'
    check "unsafe digests are not taken" "$(signs md5) $(signs sha1)" "$whole $whole"
    check "nor another kind, or digits without a meaning" "$(signs stamp) $(signs junk)" "$whole $whole"
    check "nor a part of the file" "$(signs shifted) $(signs late)" "$none $none"
    check "nor digits in another place" "$(signs aside)" "$none"
    check "nor one that is only in name" "$(signs marked)" "$none"
    check "a file without any has none" "$(signs plain)" "[]"
    check "without a list of issuers none is known" "$(rm "$work/issuers.pem"; signs anna)" '["unchanged false unknown Anna Åberg"]'
    check "a file that was written into is not checked" "$({ echo "$open"; sleep 1.5; echo "% more" >> "$work/anna.pdf"; echo "$all"; } \
        | python3 -I "$checking" "$work/anna.pdf" "$work/out" | jq -sc '.[-1].problem')" '"altered"'
    # Another script in the place of ours, as if a signature had taken its sandbox over.
    lie() { cat > "$work/checking/Pdf/$1"; signs mail; cp "$scripts/Pdf/$1" "$work/checking/Pdf/"; }
    check "an answer of another form is none" "$(lie signatures.py <<< 'print("{\"signatures\": [{\"state\": \"fine\"}]}")') $(
        lie signatures.py <<< 'print("{\"signatures\": 5}")')" "$whole $whole"
    python3 -c 'print("%PDF-1.7\n" + "/ByteRange [0 1 2 3] " * 500000)' >> "$work/stuffed.pdf"; cat "$work/anna.pdf" >> "$work/stuffed.pdf"
    check "nor is one that is stuffed with them read for long" \
        "$(reader="$checking" ask "$work/stuffed.pdf" '.[-1].signatures | [length, (map(.state) | unique)]' "$open" "$all")" \
        '[101,["unchecked"]]'
}

# Makes the documents and certificates, and a copy of the scripts that trusts their issuer.
prepare() {
    python3 -B "$(dirname "$0")/made_up_signed.py" "$work"
    mkdir -p "$work/checking/Pdf" "$work/out"; cp "$scripts"/Pdf/*.py "$work/checking/Pdf/"; cp -r "$scripts/Files" "$work/checking/"
    sed -i "s|^ISSUERS = .*|ISSUERS = \"$work/issuers.pem\"|" "$work/checking/Pdf/signed.py"
    cp -r "$work/checking/Pdf" "$work/honest"
    reader="$work/checking/Pdf/read.py"; open='{"do":"open"}'; new="$work/new.pdf"
}
identity() { ask "$work/plain.pdf" "${3:-.[-1].problem // .[-1].signer.name}" "$open" \
    "{\"do\":\"identity\",\"path\":\"$work/$1.p12\",\"password\":\"${2-sesame}\"}" | tr -d '"'; }
# Prints the request to sign with a certificate, seen as the second word says, and to save it as the new file.
signing() { echo "{\"do\":\"save\",\"uri\":\"file://${3:-$new}\",\"how\":\"${4:-any}\",\"sign\":{\"path\":\"$work/$1.p12\",
    \"password\":\"sesame\",\"certificate\":\"$(openssl x509 -in "$work/$1.pem" -outform DER | sha256sum | cut -d ' ' -f 1)\",
    \"seen\":${2:-null}}}" | tr -d '\n'; }
# Signs a document after some requests, and prints what was wrong.
sign_it() { local file="$1" request; request="$(signing "$2" "${3:-}")"; shift 3
    rm -f "$new"; ask "$work/$file.pdf" '.[-1].problem // "fine"' "$open" "$@" "$request" | tr -d '"'; }
signs() { ask "${1:-$new}" '.[-1].signatures | map("\(.state) \(.later) \(.trust) \(.signer.name)") | join(", ")' "$open" \
    '{"do":"signatures"}' | tr -d '"'; }
seen_at() { echo "{\"page\":$1,\"area\":$2,\"words\":${3:-$2},\"ink\":${4:-null}}"; }

sign() {
    prepare
    check "it is told whose a certificate is" "$(identity anna sesame '.[-1] | [.signer.name, .issuer, .trust, .fitting] | join(",")')" \
        "Anna Åberg,Made-up Issuer,trusted,true"
    qpdf --object-streams=generate "$work/plain.pdf" "$work/packed.pdf"
    qpdf --linearize "$work/plain.pdf" "$work/linear.pdf"
    for file in plain packed form nowhere linear; do
        cp "$work/$file.pdf" "$work/before"; result="$(sign_it $file anna "")"
        check "a document is signed: $file" "$result $(signs) $(cmp -n "$(stat -c %s "$work/before")" "$work/before" "$new" && echo same)" \
            "fine $([ $file = nowhere ] && echo "unchanged true trusted Anna Åberg, ")unchanged false trusted Anna Åberg same"
        check "and is sound" "$(qpdf --check "$new" > /dev/null 2>&1; echo $?) $(cmp "$work/before" "$work/$file.pdf")" \
            "$(qpdf --check "$work/before" > /dev/null 2>&1; echo $?) "
    done
    sign_it packed anna "" > /dev/null
    check "with a table of the kind that it has" "$(tail -c 2000 "$new" | grep -ac '/Type /XRef') $(sign_it plain anna "" > /dev/null
        tail -c 1000 "$new" | grep -ac '^trailer')" "$(tail -c 2000 "$work/packed.pdf" | grep -ac '/Type /XRef') $(
        tail -c 1000 "$work/plain.pdf" | grep -ac '^trailer')"
    check "one that another has signed stays signed" "$(sign_it twice curve "") $(signs)" \
        "fine unchanged true trusted Anna Åberg, unchanged true trusted Bo Ek, unchanged false trusted Cu Rve"
    check "all three are in the form" "$(qpdf --json=2 "$new" | jq -c '[.qpdf[1] | . as $all
        | .trailer.value."/Root" | $all["obj:" + .].value."/AcroForm"."/Fields"[] | $all["obj:" + .].value."/T"]')" \
        '["u:Two","u:One","u:Signature1"]'
    check "so does one that allows it" "$(sign_it open anna "") $(signs)" \
        "fine unchanged true trusted Anna Åberg, unchanged false trusted Anna Åberg"
    check "the issuer in between is in it" "$(sign_it plain chain "") $(signs)" "fine unchanged false trusted Анна"
    check "an old file can be used" "$(cp "$work/anna.pem" "$work/legacy.pem"; sign_it plain legacy "") $(signs)" \
        "fine unchanged false trusted Anna Åberg"
    check "and one without a password" "$(identity bare "")" "Anna Åberg"
    python3 - "$new" "$work" <<'PY'
import re, sys
with open(sys.argv[1], "rb") as file: data = file.read()
start, length, second, rest = map(int, re.findall(rb"/ByteRange \[(\d+) (\d+) (\d+) (\d+)\]", data)[-1])
with open(sys.argv[2] + "/part", "wb") as file: file.write(data[start:start + length] + data[second:second + rest])
with open(sys.argv[2] + "/cms", "wb") as file: file.write(bytes.fromhex(data[length + 1:second - 1].decode()))
PY
    openssl cms -verify -cades -binary -inform DER -in "$work/cms" -content "$work/part" -CAfile "$work/issuers.pem" -purpose any \
        > /dev/null 2> "$work/errors"
    check "it is a CAdES signature" "$(tail -n 1 "$work/errors")" "CAdES Verification successful"
}

unsigned() {
    prepare
    for one in "anna:other:wrong" "nokey:sesame:nokey" "old:sesame:expired" "early:sesame:early" "web:sesame:unfit" \
            "sealed:sesame:unfit" "missing:sesame:unread"; do
        IFS=: read -r who word problem <<< "$one"; check "a certificate that is $problem: $who" "$(identity $who $word)" $problem
    done
    head -c 5000 /dev/urandom > "$work/junk.p12"; check "or no certificate" "$(identity junk)" unread
    mkfifo "$work/pipe.p12"; check "or a pipe" "$(identity pipe)" unread
    signable() { ask "$1" '.[-1].problem // "fine"' "${2:-$open}" '{"do":"signable"}' | tr -d '"'; }
    qpdf --encrypt "" boss 256 --modify=none -- "$work/plain.pdf" "$work/limited.pdf"
    qpdf --encrypt "" boss 256 -- "$work/plain.pdf" "$work/lenient.pdf"
    check "a document that may be signed" "$(signable "$work/plain.pdf") $(signable "$work/anna.pdf") $(signable "$work/open.pdf")" "fine fine fine"
    check "one that was certified, or shut by a signer" "$(signable "$work/certified.pdf") $(signable "$work/shut.pdf")" "forbidden forbidden"
    check "one with limits, or a password" "$(signable "$work/limited.pdf") $(signable "$work/lenient.pdf") $(
        signable "$work/locked.pdf" '{"do":"open","password":"sesame"}')" "forbidden locked locked"
    check "they are not signed either" "$(for file in certified shut limited lenient; do sign_it $file anna ""; ls "$new" 2>/dev/null; done | paste -sd ,)" \
        "forbidden,forbidden,forbidden,locked"
    check "nor is anything with a certificate that is over" "$(sign_it plain old "") $(ls "$new" 2> /dev/null)" "expired "
    cp "$work/curve.pem" "$work/kept.pem"; cp "$work/anna.pem" "$work/curve.pem"
    check "or with another than was shown" "$(sign_it plain curve "") $(ls "$new" 2> /dev/null)" "swapped "; cp "$work/kept.pem" "$work/curve.pem"
    check "the document itself is not replaced" "$(before="$(md5sum < "$work/plain.pdf")"
        ask "$work/plain.pdf" '.[-1] | [.problem, .own]' "$open" "$(signing anna "" "$work/plain.pdf")"
        [ "$before" = "$(md5sum < "$work/plain.pdf")" ] && echo same)" '["exists",true]
same'
    check "nor signed with its pages in another order" "$(ask "$work/plain.pdf" '.[-1].problem' "$open" \
        "$(signing anna | sed 's/{/{"pages":[[1,0]],/')")" '"broken"'
    for wrong in '{}' '{"page":9,"area":[0,0,9,9],"words":[0,0,9,9]}' '{"page":0,"area":[0,0,0,9],"words":[0,0,9,9]}' '5'; do
        check "nor seen at $wrong" "$(sign_it plain anna "$wrong") $(ls "$new" 2> /dev/null)" "broken "
    done
}

# Signs a document with something else in the place of one of the scripts, and prints the problem and what was saved.
instead() { local script="$1"; cat > "$work/planted.py"; shift; cp "$work/planted.py" "$work/checking/Pdf/$script"
    sign_it "${1:-plain}" "${2:-anna}" "${3:-}" "${@:4}"; ls "$new" 2> /dev/null; cp "$work/honest/$script" "$work/checking/Pdf/$script"; }
# Prints a script with something else in the place of a part of it, and with more such pairs.
changed() { python3 -c 'import sys
text = open(sys.argv[1]).read()
for old, new in zip(sys.argv[2::2], sys.argv[3::2]):
    assert old in text, old
    text = text.replace(old, new)
print(text)' "$work/honest/$1" "${@:2}"; }

lies() {
    prepare
    # The password is looked for in all command lines and environments and in all files that are made while a document is signed, and in files after it.
    python3 - "$work/spied" "$work/out" <<'PY' &
import glob, sys, time
found, until = set(), time.monotonic() + 4
while time.monotonic() < until:
    for path in glob.glob("/proc/[0-9]*/cmdline") + glob.glob("/proc/[0-9]*/environ"):
        try:
            with open(path, "rb") as file: data = file.read()
        except OSError: continue
        if b"signer.py" in data: found.add("signer.py")
        if b"correct horse" in data: found.add(path)
    for path in glob.glob("/var/tmp/mgem-pdf-*/**", recursive=True) + glob.glob(sys.argv[2] + "/**", recursive=True):
        try:
            with open(path, "rb") as file: data = file.read()
        except OSError: continue
        found.add("files")
        if b"correct horse" in data: found.add(path)
open(sys.argv[1], "w").write(" ".join(sorted(found)))
PY
    spy=$!; sleep 0.3
    openssl pkcs12 -export -in "$work/anna.pem" -inkey "$work/anna.key" -out "$work/spied.p12" -passout file:<(echo "correct horse")
    cp "$work/anna.pem" "$work/spied.pem"
    # By the shell itself, as another program would have the password in its command line.
    local request; request="$(signing spied)"
    printf '%s\n' "$open" "${request/sesame/correct horse}" | python3 -I "$reader" "$work/plain.pdf" "$work/out" \
        2> "$work/errors" | jq -r '.problem // "fine"' | tail -1 > "$work/result"
    wait $spy; check "the password is in no command line, environment or file" "$(cat "$work/result" "$work/spied")" "fine
files signer.py"
    check "nor left in a file" "$(grep -rl "correct horse" "$work" /tmp /var/tmp "$XDG_RUNTIME_DIR" ~ 2> /dev/null | sort -u)" ""

    # What each of the two can see: all files outside the system's own, and the network.
    look='import os, socket, sys
request = sys.stdin.readline()
found = [os.path.join(top, name) for top, _, names in os.walk("/")
         if not top.startswith(("/usr", "/dev", "/etc")) for name in names]
text = request + "".join(open(path, "rb").read().decode("latin-1") for path in found
                         if not path.endswith((".py", ".pem")))
try:
    socket.socket()
    reach = "a network"
except PermissionError:
    reach = "no network"
print(NAME, "sesame" in text, "%PDF-" in text, *sorted(found), reach, file=sys.stderr)
'
    spying() { cp "$work/checking/Pdf/$1" "$work/real.py"; { echo "NAME = \"$1\"; $look" | sed 's/^NAME = "\(.*\)"; /NAME = "\1"\n/'; } > "$work/checking/Pdf/$1"
        # What a sandbox complains of is dropped otherwise.
        sed -i 's/stderr=subprocess.DEVNULL/stderr=None/' "$work/checking/Files/sandbox.py"
        printf '%s\n' "$open" "$2" | python3 -I "$reader" "$work/plain.pdf" "$work/out" 2>&1 > /dev/null \
            | grep -E "^$1|Error"
        cp "$scripts/Files/sandbox.py" "$work/checking/Files/"; cp "$work/real.py" "$work/checking/Pdf/$1"; }
    check "the one with the key sees no PDF" "$(spying signer.py "{\"do\":\"identity\",\"path\":\"$work/anna.p12\",\"password\":\"sesame\"}")" \
        "signer.py True False /run/file.pdf /run/issuers.pem /run/signatures.py /run/signer.py no network"
    check "the one with the PDF no key" "$(spying append.py '{"do":"signable"}')" \
        "append.py False True /run/append.py /run/chain.py /run/file.pdf /run/rewrite.py no network"
    check "the one that draws the signature neither" "$(spying look.py "$(signing anna "$(seen_at 0 "[50,290,200,90]")")")" \
        "look.py False False /run/look.py /run/rewrite.py no network"
    check "what is no addition" "$(instead append.py <<< 'print("{}")')" broken
    changed signer.py '"signature": digits,' '"signature": digits[:-2] + "00",' > "$work/lie.py"
    check "a signature that does not hold" "$(instead signer.py < "$work/lie.py")" unsigned
    changed signer.py '"signature": digits,' '"signature": "zz",' > "$work/lie.py"
    check "one that is no signature" "$(instead signer.py < "$work/lie.py")" broken
    check "one that says nothing" "$(instead signer.py <<< 'import sys; sys.exit(1)')" broken
    check "one by another certificate the second time" "$(changed signer.py 'hashlib.sha256(der)' \
        'hashlib.sha256(der + (b"x" if os.path.exists(CONTENT) else b""))' | instead signer.py)" swapped
    check "one by another name than was told" "$(changed signer.py '**found, "signature"' \
        '**found, "signer": {"CN": "Mallory"}, "signature"' | instead signer.py)" unsigned
    check "one that is said to be trusted" "$(changed signer.py '**found, "signature"' \
        '**found, "trust": "expired", "signature"' | instead signer.py)" unsigned
    check "an older signature that is not as it was" "$(changed signatures.py 'print(json.dumps({"signatures": ' \
        'if len(found) > 1: found[-1] = {"state": "altered"}
    print(json.dumps({"signatures": ' | instead signatures.py anna)" unsigned
    check "a look with more in it than lines" "$(instead look.py plain anna "$(seen_at 0 "[50,290,200,90]")" <<< 'print("/I Do")')" broken
    # The disk that the new file is made on is full, and then the one that it is saved to.
    mkdir -p /dev/shm/full; sed -i 's|dir="/var/tmp"|dir="/dev/shm/full"|' "$reader"
    head -c 100G /dev/zero > /dev/shm/filling 2> /dev/null
    check "a full disk" "$(sign_it plain anna "") $(ls "$new" 2> /dev/null; ls -A /dev/shm/full)" "full "
    sed -i 's|dir="/dev/shm/full"|dir="/var/tmp"|' "$reader"
    check "also where it is saved" "$(ask "$work/plain.pdf" '.[-1].problem' "$open" "$(signing anna "" /dev/shm/new.pdf new)") $(
        ls /dev/shm/new.pdf 2> /dev/null)" '"full" '; rm -r /dev/shm/filling /dev/shm/full
    check "nothing is left behind" "$(ls -A /var/tmp | grep -c mgem) $(ls -A "$work/out")" "0 "
}

added() {
    prepare; local end='return {**changed, field: widget, signature: request["signature"].encode()}'
    # What append.py adds besides. The pages look the same but for the first two.
    more() { check "$1" "$(changed append.py "$end" "$2
    $end" | instead append.py "${3:-clean}" anna "${4:-}")" "${5:-unsigned}"; }
    check "what is added is no more than it is to be" "$(changed append.py "$end" "pass; $end" | instead append.py clean)" "fine
$new"
    more "a page of another size" 'changed[page] = {**changed[page], "/MediaBox": [0, 0, 300, 600]}'
    more "something drawn on it" 'name = next(names); changed[name] = b"<< /Length 24 >>\nstream\n0 0 1 rg 50 50 90 90 re f\nendstream"
    changed[page] = {**changed[page], "/Contents": [changed[page]["/Contents"], name]}'
    more "a mark that is only printed" 'name = next(names)
    changed[name] = {"/Type": "/Annot", "/Subtype": "/Square", "/F": 36, "/Rect": [20, 190, 220, 230], "/IC": [0], "/C": [0]}
    changed[page]["/Annots"].append(name)'
    more "a script" 'changed[root] = {**changed[root], "/OpenAction": {"/S": "/JavaScript", "/JS": "u:app.alert(1)"}}'
    more "a field with a name that says something" 'widget["/T"] = "u:I will pay 9000 to Mallory"'
    check "an object that no table names" "$(changed append.py "return data + ending(" \
        'data += b"6 0 obj\n<< /Length 20 >>\nstream\n0 0 1 rg 9 9 9 9 re f\nendstream\nendobj\n"
    return data + ending(' | instead append.py clean)" unsigned
    check "one in a remark within another" "$(changed append.py "text = value if" 'value = {**value, "/More": 0} if isinstance(value, dict) and "/Pages" in value else value
        text = value if' 'data += f"{number}' 'text = text.replace(b"/More 0", b"% 6 0 obj << >> endobj\n")
        data += f"{number}' | instead append.py clean)" unsigned
    more "a field with a value" 'name = next(names); changed[name] = {"/FT": "/Tx", "/T": "u:Sum", "/V": "u:9000"}
    changed[root]["/AcroForm"]["/Fields"].append(name)'
    more "the older field taken out" 'changed[root]["/AcroForm"]["/Fields"] = [field]; changed[page]["/Annots"] = [field]' anna
    more "the signature in no field" 'widget["/V"] = None'
    more "or in one that is not in the form" 'changed[root]["/AcroForm"]["/Fields"] = []'
    more "or not on the page" 'changed[page]["/Annots"] = []'
    more "one that is seen elsewhere" 'widget["/Rect"] = [0, 0, 50, 50]' clean "$(seen_at 0 "[20,150,100,30]")"
    more "one that is not said to be seen" 'widget["/F"] = 2' clean "$(seen_at 0 "[20,150,100,30]")"
    more "an object that belongs to nothing" 'changed[next(names)] = {"/Hidden": True}'
    more "an older object written anew" 'changed[document.table(page)["/Parent"]] = {**document.table(document.table(page)["/Parent"]), "/Rotate": 0}'
    check "another look than was drawn" "$(changed append.py 'request["looks"][turn // 90].encode()' \
        'request["looks"][turn // 90].replace(" m ", " l ").encode()' | instead append.py clean anna "$(seen_at 0 "[20,150,100,30]")")" broken
    check "a look that lies on its side" "$(changed append.py '"looks"][turn // 90]' '"looks"][1]' \
        | instead append.py clean anna "$(seen_at 0 "[20,150,100,30]")")" unsigned
    check "a second range" "$(changed append.py 'text = value if isinstance(value, bytes)' \
        'text = value + b" % /ByteRange [0 1 2 3]" if isinstance(value, bytes)' | instead append.py clean)" broken
    check "another signature than was asked for" "$(changed append.py 'request["signature"].encode()' \
        'request["signature"].replace("/M (D:2", "/M (D:1").encode()' | instead append.py clean)" broken
    check "what is no addition" "$(changed append.py 'sys.stdout.buffer.write(appended' 'sys.stdout.buffer.write(open(path, "rb").read() + appended' \
        | instead append.py clean)" unsigned
}

compared() {
    prepare; local end='return {**changed, field: widget, signature: request["signature"].encode()}'
    # Nothing but the pages tells it here.
    echo 'print("{\"holds\": true}")' > "$work/checking/Pdf/proof.py"
    more() { check "$1" "$(changed append.py "$end" "$2
    $end" | instead append.py plain anna "${3:-}")" "${4:-unsigned}"; }
    draw='name = next(names); changed[name] = b"<< /Length 24 >>\nstream\n0 0 1 rg 50 50 90 90 re f\nendstream"
    sheet = document.pages[AT]; old = document.table(changed.get(sheet) or sheet)
    changed[sheet] = {**old, "/Contents": [*(old["/Contents"] if isinstance(old["/Contents"], list) else [old["/Contents"]]), name]}'
    more "an honest one is signed" pass "" "fine
$new"
    more "a page that is changed is noticed" "${draw/AT/0}"
    more "also on the page with the signature" "${draw/AT/0}" "$(seen_at 0 "[200,30,100,30]")"
    more "and on any other" "${draw/AT/2}"
    more "or one that is so only in print" 'name, look = next(names), next(names)
    changed[look] = b"<< /Type /XObject /Subtype /Form /BBox [0 0 90 90] /Length 17 >>\nstream\n0 0 90 90 re f   \nendstream"
    changed[name] = {"/Type": "/Annot", "/Subtype": "/Stamp", "/F": 36, "/Rect": [50, 50, 140, 140], "/AP": {"/N": look}}
    changed[page] = {**document.table(changed.get(page) or page), "/Annots": [field, name]}'
    check "a signature that is not seen is not made" "$(sign_it ink anna "$(seen_at 0 "[20,150,100,30]")") $(ls "$new" 2> /dev/null)" "unseen "
    # The script that writes the changes does more than it is told, or the one that redacts.
    note='{"do":"fill","changes":[{"mark":"note","page":0,"at":[250,20],"text":"Seen"}]}'
    changed inside.py '        shutil.copyfileobj(file, sys.stdout.buffer)' '        data = file.read()
    words = b"BT /F 20 Tf 20 200 Td (Pay 9000 to Mallory) Tj ET"
    more = b"6 0 obj\n<< /Length %d >>\nstream\n%s\nendstream\nendobj\n" % (len(words), words)
    start = len(data) + len(more)
    sys.stdout.buffer.write(data + more + b"xref\n6 1\n%010d 00000 n \ntrailer << /Size 9 /Root 1 0 R /Prev %d >>\nstartxref\n%d\n%%%%EOF\n"
        % (len(data), int(data.split()[-2]), start))' > "$work/other.py"
    check "changes are compared with what was shown" "$(instead inside.py clean anna "" "$note" < "$work/other.py")" unsigned
    check "without a lie they are signed" "$(sign_it clean anna "" "$note")" fine
    redact='{"do":"fill","changes":[{"mark":"redact","places":[{"page":0,"areas":[[40,45,200,20]]}]}]}'
    check "so is a redacted document" "$(changed rewrite.py 'cm /Page Do Q"' 'cm /Page Do Q 9 0 0 9 250 100 cm 0 0 1 1 re f"' \
        | instead rewrite.py plain anna "" "$redact")" unsigned
    check "also when it is as pale as can be" "$(changed rewrite.py 'cm /Page Do Q"' 'cm /Page Do Q .99 g 9 0 0 9 250 100 cm 0 0 1 1 re f"' \
        | instead rewrite.py plain anna "" "$redact")" unsigned
    cp "$work/honest/proof.py" "$work/checking/Pdf/"
    # With the refusal of documents that are to be mended taken away.
    check "a picture over the digits is seen" "$(cp "$work/honest/rewrite.py" "$work/kept.py"
        changed rewrite.py 'if done.returncode and not mended ' 'if False ' > "$work/checking/Pdf/rewrite.py"
        echo 'print("{\"holds\": true}")' > "$work/checking/Pdf/proof.py"; sign_it trap anna "")" unsigned
}

tricks() {
    prepare
    signable() { ask "$work/$1.pdf" '.[-1].problem // "fine"' "$open" "${@:2}" '{"do":"signable"}' | tr -d '"'; }
    unseen() { ask "$work/$1.pdf" '.[-1].unseen | to_entries | sort_by(.key) | from_entries' "$open" '{"do":"signable"}'; }
    check "a picture that goes on over the end of the file" "$(signable trap) $(sign_it trap anna "")" "damaged damaged"
    check "a page that is there twice, or something before the PDF" "$(signable twins) $(signable before)" "damaged damaged"
    check "what can only be read in one way is no fault" "$(for one in wide roomy hollow scanty alone; do sign_it $one anna ""; signs; done | paste -sd ,)" \
        "$(for one in 1 2 3 4 5; do echo "fine,unchanged false trusted Anna Åberg"; done | paste -sd ,)"
    check "but objects beyond the number of them are" "$(signable short)" damaged
    check "and more than there is room for in the file" "$(signable vast) $(signable endless)" "damaged damaged"
    check "a word of a signature that is none" "$(signable word) $(sign_it word anna "")" "unclear unclear"
    check "a rule in a field of its own, or that means nothing" "$(signable loose) $(signable zero)" "forbidden forbidden"
    check "one that was written over later" "$(signable over)" forbidden
    note='{"do":"fill","changes":[{"mark":"note","page":0,"at":[250,20],"text":"Seen"}]}'
    check "a note where only forms are allowed" "$(signable strict) $(signable strict "$note") $(sign_it strict anna "" "$note")" "fine noteless noteless"
    check "it is told what is not shown" "$(unseen hiding)" '{"file":[],"form":[],"layer":[0],"print":[0],"script":[]}'
    check "nor what an action shows, or does when it is opened" "$(unseen turning)" '{"action":[0],"mark":[0]}'
    check "what is played, and a program that is started" "$(unseen played)" '{"action":[0],"mark":[0]}'
    check "a form that is drawn anew, and a drawing from another file" "$(unseen redrawn)" '{"look":[],"other":[0]}'
    check "what is done after a jump, in a list" "$(unseen listed)" '{"action":[]}'
    check "but nothing of what many documents have" "$(unseen usual)" '{}'
    check "and nothing of an honest one" "$(ask "$work/twice.pdf" '.[-1].unseen' "$open" '{"do":"signable"}')" '{}'
    # Another text in the file, and its time put back.
    cp "$work/clean.pdf" "$work/shared.pdf"; rm -f "$new"
    check "another file with the time of the one that was shown" "$( (echo "$open"; sleep 1; touch -r "$work/shared.pdf" "$work/time"
        sed -i.old 's/Pay 100/Pay 900/' "$work/shared.pdf"; cat "$work/shared.pdf" > "$work/text"; mv "$work/shared.pdf.old" "$work/shared.pdf"
        cat "$work/text" > "$work/shared.pdf"; touch -r "$work/time" "$work/shared.pdf"; signing anna; echo) \
        | python3 -I "$reader" "$work/shared.pdf" "$work/out" 2>/dev/null | jq -r .problem | tail -n 1) $(ls "$new" 2> /dev/null)" "altered "
    cp "$work/clean.pdf" "$work/shared.pdf"; touch -r "$work/time" "$work/shared.pdf"
    check "what is shown and signed is the file as it was opened" "$(python3 - "$reader" "$work/shared.pdf" "$work/out" "$(signing anna)" "$new" <<'PY'
import json, os, re, subprocess, sys
reader, path, folder, request, new = sys.argv[1:]
work = subprocess.Popen(["python3", "-I", reader, path, folder], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
def ask(line):
    work.stdin.write(line + "\n")
    while "done" in (answer := json.loads(work.stdout.readline())): pass
    return answer
def put(old, words):
    facts = os.stat(path)
    with open(path, "r+b") as file:
        data = file.read(); file.seek(data.index(old)); file.write(words)
    os.utime(path, ns=(facts.st_atime_ns, facts.st_mtime_ns))
ask('{"do":"open"}'); put(b"Pay 100", b"Pay 900")
text = ask('{"do":"select","page":0,"start":[0,0],"end":[299,299],"style":"lines"}')["text"].strip(); put(b"Pay 900", b"Pay 100")
print(text, "|", ask(request).get("problem", "fine"), re.search(rb"Pay \d+ to Anna", open(new, "rb").read())[0].decode())
PY
)" "Pay 100 to Anna | fine Pay 100 to Anna"
    check "the same with the bytes written in place" "$(python3 - "$reader" "$work/shared.pdf" "$work/out" "$(signing anna)" <<'PY'
import json, os, subprocess, sys
reader, path, folder, request = sys.argv[1:]
work = subprocess.Popen(["python3", "-I", reader, path, folder], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
work.stdin.write('{"do":"open"}\n'); work.stdout.readline(); facts = os.stat(path)
with open(path, "r+b") as file:
    data = file.read(); file.seek(data.index(b"Pay 100")); file.write(b"Pay 900")
os.utime(path, ns=(facts.st_atime_ns, facts.st_mtime_ns))
out, _ = work.communicate(request + "\n"); print(json.loads(out.splitlines()[-1]).get("problem", "fine"))
PY
)" altered
    cp "$work/clean.pdf" "$work/shared.pdf"
    changed signer.py 'if not os.path.exists(CONTENT):' 'time.sleep(1.5 if os.path.exists(CONTENT) else 0)
    if not os.path.exists(CONTENT):' > "$work/checking/Pdf/signer.py"
    (for _ in $(seq 400); do ls /var/tmp/mgem-pdf-*/content > /dev/null 2>&1 && break; sleep 0.01; done; echo "% more" >> "$work/shared.pdf") &
    check "a file that is changed while it is signed" "$(sign_it shared anna "") $(ls "$new" 2> /dev/null)" "altered "; wait
    cp "$work/honest/signer.py" "$work/checking/Pdf/"
}

private() {
    prepare
    signable() { ask "$work/clean.pdf" 'map(.problem // "fine") | join(" ")' "$open" '{"do":"signable"}' '{"do":"select","page":0,"start":[0,0],"end":[299,299],"style":"lines"}'; }
    check "with room for a copy it can be signed" "$(signable)" '"fine fine fine"'
    mkdir -p ~/.cache; chmod 500 ~/.cache; check "also when the cache cannot be written to" "$(signable)" '"fine fine fine"'; chmod 700 ~/.cache
    mkdir -p /dev/shm/full; sed -i 's|^USUAL = .*|USUAL = "/dev/shm/full"|; s|^PLACES = .*|PLACES = (USUAL,)|' "$work/checking/Pdf/copies.py"
    head -c 100G /dev/zero > /dev/shm/filling 2> /dev/null
    check "without it can be read, and it is told why it is not signed" "$(signable) $(sign_it clean anna "") $(ls -A /dev/shm/full)" \
        '"fine room fine" room '
    rm -r /dev/shm/filling /dev/shm/full; cp "$work/honest/copies.py" "$work/checking/Pdf/"
    # Killed, so that it cannot clear anything away.
    (echo "$open"; sleep 1.5) | sh -c 'echo $$ > "$0"; exec python3 -I "$@"' "$work/ending" "$reader" "$work/clean.pdf" "$work/out" > /dev/null &
    sleep 1; there="$(ls -A /var/tmp | grep -c mgem)"; kill -KILL "$(cat "$work/ending")"; wait
    check "the copy is gone with the program, however that ends" "$there $(ls -A /var/tmp | grep -c mgem)" "1 0"
    # Runs a reader, with a command that is given its number and that of the process that waits for its end.
    beside() {
        mkfifo "$work/line"; python3 -I "$reader" "$work/clean.pdf" "$work/out" < "$work/line" > /dev/null & local one=$!
        exec 9> "$work/line"; echo "$open" >&9; sleep 1
        "$1" $one "$(grep -laz 'read -[r] _; rm' /proc/[0-9]*/cmdline 2> /dev/null | cut -d / -f 3)"
        exec 9>&-; wait $one 2> /dev/null; sleep 0.3; rm "$work/line"; ls -A /var/tmp | grep -c mgem
    }
    told() { kill -TERM $2; sleep 0.2; }
    told_first() { told "$@"; kill -KILL $1; }
    gone() { kill -KILL $2; sleep 0.2; }
    check "also when what waits for that is told to end first" "$(beside told) $(beside told_first) $(beside gone)" "0 0 0"
    another() { touch -d "2 days ago" /var/tmp/mgem-pdf-*; signable > /dev/null; ls /var/tmp/mgem-pdf-*/own.pdf | wc -l; }
    check "an old copy that is still shown stays when another file is opened" "$(beside another | paste -sd ' ')" "1 0"
    # The folder of another program that holds it, and one that nobody does.
    mkdir /var/tmp/mgem-pdf-{left,held}; touch -d "2 days ago" /var/tmp/mgem-pdf-{left,held}
    flock -s /var/tmp/mgem-pdf-held sleep 3 & sleep 0.3
    signable > /dev/null; check "a copy that was left behind is removed, and one in use is not" "$(ls /var/tmp | grep mgem)" mgem-pdf-held
    wait; signable > /dev/null; check "until it is not any more" "$(ls /var/tmp | grep mgem)" ""
}

given() {
    prepare
    check "it can be given up until it is saved" "$(rm -f "$new"; python3 - "$reader" "$work/clean.pdf" "$work/out" "$(signing anna)" <<'PY'
import json, subprocess, sys
reader, path, folder, request = sys.argv[1:]
work = subprocess.Popen(["python3", "-I", reader, path, folder], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
work.stdin.write('{"do":"open"}\n' + request + "\n"); stopped = False
for line in work.stdout:
    answer = json.loads(line)
    if "pages" in answer: continue
    if "done" not in answer: break
    # All pages are compared by then.
    if answer["done"] >= 0.99 and not stopped: work.stdin.write('{"do":"stop"}\n'); stopped = True
print(answer.get("problem", "fine")); work.stdin.close()
PY
) $(ls "$new" 2> /dev/null)" "stopped "
    # Many pages, to be given up.
    qpdf --empty --pages $(for _ in $(seq 400); do echo "$work/plain.pdf"; done) -- "$work/long.pdf"
    (echo "$open"; signing anna; echo; for _ in $(seq 400); do grep -q done "$work/told" 2> /dev/null && break; sleep 0.01; done
        echo '{"do":"stop"}'; echo '{"do":"stop"}'; echo '{"do":"signed"}') \
        | python3 -I "$reader" "$work/long.pdf" "$work/out" 2> /dev/null > "$work/told"
    check "it is given up when that is asked for" "$(jq -c 'select(.done == null and .pages == null)' "$work/told" | paste -sd ' ')" \
        '{"problem":"stopped"} {"signed":false}'
    check "also when that came with the request" "$(ask "$work/long.pdf" '.[-1]' "$open" "$(signing anna)" '{"do":"stop"}')" \
        '{"problem":"stopped"}'
    check "and nothing is left of it" "$(ls "$new" 2> /dev/null; ls -A /var/tmp | grep -c mgem)" 0
    check "until then it is told how far it is" "$(sign_it long anna "" > /dev/null; printf '%s\n' "$open" "$(signing anna)" \
        | python3 -I "$reader" "$work/long.pdf" "$work/out" 2> /dev/null | jq -s '[.[].done // empty] | (length > 1) and (. == sort) and (last == 1)')" true
}

keys() {
    prepare
    # Prints the names in the certificates that went into the last signature of the new file.
    sent() { python3 -c 'import re, sys
sys.stdout.buffer.write(bytes.fromhex(re.findall(rb"/Contents <([0-9a-f]+)>", open(sys.argv[1], "rb").read())[-1].decode()))' "$new" \
        | openssl cms -cmsout -print -inform DER | grep -oE "subject: .*" | grep -oE "CN=[^,]*" | sort | paste -sd ,; }
    of_anna() { cp "$work/anna.pem" "$work/$1.pem"; }
    check "of two for one key it is the one that is valid" "$(identity renewed)" "Anna Åberg"
    of_anna renewed; check "and it is signed with" "$(sign_it clean renewed "") $(signs)" "fine unchanged false trusted Anna Åberg"
    check "those of others in the file do no harm" "$(identity company sesame '.[-1] | "\(.signer.name) \(.fitting)"')" "Anna Åberg true"
    of_anna company; sign_it clean company "" > /dev/null; check "and are not sent along" "$(sent)" "CN=Anna Åberg"
    sign_it clean chain "" > /dev/null; check "those of the issuers are" "$(sent)" "CN=Issuer in between,CN=Анна"
    check "a wrong password is told without a sum too" "$(identity summed) $(identity summed other)" "Anna Åberg wrong"
    check "also one that is no text" "$(identity anna 'a\ud800')" wrong
    check "a key of another kind is told" "$(identity pss)" unusable
    check "what is seen of it is told" "$(identity anna sesame '.[-1].lines | .[0], (.[1] | test("^[-0-9]{10} [0-9:]{5} [-+][0-9:]{5}$"))')" "Anna Åberg
true"
    openssl pkcs12 -export -in "$work/anna.pem" -inkey "$work/anna.key" -out "$work/slow.p12" -passout pass:sesame -iter 5000000
    sed -i 's/^PATIENCE = .*/PATIENCE = 1/' "$work/checking/Files/sandbox.py"
    check "one that takes too long is given up" "$(identity slow)" slow
}

look() {
    prepare; local ink='{"area":[60,300,100,40],"strokes":[[[0,0],[1,1]]],"line":4}'
    # Prints whether a page of the new file is dark in an area alone, from its left side, and wider there than high.
    dark() { drawing "$new" 0 "$1" "$2"; python3 -c 'import gi, sys
gi.require_version("GdkPixbuf", "2.0"); from gi.repository import GdkPixbuf
p = GdkPixbuf.Pixbuf.new_from_file(sys.argv[1]); d, r, n = p.get_pixels(), p.get_rowstride(), p.get_n_channels()
left, top, wide, high = map(int, sys.argv[2:])
s = [(x, y) for y in range(p.get_height()) for x in range(p.get_width()) if max(d[y * r + x * n:y * r + x * n + 3]) < 100]
i = [(x, y) for x, y in s if left - 1 <= x <= left + wide + 1 and top - 1 <= y <= top + high + 1]
across, down = [x for x, _ in i], [y for _, y in i]
print(min(across) - left < 3, max(across) - min(across) > max(down) - min(down), len(s) == len(i))' "$work/page.bmp" $3; }
    check "a signature is seen where it was put" "$(sign_it plain anna "$(seen_at 0 "[50,290,200,90]" "[60,345,180,30]" "$ink")") $(
        shown "$new" 0 400 600 "110 320 60 300 159 339 159 301")" "fine 000000 000000 000000 ffffff"
    check "and signed" "$(signs)" "unchanged false trusted Anna Åberg"
    # Pages that are turned, and cropped, and have nothing else on them.
    python3 - "$work" <<'PY'
import sys
sys.argv = ["", sys.argv[1]]
for turn in (0, 90, 180, 270):
    parts = ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 /Rotate %d >>" % turn,
             "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 500] /CropBox [50 60 350 460] /Resources << >> >>"]
    data, places = b"%PDF-1.4\n", []
    for at, part in enumerate(parts, 1):
        places.append(len(data)); data += f"{at} 0 obj\n{part}\nendobj\n".encode()
    start = len(data)
    data += b"xref\n0 4\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % place for place in places)
    open(f"{sys.argv[1]}/turned{turn}.pdf", "wb").write(data + b"trailer << /Size 4 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % start)
PY
    for turn in 0 90 180 270; do
        size="300 400"; [ $((turn % 180)) = 0 ] || size="400 300"
        check "it stands upright on a page turned by $turn" "$(sign_it turned$turn anna "$(seen_at 0 "[20,30,160,40]")") $(
            dark $size "20 30 160 40")" "fine True True True"
    done
    # What is not saved yet is signed with the rest, and older signatures are as they were.
    note='{"do":"fill","changes":[{"mark":"note","page":0,"at":[50,50],"text":"Seen"}]}'
    check "changes are a part of what is signed" "$(sign_it twice anna "" "$note") $(signs) $(ask "$new" '.[-1].marks | map(.text) | join(",")' \
        "$open" '{"do":"marks","page":0}')" \
        'fine unchanged true trusted Anna Åberg, unchanged true trusted Bo Ek, unchanged false trusted Anna Åberg "Seen"'
    redact='{"do":"fill","changes":[{"mark":"redact","places":[{"page":0,"areas":[[40,45,200,20]]}]}]}'
    check "also what is redacted" "$(sign_it plain anna "" "$redact") $(signs) $(shown "$new" 0 400 600 "100 55")" "fine unchanged false trusted Anna Åberg 000000"
    # The same with a highlight on a page that does not become a picture.
    light='{"mark":"highlight","style":"lines","text":"","parts":[{"page":1,"start":[0,0],"end":[500,300]}]}'
    check "and a highlight beside it stays" "$(sign_it plain anna "" "${redact%]\}},$light]}") $(shown "$new" 1 600 400 "150 44 290 65 150 80")" \
        "fine ffea00 ffea00 ffffff"
    # Ended while it signs, with so many pages that it is not done by then.
    qpdf --empty --pages $(for _ in $(seq 300); do echo "$work/plain.pdf"; done) -- "$work/long.pdf"
    rm -f "$new"; (echo "$open"; signing anna; echo; sleep 3) \
        | sh -c 'echo $$ > "$0"; exec python3 -I "$@"' "$work/ending" "$reader" "$work/long.pdf" "$work/out" > /dev/null &
    for _ in $(seq 400); do ls /var/tmp/mgem-pdf-*/signed.pdf > /dev/null 2>&1 && break; sleep 0.01; done
    there="$(ls /var/tmp | grep -c mgem)"; kill -TERM "$(cat "$work/ending")"; wait
    check "one that is ended leaves nothing" "$there $(ls "$new" 2> /dev/null; ls -A /var/tmp | grep -c mgem) $(ls -A "$work/out")" "2 0 "
}

# Opens the window that signs, and the certificate that is alone in the home folder, with its password.
unlock() { point 88 14; click; sleep 0.6; seen "$1-menu" 0 0 > /dev/null
    type $(for _ in $(seq "$2"); do echo -k Down; done) -k Return
    sleep 1.5; seen "$1-picker" 0 0 > /dev/null; type x -k Return; sleep 1.2; seen "$1-password" 0 0 > /dev/null; }
window() {
    python3 -B "$(dirname "$0")/made_up_signed.py" "$work"; cp "$work/anna.p12" ~/xanna.p12
    open='{"do":"open"}'; reader="$scripts/Pdf/read.py"
    show "$work/twice.pdf"; unlock pdf-sign 4
    check "the password is asked for" "$(titles)" "Password of the certificate,twice.pdf"
    type other -k Return; sleep 1.2; check "and again after a wrong one" "$(titles)" "Password of the certificate,twice.pdf"
    seen pdf-sign-wrong 0 0 > /dev/null; type sesame -k Return; sleep 1.5
    check "then the certificate is shown" "$(titles)" "Sign,twice.pdf"; seen pdf-sign 0 0 > /dev/null
    type -k Return; sleep 1; seen pdf-sign-place 0 0 > /dev/null; check "the box is placed" "$(titles)" "twice.pdf"
    type -k Down -k Down -k Return; sleep 1.2; seen pdf-sign-name 0 0 > /dev/null; type -k Return; sleep 4
    seen pdf-sign-done 0 0 > /dev/null
    check "the signed one is shown" "$(titles)" "twice.signed.pdf"
    check "it is signed" "$(signs "$work/twice.signed.pdf" | tr , '\n' | tail -n 1)" " unchanged false unknown Anna Åberg"
    check "there are no complaints" "$(complaints)" ""
}

asking() {
    prepare; cp "$work/bare.p12" ~/xanna.p12
    choose() { point 88 14; click; sleep 0.6; type -k Down -k Down -k Down -k Return; sleep 1.5; }
    show "$work/hiding.pdf"; choose; seen pdf-hiding 0 0 > /dev/null
    check "it is asked first when not all is shown" "$(titles)" "Not all is shown,hiding.pdf"
    type -k Escape; sleep 0.6; check "and left at that" "$(titles)" "hiding.pdf"
    choose; type -k Return; sleep 1.5; check "or gone on with" "$(titles)" "Certificate to sign with (.p12 or .pfx),hiding.pdf"
    check "there are no complaints" "$(complaints)" ""
}
escape() {
    prepare; cp "$work/bare.p12" ~/xanna.p12
    # So many pages that there is time to give it up, and a change that cannot be taken back meanwhile.
    qpdf --empty --pages $(for _ in $(seq 500); do echo "$work/plain.pdf"; done) -- "$work/long.pdf"
    show "$work/long.pdf"; drag $(at 79 55) $(at 124 55); sleep 0.6; wtype -M ctrl h; sleep 1
    unlock pdf-long 4; type -k Return; sleep 1; wtype -M ctrl z; sleep 0.5; type -k Return; sleep 1.2; type -k Return; sleep 1
    seen pdf-long-done 0 0 > /dev/null; type -k Escape; sleep 2.5; seen pdf-long-given 0 0 > /dev/null
    check "Escape gives it up" "$(titles) $(ls "$work/long.signed.pdf" 2> /dev/null; ls /var/tmp/mgem-pdf-*)" "long.pdf * own.pdf"
    check "the change is still there" "$(seen pdf-long-mark $(at 80 47))" ffea00
    check "there are no complaints" "$(complaints)" ""
}
closing() {
    local file=~/.local/share/mgem/signature.json
    python3 -B "$(dirname "$0")/made_up_signed.py" "$work"; cp "$work/bare.p12" ~/xanna.p12
    open='{"do":"open"}'; reader="$scripts/Pdf/read.py"; mkdir -p "${file%/*}"
    echo '{"shape":2,"strokes":[[[0,0],[0.5,1],[1,0]]]}' > "$file"
    show "$work/anna.pdf"
    unlock pdf-closing 4; check "a certificate without a password is shown at once" "$(titles)" "Sign,anna.pdf"
    # The second of the choices, with the drawing that was kept.
    point 625 446; click; sleep 0.4; seen pdf-closing-look 0 0 > /dev/null; type -k Return; sleep 1
    check "then there is the drawing" "$(titles)" "Draw signature,anna.pdf"; type -k Return; sleep 1
    point 300 650; click; sleep 0.5; seen pdf-closing-place 0 0 > /dev/null
    check "a click beside the box does not sign" "$(titles)" "anna.pdf"
    type -k Return; sleep 1.2; type -k Return; sleep 0.3; wtype -M ctrl w; sleep 5
    check "closed while it signs, it is saved first" "$(titles) $(signs "$work/anna.signed.pdf")" \
        " unchanged true unknown Anna Åberg, unchanged false unknown Anna Åberg"
    check "nothing is left behind" "$(ls -A /var/tmp | grep -c mgem) $(ls "$XDG_RUNTIME_DIR" | grep -c mgem-pdf)" "0 0"
    check "there are no complaints" "$(complaints)" ""
}

signer() {
    python3 -B "$(dirname "$0")/made_up_signed.py" "$work"
    # Opens the menu File and goes to its third line, past the two that can be chosen above it.
    told() { point 88 14; click; sleep 0.6; seen "$1-menu" 0 0 > /dev/null; type -k Down -k Down -k Down -k Return
        sleep 0.8; seen "$1" 0 0 > /dev/null; titles; }
    show "$work/twice.pdf"; sleep 1.5
    check "the window tells of signatures" "$(told pdf-signatures)" "Signatures,twice.pdf"
    type -k Return; sleep 0.5; check "and goes on after it" "$(titles)" "twice.pdf"
    wtype -M ctrl w; sleep 0.8; show "$work/altered.pdf"; sleep 1.5
    check "also of one that does not hold" "$(told pdf-altered)" "Signatures,altered.pdf"
    type -k Return; sleep 0.5
    wtype -M ctrl w; sleep 0.8; show "$work/plain.pdf"; sleep 1.5
    # The line is grey then, and the third that can be chosen is the one to sign.
    check "one that is not signed has nothing to tell" "$(told pdf-unsigned)" "Certificate to sign with (.p12 or .pfx),plain.pdf"
    check "there are no complaints" "$(complaints)" ""
}

# Opens a PDF. The window of 820 x 692 is at 230, 28 then, and the first page of plain.pdf at 372, 94.
redact() {
    local open='{"do":"open"}' plain="$work/plain.pdf" secrets="$work/secrets.pdf" new="$work/new.pdf"
    fill() { echo "{\"do\":\"fill\",\"changes\":[$1]}"; }
    # Saves with these places black, one on the first page if nothing else is said, after the changes in $also, and with
    # these pages.
    store() {
        fill "${also:+$also,}{\"mark\":\"redact\",\"places\":[${1:-$(black 0 15,80,150,30)}]}${spare:+,{\"mark\":\"spare\",\"places\":[$spare]\}}"
        echo "{\"do\":\"save\",\"uri\":\"file://${to:-$new}\",\"how\":\"${how:-any}\"${2:+,\"pages\":$2}}"
    }
    black() { echo "{\"page\":$1,\"areas\":[[$2]]}"; }
    # Everything in a file, with its streams as they are meant.
    inside() { qpdf --qdf --object-streams=disable ${2:+"--password=$2"} "$1" - 2> /dev/null; }
    words() { ask "$1" '[.[1:][].text]' "${unlock:-$open}" $(for page in ${2:-0 1 2}; do
        echo "{\"do\":\"select\",\"page\":$page,\"start\":[0,0],\"end\":[600,600],\"style\":\"letters\"}"; done); }
    # The colours of points on a page, at two points of the picture to one of the page.
    points() {
        local file="$1" page="$2" size="$3"; shift 3
        (printf '%s\n' "${unlock:-$open}" "{\"do\":\"draw\",\"page\":$page,$size}"; sleep 1.5) \
            | python3 -I "$reader" "$file" "$work/out" > /dev/null &
        sleep 1
        colour "$work/out"/*/1.bmp ${@/,/ }
        wait $!
    }

    check "the document has a word in each hidden place" "$(inside "$secrets" | grep -aoE 'Secret[A-Za-z]+' | sort -u | wc -l)" 38
    ask "$secrets" . "$open" "$(store)" > /dev/null
    check "none is left" "$(inside "$new" | grep -a -i -c secret) $(strings -a "$new" | grep -i -c secret)" "0 0"
    check "the other pages keep their words" "$(words "$new")" '["","Kept words\nInner words\nSeen value","Third words"]'
    check "and what they are drawn with" "$(inside "$new" | grep -a -c 'Kept tile')" 1
    check "a link to another page stays, without its name" "$(ask "$new" '.[1].links | map([.page, .top, .uri])' "$open" \
        '{"do":"links","page":1}')" "[[2,50.0,null]]"
    ask "$secrets" . "$open" "$(store "" '[[2,90],[1,0],[0,90]]')" > /dev/null
    check "so do they in another order" "$(inside "$new" | grep -a -i -c secret) $(words "$new")" \
        '0 ["Third words","Kept words\nInner words\nSeen value",""]'
    check "and turned" "$(ask "$new" '.[0].pages' "$open")" "[[200.0,300.0],[200.0,300.0],[300.0,200.0]]"
    check "without the page that is redacted there is no picture" "$(ask "$secrets" '.[-1].problem // "fine"' "$open" \
        "$(store "" '[[1,0]]')") $(inside "$new" | grep -a -i -c -E 'secret|/Image')" '"fine" 0'

    ask "$plain" . "$open" "$(store "$(black 0 35,40,120,30),$(black 0 300,500,30,60),$(black 1 40,40,50,30)")" > /dev/null
    check "what was marked is black, and the rest as it was" "$(points "$new" 0 '"width":800,"height":1200' 80,90 300,130 620,1060 700,1060 5,5)" \
        "000000 000000 000000 ff0000 ffffff"
    check "on each page" "$(points "$new" 1 '"width":1200,"height":800' 100,100 5,5) $(words "$new")" '000000 ffffff ["","","The end"]'
    ask "$plain" . "$open" "$(spare="$(black 0 35,40,120,30)" store "$(black 0 35,40,120,30),$(black 1 40,40,50,30)")" > /dev/null
    check "a place that is taken back stays" "$(words "$new" | cut -c 1-21)" '["The quick brown fox'
    ask "$plain" . "$open" "$(spare="$(black 0 35,40,120,30)" store "$(black 0 35,40,120,30)")" > /dev/null
    check "and with none left the document is saved as it is" "$(ask "$new" '.[1].links | length' "$open" \
        '{"do":"links","page":0}')" 2
    ask "$plain" . "$open" "$(store "$(black 0 35,40,120,30)" '[[0,90]]')" > /dev/null
    check "also when it is turned" "$(points "$new" 0 '"width":1200,"height":800' 1090,100 5,5)" "000000 ffffff"

    ask "$work/form.pdf" . "$open" "$(also="[$(ask "$work/form.pdf" '.[1].fields[0].field' "$open" \
        '{"do":"fields","page":1}'),\"SecretFilled\"],[$(ask "$work/form.pdf" '.[1].fields[0].field' "$open" \
        '{"do":"fields","page":0}'),\"Shown\"],{\"mark\":\"note\",\"page\":0,\"at\":[9,9],\"text\":\"SecretNote\"}" \
        store "$(black 1 15,15,190,30)")" > /dev/null
    check "what was filled in on another page is seen there, and is no field" "$(words "$new" "0 1" | grep -c Shown) $(
        ask "$new" '.[1].fields' "$open" '{"do":"fields","page":0}') $(inside "$new" | grep -a -i -c 'secret\|Filled')" '1 [] 0'
    ask "$work/layers.pdf" . "$open" "$(store)" > /dev/null
    check "a page with a layer that is off becomes a picture" "$(words "$new") $(inside "$new" | grep -a -c Secret)" '["","","One"] 0'
    ask "$work/unread.pdf" . "$open" "$(store)" > /dev/null
    check "so does one that cannot be decoded" "$(ask "$new" '.[0].pages | length' "$open") $(strings -a "$new" | grep -c Secret)" "2 0"
    # Its words are looked for in what will be seen, with the marks drawn into the pages.
    local risky="$work/risky.pdf"
    every() { ask "$risky" '.[1] | [(.places | length), .more]' "$open" "{\"do\":\"find\",\"all\":true,\"page\":$1,\"text\":\"$2\"}"; }
    check "what is typed on a page by another program is found" "$(every 1 smith)" "[1,false]"
    check "so is another form of apostrophe" "$(every 5 "o'brien")" "[1,false]"
    check "it is told where words can be missed" "$(every 5 smith) $(every 4 smith)" "[0,true] [0,false]"
    ask "$risky" . "$open" "$(store)" > /dev/null
    check "nothing that was not seen is left on the other pages" "$(inside "$new" | grep -a -o 'Secret[A-Za-z]*' | paste -sd ' ')" ""
    check "and what was is" "$(words "$new" "$(seq -s ' ' 0 9)")" \
        "[\"\",\"Smith typed\",\"\",\"\",\"\",\"O’Brien and S m i t h\",\"see /Own\",\"Odd words\",\"\",\"\"]"
    qpdf --object-streams=generate "$work/long.pdf" "$work/packed.pdf"
    ask "$work/packed.pdf" . "$open" "$(store "$(black 100 15,80,150,30)")" > /dev/null
    check "one of a document with its objects packed together" "$(words "$new" "99 100 101")" '["Page 99","","Page 101"]'
    unlock='{"do":"open","password":"sesame"}'
    ask "$work/locked.pdf" . "$unlock" "$(store)" > /dev/null
    check "the password stays" "$(ask "$new" 'map(.problem // "open")' "$open" "$unlock")" '["password","open"]'
    unlock=""

    local before; before="$(sha256sum < "$plain")"
    for how in new unchanged any; do
        check "the document itself is not replaced, with $how" "$(to="$plain" ask "$plain" '.[-1] | [.problem, .own]' "$open" \
            "$(to="$plain" store)")" '["exists",true]'
    done; unset how
    ln "$plain" "$work/twin.pdf"
    check "nor by another name of the same file" "$(ask "$plain" '.[-1] | [.problem, .own]' "$open" \
        "$(to="$work/twin.pdf" store)") $(sha256sum < "$plain")" "[\"exists\",true] $before"
    ln -s "$plain" "$work/link.pdf"
    check "nor by a link to it" "$(ask "$plain" '.[-1].problem' "$open" "$(to="$work/link.pdf" store)") $(sha256sum < "$plain")" "\"exists\" $before"
    rm "$new"
    local wrong
    for wrong in "$(black 9 1,1,9,9)" "$(black 0 1,1,0,9)" "$(black 0 1,1,9)" '{"page":0,"areas":[]}' '{"page":0}' 5; do
        check "refused: $wrong" "$(ask "$plain" '.[-1].problem' "$open" "$(store "$wrong")") $(ls "$new" 2> /dev/null)" '"broken" '
    done

    # A script that says it did what was asked, and has not.
    mkdir -p "$work/part/Pdf"; cp "$scripts/Pdf/"*.py "$work/part/Pdf/"; cp -r "$scripts/Files" "$work/part/"
    cat > "$work/part/Pdf/rewrite.py" <<'PY'
import json, sys
request = json.loads(sys.stdin.readline())
print('{"hidden": []}') if "hidden" in request else sys.stdout.buffer.write(open(sys.argv[1], "rb").read())
PY
    check "a file with words left on a redacted page is refused" "$(reader="$work/part/Pdf/read.py" ask "$secrets" '.[-1].problem' \
        "$open" "$(store)") $(ls "$new" 2> /dev/null)" '"broken" '
    check "nothing is left behind" "$(ls -A /var/tmp | grep -c mgem)" 0
}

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
# Answers the question with this title. It takes no answer in the first half second that it has the keyboard, which on a
# busy computer comes long after it is seen.
agree() {
    for _ in {1..50}; do [[ ",$(titles)," == *",$1,"* ]] && break; sleep 0.1; done
    for _ in {1..5}; do
        sleep 0.7; wtype -k Return; sleep 0.3
        [[ ",$(titles)," == *",$1,"* ]] || break
    done
}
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
    reset="$(info)"; wtype 0; sleep 0.8; check "and fits it again" "$(info)" "$before"
    wtype -M ctrl 0; sleep 0.8; check "Ctrl+0 resets it" "$(info)" "$reset"
    wtype 2; sleep 0.8; check "a whole page fits, with the window below it" "$(seen pdf-whole 640 700)" fafafa
    whole="$(info)"; wtype l; sleep 0.5; wtype 0; sleep 0.6; second="$(number)"; wtype 2; sleep 0.6
    check "and it is the present one" "$(number) $([ "$(info)" != "$whole" ] && echo another)" "$second another"
    wtype -k Home; wtype 0; sleep 0.8; check "the width again" "$(info)" "$before"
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
    point 640 400; click right; sleep 0.5; type -k Escape; sleep 0.3
    check "Escape closes the menu and not the window" "$(titles)" locked.pdf
    check "there are no complaints" "$(complaints)" ""
}

# Prints where a place on the first page of form.pdf is on the screen.
on() { echo $((316 + $1 * 21 / 10)) $((94 + $2 * 21 / 10)); }
# Prints what is in the fields of a form.
values() { ask "$1" '[.[1:][].fields[].value]' '{"do":"open"}' '{"do":"fields","page":0}' '{"do":"fields","page":1}'; }

fields() {
    local copy="$work/form.copy.pdf"
    show "$work/form.pdf"; point $(on 110 30); click; sleep 0.4; wtype jkl; wtype -k Tab; wtype " and new"
    wtype -k Tab; wtype -k space; wtype -k Tab -k Tab; wtype -k space; sleep 0.4; wtype -k Tab; sleep 0.4
    seen pdf-choices 0 0 > /dev/null; wtype -k Down -k Return; sleep 0.4
    check "a change shows in the title" "$(titles)" "form.pdf *"
    wtype -k Tab; wtype -k space -k Down -k Down; wtype -k space; wtype -k Tab; sleep 0.3
    wtype Mine; wtype -k Tab; sleep 0.3; wtype word; wtype -k Tab; sleep 0.8; wtype far; sleep 0.3
    seen pdf-fields 0 0 > /dev/null
    wtype -M ctrl s; sleep 1.2; wtype -k Return; sleep 2.2; check "the new file is shown" "$(titles)" "form.copy.pdf"
    check "a form is filled in by keys, over its pages" "$(values "$copy")" \
        '["jkl","Old and new",true,false,true,[1],[0,2],"Fixed","Mine",false,"word","far"]'
    wtype -k Home; sleep 0.6; point $(on 30 130); click; sleep 0.3; point $(on 30 160); click; sleep 0.3
    point $(on 110 190); click; sleep 0.5; point $(on 60 208); click; sleep 0.4
    point $(on 110 280); click; sleep 0.3; point $(on 50 340); click; sleep 0.3; seen pdf-pressed 0 0 > /dev/null
    wtype -M ctrl s; sleep 1.2; wtype -M ctrl a; wtype "$work/two.pdf"; wtype -k Return; sleep 2.2
    check "and with the mouse" "$(titles) $(values "$work/two.pdf")" \
        'two.pdf ["jkl","Old and new",false,true,false,[0],[0,2],"Fixed","Mine",false,"word","far"]'
    # The reader is held up while it looks for a field on the next page.
    show "$work/form.pdf"; sleep 0.5; wtype -M shift -k Tab; sleep 0.6
    held() { for process in /proc/[0-9]*; do
        tr '\0' ' ' 2> /dev/null < "$process/cmdline" | grep -q '^/usr/bin/python3 -I .*Pdf/read.py' && kill "-$1" "${process#/proc/}"
    done; }
    held STOP; wtype -k Tab; sleep 0.2; wtype -M ctrl f; sleep 0.3; held CONT; sleep 0.8; wtype find; sleep 0.2; wtype -k Tab; sleep 0.4
    check "what is looked for is not typed into a field that comes late" "$(titles)" "form.pdf,two.pdf"
    check "there are no complaints" "$(complaints)" ""
}

undo() {
    show "$work/form.pdf"; point $(on 30 130); click; sleep 0.5; check "a box is ticked" "$(titles)" "form.pdf *"
    wtype -k Escape; sleep 0.2; wtype -M ctrl z; sleep 0.5; check "and no longer" "$(titles)" form.pdf
    wtype -M ctrl y; sleep 0.4; point $(on 70 160); click; sleep 0.3; wtype -k Escape; sleep 0.2; wtype -M ctrl z; sleep 0.4
    point $(on 110 30); click; sleep 0.3; wtype gone; wtype -k Escape; sleep 0.3
    wtype -k F5; sleep 0.6; check "reading it again asks" "$(titles)" "Not saved,form.pdf *"
    wtype -k Escape; sleep 0.5; wtype -M ctrl w; sleep 0.6; check "so does closing" "$(titles)" "Not saved,form.pdf *"
    wtype -k Escape; sleep 0.5; check "without an answer it stays" "$(titles)" "form.pdf *"
    for process in /proc/[0-9]*; do
        tr '\0' ' ' 2> /dev/null < "$process/cmdline" | grep -q '^/usr/bin/python3 -I .*Pdf/read.py' && kill -9 "${process#/proc/}"
    done; sleep 0.6
    point $(on 110 30); click; sleep 0.3; wtype late; wtype -M ctrl w; sleep 0.8; wtype -k Return; sleep 1.5
    wtype -k Return; sleep 2.2
    check "a reader that stopped takes nothing with it" "$(titles) $(values "$work/form.copy.pdf")" \
        ' ["late","Old",true,false,false,[0],[],"Fixed","",false,"",""]'
    show "$work/form.pdf"; point $(on 30 130); click; sleep 0.4; wtype -k F5; sleep 0.6; type -k Tab -k Tab -k space; sleep 1.2
    check "what is given up is gone" "$(titles)" form.pdf
    check "there are no complaints" "$(complaints)" ""
}

# Prints the marks on the first page of a file.
told() { ask "$1" '[.[-1].marks[] | .kind + ":" + .text]' '{"do":"open"}' '{"do":"marks","page":0}'; }

marks() {
    local copy="$work/plain.copy.pdf"
    show "$work/plain.pdf"; drag $(at 79 55) $(at 124 55); sleep 0.6; wtype -M ctrl h; sleep 0.8
    check "what is selected is highlighted" "$(seen pdf-highlight $(at 80 47)) $(titles)" "ffea00 plain.pdf *"
    wtype -M ctrl z; sleep 0.8; check "and no longer" "$(seen pdf-highlight $(at 80 47)) $(titles)" "ffffff plain.pdf"
    wtype -M ctrl y; sleep 0.8; check "and again" "$(seen pdf-highlight $(at 80 47))" ffea00
    drag $(at 41 85) $(at 80 85); sleep 0.6; wtype -M ctrl m; sleep 0.6; wtype "A word"; sleep 0.2
    seen pdf-note 0 0 > /dev/null; point $(at 300 450); click; sleep 0.8
    point $(at 250 240); click right; sleep 0.5; seen pdf-menu 0 0 > /dev/null; type -k Escape; wtype -M ctrl m; sleep 0.6
    wtype "First"; wtype -k Return; wtype "Second"; point $(at 100 450); click; sleep 0.8
    check "a note has its sign on the page" "$(seen pdf-sign $(at 253 252))" ffea00
    point $(at 260 250); click; sleep 0.6; wtype -M ctrl a; wtype gone; wtype -k Escape; sleep 0.4
    point $(at 260 250); click; sleep 0.6; wtype -M ctrl -k End; wtype " more"
    # The words that are still being typed are saved too.
    wtype -M ctrl s; sleep 1.2; wtype -k Return; sleep 2.4
    check "they are saved, and Escape leaves words as they were" "$(titles) $(told "$copy")" \
        'plain.copy.pdf ["highlight:","highlight:A word","note:First\nSecond more"]'
    drag $(at 200 400) $(at 260 420); sleep 0.5; wtype -M ctrl h; sleep 0.8
    check "where there is no text nothing changes" "$(titles)" "plain.copy.pdf"
    check "there are no complaints" "$(complaints)" ""
}

hand() {
    local copy="$work/plain.copy.pdf" file=~/.local/share/mgem/signature.json
    # Opens the window to draw in, at 330, 164, from the menu under the right button.
    draw() { point 700 300; click right; sleep 0.5; type -k Down -k Down -k Down -k Return; sleep 0.8; }
    show "$work/plain.pdf"; draw
    check "there is a window to draw in" "$(titles)" "Draw signature,plain.pdf"
    drag 450 350 550 420; drag 550 350 700 400; seen pdf-draw 0 0 > /dev/null
    check "nothing is kept unasked" "$(ls "$file" 2> /dev/null)" ""
    point 488 551; click; sleep 0.6
    check "it is kept for its owner alone" "$(stat -c %a "$file") $(jq '.strokes | length' "$file") $(ls "${file%/*}")" "600 2 signature.json"
    type -k Return; sleep 0.8; seen pdf-place 0 0 > /dev/null
    check "it is no change while it is being placed" "$(titles)" "plain.pdf"
    wtype -k Escape; sleep 0.5; check "and none when that is given up" "$(titles)" "plain.pdf"

    # The one that was kept is there again. It is placed around the point of the menu, 180 points wide.
    draw; type -k Return; sleep 0.8; drag 700 300 600 500
    drag 717 537 600 510; seen pdf-placed 0 0 > /dev/null; type -k Return; sleep 1
    check "it is a change like the others" "$(titles)" "plain.pdf *"
    wtype -M ctrl z; sleep 0.8; check "that is undone" "$(titles)" "plain.pdf"
    wtype -M ctrl y; sleep 0.8; check "and done again" "$(titles)" "plain.pdf *"
    wtype -M ctrl s; sleep 1.2; wtype -k Return; sleep 2.4
    check "it is saved where it was put, and as large" "$(ask "$copy" '.[1].marks | map([.kind, (.area | map(. / 10 | floor * 10))])' \
        '{"do":"open"}' '{"do":"marks","page":0}')" '[["ink",[80,280,100,30]]]'
    check "there are no complaints" "$(complaints)" ""
}

forget() {
    local file=~/.local/share/mgem/signature.json
    draw() { point 700 300; click right; sleep 0.5; type -k Down -k Down -k Down -k Return; sleep 0.8; }
    mkdir -p "${file%/*}"; echo '{"shape":2,"strokes":[[[0,0],[1,1]]]}' > "$file"
    show "$work/plain.pdf"; draw; seen pdf-kept 0 0 > /dev/null; point 569 551; click; sleep 0.6
    check "a signature that was kept can be forgotten" "$(ls -A "${file%/*}")" ""
    type -k Return; sleep 0.5; check "there is nothing to place then" "$(titles)" "Draw signature,plain.pdf"
    point 488 551; click; type -k Escape; sleep 0.4; check "or to keep" "$(titles) $(ls -A "${file%/*}")" "plain.pdf "
    echo '{"shape":2,"strokes":[[[0,0],[9,1]]]}' > "$file"; echo 1 > "$file.new"; draw; type -k Return; sleep 0.5
    check "what is no signature is not shown" "$(titles)" "Draw signature,plain.pdf"
    point 569 551; click; sleep 0.6; type -k Escape; sleep 0.4
    check "but forgotten, with what was left of writing it" "$(ls -A "${file%/*}")" ""
    chmod 500 "${file%/*}"; draw; drag 450 350 550 420; point 488 551; click; sleep 0.6; seen pdf-unkept 0 0 > /dev/null
    check "nor is one kept where nothing can be written" "$(ls -A "${file%/*}")" ""
    chmod 700 "${file%/*}"; check "there are no complaints" "$(complaints)" ""
}

# Prints where a place on the page of notes.pdf is on the screen.
over() { echo $((243 + $1 * 1945 / 1000)) $((94 + $2 * 1945 / 1000)); }

black() {
    local copy="$work/plain.redacted.pdf"
    words() { ask "$1" '[.[1:][].text]' '{"do":"open"}' $(for page in 0 1 2; do
        echo "{\"do\":\"select\",\"page\":$page,\"start\":[0,0],\"end\":[600,600],\"style\":\"letters\"}"; done); }
    # Whether a place on the first page is light, grey as what is marked, or dark. The graphics card does not draw each
    # shade the same every time.
    shade() { python3 -c 'import sys; print(["dark", "grey", "light"][(int(sys.argv[1][2:4], 16) + 40) // 110])' \
        "$(seen "$1" $(at "$2" "$3"))"; }
    show "$work/plain.pdf"; drag $(at 41 85) $(at 80 85); sleep 0.6; wtype -M ctrl e; sleep 0.6
    check "what is selected is marked, and can still be read" "$(shade pdf-redact 45 77) $(titles)" "grey plain.pdf *"
    wtype -M ctrl z; sleep 0.5; check "and no longer" "$(shade pdf-redact 45 77) $(titles)" "light plain.pdf"
    wtype -M ctrl f; sleep 0.4; wtype fox; point 295 678; click; sleep 1.2
    check "every place that is found is marked" "$(shade pdf-redact-all 192 48) $(titles)" "grey plain.pdf *"
    wtype -k Escape; sleep 0.3; wtype -M ctrl -M shift e; sleep 0.3
    drag $(at 200 150) $(at 300 250); sleep 0.4; wtype -k Escape; sleep 0.3
    check "a box can be drawn" "$(shade pdf-redact-box 280 230) $(titles)" "grey plain.pdf *"
    drag $(at 100 300) $(at 180 340); sleep 0.4
    check "and none after Escape" "$(shade pdf-redact-box 170 330)" light
    point $(at 192 50); click right; sleep 0.5; seen pdf-redact-menu 0 0 > /dev/null; type -k Down -k Return; sleep 0.5
    check "one is taken back" "$(shade pdf-redact 192 48)" light
    wtype -M ctrl s; sleep 1.2; check "it is asked before" "$(titles)" "Redact,plain.pdf *"
    seen pdf-redact-ask 0 0 > /dev/null
    wtype -k Return; sleep 0.8; wtype -k Return; sleep 2.4
    check "the new file has another name, and is shown" "$(titles) $(shade pdf-redacted 280 230) $(words "$copy")" \
        'plain.redacted.pdf dark ["","","The end"]'
    check "the old one stays" "$(words "$work/plain.pdf" | grep -c 'quick brown')" 1
    check "there are no complaints" "$(complaints)" ""
}

theirs() {
    show "$work/notes.pdf"; point $(over 62 88); click; sleep 0.6; seen pdf-theirs 0 0 > /dev/null
    wtype -M ctrl -k End; wtype " and mine"; point $(over 300 250); click; sleep 0.8
    check "a note of another program can be changed" "$(titles)" "notes.pdf *"
    wtype -M ctrl s; sleep 1.2; wtype -k Return; sleep 2.2
    check "and is saved" "$(told "$work/notes.copy.pdf")" '["note:Theirs and mine","note:Locked","underline:"]'
    point $(over 62 288); click; sleep 0.6; wtype -k x; seen pdf-reading 0 0 > /dev/null; point $(over 300 250); click; sleep 0.5
    wtype -k Home; sleep 0.4; point $(over 62 288); click right; sleep 0.5; type -k Down -k Down -k Return; sleep 0.8
    check "one that is locked can only be read" "$(titles)" "notes.copy.pdf"
    point $(over 62 88); click right; sleep 0.5; seen pdf-remove 0 0 > /dev/null; type -k Down -k Down -k Return; sleep 0.8
    check "a mark is taken away by the menu" "$(titles)" "notes.copy.pdf *"
    wtype -M ctrl z; sleep 0.8; check "and comes back" "$(titles)" "notes.copy.pdf"
    # Hyprland loses a click on the spot where a menu was, until the pointer moves.
    outer pointer move 1 0
    point $(over 62 88); click; sleep 0.6; wtype -M ctrl a; wtype -k BackSpace; seen pdf-emptied 0 0 > /dev/null
    point $(over 300 250); click; sleep 0.8; wtype -M ctrl s; sleep 1.2; wtype -M ctrl a; wtype "$work/two.pdf"; wtype -k Return; sleep 2.2
    check "a note goes with its words" "$(titles) $(told "$work/two.pdf")" 'two.pdf ["note:Locked","underline:"]'
    check "there are no complaints" "$(complaints)" ""
}

late() {
    show "$work/form.pdf"; point $(on 30 130); click; sleep 0.4; wtype -M ctrl s; sleep 1.2
    window() { hyprctl dispatch "hl.dsp.focus({ window = \"title:$1.*\" })" > /dev/null; sleep 0.4; }
    window form.pdf; type -M shift -k Tab; sleep 0.4; type " and late"; window "Save as"; wtype -k Return; sleep 2.4
    check "what is typed while the name is asked for is saved" "$(titles) $(values "$work/form.copy.pdf" | jq -c '.[1:3]')" \
        'form.copy.pdf ["Old and late",true]'
    wtype -M ctrl w; sleep 0.6; show "$work/plain.pdf"
    jot() { wtype -M ctrl m; sleep 0.5; wtype "$1"; point $(at 100 450); click; }
    jot One; sleep 0.6
    for process in /proc/[0-9]*; do
        tr '\0' ' ' 2> /dev/null < "$process/cmdline" | grep -q '^/usr/bin/python3 -I .*Pdf/read.py' && kill -9 "${process#/proc/}"
    done; sleep 0.4
    jot Two; jot Three; sleep 1; wtype -M ctrl s; sleep 1.2; wtype -k Return; sleep 2.2
    check "a reader that stops between them loses no note" "$(told "$work/plain.copy.pdf")" '["note:One","note:Two","note:Three"]'
    check "there are no complaints" "$(complaints)" ""
}

# Prints the number that is on each page of a file, with a letter for how wide it is: W or H for high.
numbers() { python3 -c 'import gi, sys; gi.require_version("Poppler", "0.18"); from gi.repository import Gio, Poppler
document = Poppler.Document.new_from_file(Gio.File.new_for_path(sys.argv[1]).get_uri(), None)
pages = map(document.get_page, range(document.get_n_pages()))
print(*(page.get_text().split()[-1] + "HW"[page.get_size()[0] > page.get_size()[1]] for page in pages))' "$1" 2>&1 | tail -1; }
# Goes through the questions of saving a signed document under the name that is offered.
store() { wtype -M ctrl s; sleep 1.2; wtype -k Return; sleep 0.8; wtype -k Return; sleep "${1:-2}"; }

# The pages of marked.pdf are at 341, 534, 727 and 920, 175 when they are small.
pages() {
    local copy="$work/marked.copy.pdf"
    show "$work/marked.pdf"; before="$(mark 240 90 780 550)"; wtype -k F4; sleep 1.2
    drag 341 175 820 175; sleep 0.5; seen pdf-moved 0 0 > /dev/null
    check "a change shows in the title" "$(titles)" "marked.pdf *"
    wtype -M ctrl z; sleep 0.4; check "no more once it is undone" "$(titles)" marked.pdf
    wtype -M ctrl y; sleep 0.4
    point 341 175; click; wtype -M alt -k Right; sleep 0.3; wtype r; sleep 0.3
    point 920 175; click; wtype -k Delete; sleep 0.4
    store; check "the new file is shown" "$(titles)" "marked.copy.pdf"
    check "pages are dragged, moved by keys, turned and taken out" "$(numbers "$copy")" "3H 2W 1H"
    check "the old file is as it was" "$(numbers "$work/marked.pdf")" "1H 2H 3H 4W"
    check "there are no complaints" "$(complaints)" ""
}

several() {
    local copy="$work/marked.copy.pdf"
    show "$work/marked.pdf"; wtype -k F4; sleep 1
    point 341 175; click; point 727 175; sleep 0.5; wtype -M ctrl -s 1500 -m ctrl & sleep 0.6; click; wait $!
    point 534 175; sleep 0.3; drag 727 175 1015 175; sleep 0.4
    point 341 175; click; sleep 0.5; wtype -M shift -k Right -m shift; wtype -M shift -k r -m shift; sleep 0.3
    store; check "several are moved and turned together" "$(numbers "$copy")" "2W 4H 1H 3H"
    wtype -k F4; sleep 1; wtype -M ctrl a; wtype -k Delete; sleep 0.4
    check "not all can be taken out" "$(titles)" "marked.copy.pdf"
    wtype -k F4; sleep 0.6; wtype -M ctrl w; sleep 0.8; check "without a change nothing is asked" "$(titles)" ""
    check "there are no complaints" "$(complaints)" ""
}

# What is given up is not saved later, and what stopped or was closed does not take the pages with it.
lost() {
    local copy="$work/marked.copy.pdf"
    show "$work/marked.pdf"; wtype -k F4; sleep 1; wtype -k Delete; sleep 0.4
    wtype -M ctrl s; sleep 1.2; wtype -k Return; sleep 0.8; check "the name is asked for" "$(titles)" "Save as,marked.pdf *"
    hyprctl dispatch 'hl.dsp.focus({ window = "title:marked.pdf.*" })' > /dev/null; sleep 0.4
    type -k Escape; sleep 0.6; type -k Tab -k Tab -k space; sleep 0.8
    check "it is no longer once the changes are given up" "$(titles) $(ls "$copy" 2> /dev/null)" "marked.pdf "
    check "there are no complaints" "$(complaints)" ""
}

cancel() {
    show "$work/marked.pdf"; before="$(mark 240 90 780 550)"; wtype -k F4; sleep 1; wtype -k Delete; sleep 0.4
    seen pdf-cancel 0 0 > /dev/null; check "pages are changed" "$(titles)" "marked.pdf *"
    point 245 43; click; sleep 1
    check "X goes back to the document unasked" "$(titles) $(mark 240 90 780 550)" "marked.pdf $before"
    wtype -k F4; sleep 1; check "with its old pages" "$(titles)" marked.pdf; wtype -k Delete; sleep 0.4
    point 729 678; click; sleep 1
    check "so does Cancel" "$(titles) $(mark 240 90 780 550)" "marked.pdf $before"
    point 245 43; click; sleep 0.8; check "there X closes the window" "$(titles)" ""
    check "there are no complaints" "$(complaints)" ""
}

stopped() {
    local copy="$work/marked.copy.pdf"
    show "$work/marked.pdf"; wtype -k F4; sleep 1; wtype -k Delete; sleep 0.4
    for process in /proc/[0-9]*; do
        tr '\0' ' ' 2> /dev/null < "$process/cmdline" | grep -q '^/usr/bin/python3 -I .*Pdf/read.py' && kill -9 "${process#/proc/}"
    done; sleep 0.6
    check "the pages stay when the reader stops" "$(titles)" "marked.pdf *"
    wtype -M ctrl s; sleep 1.8; check "and it is asked again" "$(titles)" "Signed document,marked.pdf *"
    hyprctl dispatch 'hl.dsp.focus({ window = "title:marked.pdf.*" })' > /dev/null; sleep 0.3
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.8
    check "closed from outside it asks" "$(titles)" "Not saved,Signed document,marked.pdf *"
    for window in "Not saved" "Signed document"; do
        hyprctl dispatch "hl.dsp.focus({ window = \"title:$window\" })" > /dev/null; sleep 0.3; type -k Escape
    done; sleep 0.5; check "and stays without an answer" "$(titles)" "marked.pdf *"
    check "there are no complaints" "$(complaints)" ""
}

keep() {
    local copy="$work/marked.copy.pdf"
    show "$work/marked.pdf"; wtype -k F4; sleep 1; wtype -k Delete; sleep 0.4
    wtype -k Escape; sleep 0.6; check "leaving the pages asks" "$(titles)" "Not saved,marked.pdf *"
    wtype -k Escape; sleep 0.6; check "without an answer they stay" "$(titles)" "marked.pdf *"
    wtype -M ctrl w; sleep 0.6; check "so does closing the window" "$(titles)" "Not saved,marked.pdf *"
    wtype -k Return; sleep 1.2; check "a signature is spoken of" "$(titles)" "Signed document,marked.pdf *"
    seen pdf-signed 0 0 > /dev/null
    wtype -k Return; sleep 0.8; check "and then the name" "$(titles)" "Save as,marked.pdf *"
    type -k Escape; sleep 0.6; check "which can be given up" "$(titles) $(ls "$copy" 2> /dev/null)" "marked.pdf * "
    echo mine > "$copy"
    store; check "a file that is there is asked about" "$(titles) $(head -c 4 "$copy")" "Save as,marked.pdf * mine"
    wtype -k Return; sleep 1.8; check "and replaced" "$(titles) $(numbers "$copy")" "marked.copy.pdf 2H 3H 4W"
    check "there are no complaints" "$(complaints)" ""
}

replace() {
    local copy="$work/one.pdf"; cp "$work/marked.pdf" "$copy"
    show "$copy"; wtype -k F4; sleep 1; wtype -k Delete; sleep 0.4
    cp "$copy" "$work/new"; echo "% more" >> "$work/new"; mv "$work/new" "$copy"
    wtype -M ctrl s; agree "Signed document"; sleep 0.5; wtype -M ctrl a; wtype "$copy"; wtype -k Return; sleep 1
    check "so is the document itself" "$(titles)" "Save as,one.pdf *"
    agree "Save as"; sleep 0.5; check "what another program wrote is told" "$(titles)" "Changed elsewhere,one.pdf *"
    agree "Changed elsewhere"; sleep 1
    check "and replaced only then" "$(titles) $(numbers "$copy")" "one.pdf 2H 3H 4W"

    wtype -k F4; sleep 1; wtype r; wtype -M ctrl w; agree "Not saved"; agree "Signed document"; sleep 0.5
    wtype -k Return; sleep 2
    check "saved while it is closed, it closes" "$(titles) $(numbers "$work/one.copy.pdf")" " 2W 3H 4W"
    check "there are no complaints" "$(complaints)" ""
}

case "${1:-}" in
    file | text | place | links | locked | save | form | drawn | signed | sign | unsigned | lies | added | compared | tricks | private | given | keys | look | window | asking | escape | closing | signer | redact | fields | undo | notes | marks | hand | forget | black | theirs | late | pages | several | keep | replace | lost | cancel | stopped) "$@" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
