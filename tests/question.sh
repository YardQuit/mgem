#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the small window that asks something: when it takes an answer, and that it fits on the screen. Runs inside a
# session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives it "point", "click" and "type".
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
folder="$(mktemp -d)"
cat > "$folder/asking.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Toolkit
ShellRoot {
    Question {
        id: question
        title: "Asking"
        other: "Another"
        onAnswered: console.info("answered", typing ? entry : "")
        onOthered: console.info("other")
        onVisibleChanged: if (!visible) console.info("closed")
    }
    NameQuestion {
        id: naming
        title: "Asking"
        words: "A name:"
        refuses: name => name === "taken" ? "Another has it." : ""
        onNamed: name => console.info("answered", name)
        onVisibleChanged: if (!visible) console.info("closed")
    }
    IpcHandler {
        target: "asking"
        function ask(lines: int, typing: bool): void {
            question.careful = false;
            question.text = Array.from({ length: lines }, (_, at) => "Line " + (at + 1)).join("\n");
            question.typing = typing;
            if (typing)
                question.askFor("", 0);
            else
                question.visible = true;
        }
        function careful(): void {
            ask(2, false);
            question.careful = true;
        }
        function name(): void { naming.ask(""); }
        function size(letters: int): void { Theme.fontSize = letters; }
        // How far the text can be scrolled, by the bar beside it.
        function beyond(): real {
            const find = item => item.flickable !== undefined && item.most !== undefined ? item
                : Array.from(item.data ?? []).reduce((found, child) => found ?? find(child), null);
            return find(question.contentItem).most;
        }
    }
}
QML
QML_IMPORT_PATH=/usr/share/mgem/qml qs -p "$folder/asking.qml" --no-color >> "$folder/log" 2>&1 &
sleep 1.5
ask() { : > "$folder/log"; qs -p "$folder/asking.qml" ipc call asking ask "$1" "${2:-false}" > /dev/null; }
said() { grep -o 'answered.*\|closed\|other$' "$folder/log" | sed 's/ *$//' | paste -sd,; }
# Waits for the window to be there and to have the keyboard, and no longer.
shown() { for _ in $(seq 50); do [ "$(hyprctl -j activewindow | jq -r .title)" = Asking ] && break; sleep 0.02; done; sleep 0.1; }
place() { hyprctl -j clients | jq -r '.[] | select(.title == "Asking") | "\(.at[1]) \(.size[1])"'; }
picture() { grim "/mgem/.project/tools/check/tmp-question-$1.png" 2> /dev/null; }

ask 2; shown
wtype -k Return; sleep 0.2
check "a Return that comes with the question is no answer" "$(said)" ""
sleep 0.6; wtype -k Return; sleep 0.3
check "one after it is" "$(said)" "closed,answered"
ask 2; shown
wtype -P Return -s 1500 -p Return; sleep 0.2
check "one that is held down is none either" "$(said)" ""
type -k Escape
# Clicks the button at the left.
other() {
    read -r left top height < <(hyprctl -j clients | \
        jq -r '.[] | select(.title == "Asking") | "\(.at[0]) \(.at[1]) \(.size[1])"')
    point $((left + 40)) $((top + height - 30)); click
}
ask 2; shown; other; sleep 0.1
check "a click that comes with the question is no other answer" "$(said)" ""
sleep 0.6; click; sleep 0.3
check "one after it is" "$(said)" "closed,other"
ask 2; shown; type -k Escape; sleep 0.3
check "it is closed at once" "$(said)" "closed"
# With no other window the keys still come to the one that is closed.
sleep 0.6; wtype -k Return; sleep 0.3
check "and a Return after that is no answer" "$(said)" "closed"
ask 2; shown; sleep 0.6; wtype -k Tab -s 50 -k Tab -s 50 -k Escape; sleep 0.3; wtype -k Return -s 50 -k space; sleep 0.3
check "nor with the keyboard on a button" "$(said)" "closed"
ask 2; shown; sleep 0.6; wtype -k Tab -s 50 -k Escape; sleep 0.3; wtype -k Return -s 50 -k space; sleep 0.3
check "whichever it was" "$(said)" "closed"
ask 2; shown; sleep 0.6; wtype -k Tab -s 50 -k Tab -s 50 -k Tab -s 50 -k Escape; sleep 0.3; wtype -k Return -s 50 -k space; sleep 0.3
check "of the three" "$(said)" "closed"
for tabs in 2 1; do
    ask 2; shown; sleep 0.6; for _ in $(seq $tabs); do wtype -k Tab; sleep 0.05; done; wtype -k space; sleep 0.3
    ask 2; shown; sleep 0.6; wtype -k Return; sleep 0.3
    check "asked again, Return gives the answer whichever button was used before, $tabs" "$(said)" "closed,answered"
done
ask 2 true; sleep 0.3; wtype "Bo" -k Return; sleep 0.3
check "what is typed is not waited for" "$(said)" "closed,answered Bo"
ask 100; sleep 1; read -r top height < <(place); picture top
check "a long text leaves the window on the screen" "$((top >= 0 && top + height <= 720 && height > 400))" 1
before="$(grim -t ppm - | sha256sum)"; type -k Next; sleep 0.5; picture page
check "and is scrolled by the keys" "$([ "$before" != "$(grim -t ppm - | sha256sum)" ] && echo moved)" moved
type -k Return; sleep 0.3
check "the answer is given as in a short one" "$(said)" "closed,answered"
: > "$folder/log"; qs -p "$folder/asking.qml" ipc call asking name > /dev/null; shown; sleep 0.6
type taken -k Return; sleep 0.3
check "it stays open for a name that cannot be" "$(said)" ""
type free -k Return; sleep 0.3
check "and takes the next one in its place" "$(said)" "closed,answered free"
# A question to stop at.
careful() { : > "$folder/log"; qs -p "$folder/asking.qml" ipc call asking careful > /dev/null; shown; }
careful; type -k Return; sleep 0.2
check "a Return that comes with a careful question does nothing" "$(said)" ""
sleep 0.6; picture careful; wtype -k Return; sleep 0.3
check "one after it cancels" "$(said)" closed
for tabs in 1 2 3; do
    careful; sleep 0.6; for _ in $(seq $tabs); do wtype -k Tab; sleep 0.05; done; wtype -k Return; sleep 0.3
    check "also with the keyboard on a button, $tabs" "$(said)" closed
done
careful; sleep 0.6; wtype -P Return -s 1500 -p Return; sleep 0.3
check "one that is held down too" "$(said)" closed
# The button with the answer at the right.
careful; sleep 0.6
read -r left top width height < <(hyprctl -j clients | \
    jq -r '.[] | select(.title == "Asking") | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"')
point $((left + width - 40)) $((top + height - 30)); click; sleep 0.3
check "a click on the answer gives it" "$(said)" "closed,answered"
# Where the scale is a fraction, the height of the buttons is none of whole units, and a window is: a text that
# is all in view has no scroll bar all the same. The screen is made larger, which 1.5 needs.
grep -i "warn\|error" "$folder/log"
for scale in 1.25 1.5 1.6; do
    echo "hl.monitor({ output = '', mode = '1920x1080', position = '0x0', scale = $scale })" > ~/.config/mgem/hyprland.lua
    hyprctl reload > /dev/null
    sleep 1
    kill %1; wait %1 2> /dev/null
    QML_IMPORT_PATH=/usr/share/mgem/qml qs -p "$folder/asking.qml" --no-color >> "$folder/log" 2>&1 &
    sleep 1.5
    check "the screen is at scale $scale" "$(hyprctl -j monitors | jq '.[0].scale * 100 | round / 100')" "$scale"
    beyond=""
    for letters in 13 14 15; do
        qs -p "$folder/asking.qml" ipc call asking size "$letters"
        ask 5; shown
        # qs warns of the locale first.
        beyond+="$(qs -p "$folder/asking.qml" ipc call asking beyond | tail -n 1) "
        type -k Escape
    done
    check "a text that is all in view does not scroll at $scale" "$beyond" "0 0 0 "
done
kill %1; rm -r "$folder"
exit "$failed"
