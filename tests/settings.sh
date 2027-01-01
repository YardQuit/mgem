#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that Hyprland does what the Control Panel's pages say.
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point" and "click". The settings are the container's own.
#   settings.sh           windows, pointer and keyboard
#   settings.sh fonts     what follows the fonts, and what is given back
#   settings.sh chooser   choosing fonts on their page
#   settings.sh together  two programs that save at the same moment
#   settings.sh command   what "mgem set" changes is seen in the session at once
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
option() { hyprctl -j getoption "$1" | jq -r 'del(.option, .set) | to_entries[0].value'; }
active() { hyprctl -j activewindow | jq -r .title; }
# Hyprland looks for the window under the pointer at the movement after a jump.
hover() { point "$1" "$2"; outer pointer move 2 0; outer pointer move 2 0; sleep 0.3; }
save() { echo "$1" > ~/.config/mgem/settings.json; }
settings() { save "$1"; sleep 1; }
# As check, with what a command prints as soon as it is that: "comes NAME WANTED COMMAND...".
comes() {
    local got
    for _ in $(seq 100); do
        got=$("${@:3}")
        [ "$got" = "$2" ] && break
        sleep 0.1
    done
    check "$1" "$got" "$2"
}

chosen() { gsettings get org.gnome.desktop.interface "$1-font-name"; }
choose() { gsettings set org.gnome.desktop.interface "$1-font-name" "$2"; }

fonts() {
    local before=~/.local/state/mgem/interface.before
    local own='{"barFontSize": 20, "terminalFont": "Cascadia Mono NF", "terminalFontSize": 16, "fixedFontSize": 12,
        "documentFont": "Cantarell"}'
    # As a session that was begun before the font for documents was saved has it.
    choose document 'Cantarell 13'
    echo "gtk-theme 'Adwaita'" > "$before"
    bar() { hyprctl -j monitors | jq -c '.[0].reserved'; }
    terminal() { grep ^font_size ~/.local/state/mgem/kitty/kitty.conf; }
    programs() { echo "$(chosen monospace), $(chosen document)"; }
    own_back() { echo "$(chosen document), $(chosen monospace)"; }
    save "$own"
    comes "the bar follows its own size" "[0,34,0,0]" bar
    comes "the terminal too" "font_size 12" terminal
    comes "programs get their fonts" "'Cascadia Mono NF 9', 'Cantarell 10.5'" programs
    save '{}'
    comes "the computer's own font for documents comes back" "'Cantarell 13', 'Cascadia Mono NF 10.5'" own_back
    check "also at logout" "$(grep ^document "$before")" "document-font-name 'Cantarell 13'"
    # As mgem-session has saved it, which is not GNOME's usual one.
    echo "document-font-name 'Noto Sans 13'" > "$before"
    save "$own"
    comes "the font that is chosen holds again" "'Cantarell 10.5'" chosen document
    save '{}'
    comes "what was saved is what is put back" "'Noto Sans 13'" chosen document
}

# Chooses on the Fonts page, in the line that is searched for, a font: what is typed or pressed finds it in the list.
pick() {
    # In one go, or the session takes too long.
    type -M ctrl -k f -m ctrl "$1" -s 200 -k Return -s 300 -k Return -s 300 "${@:2}" -s 200 -k Return -s 200 -k Escape
}
setting() { jq -r ".$1" ~/.config/mgem/settings.json; }

chooser() {
    # A fixed-width font with a hyphen in its name, which the container has none of.
    mkdir -p ~/.local/share/fonts ~/.config/fontconfig
    cp "$(fc-match -f '%{file}' 'Cascadia Mono NF')" ~/.local/share/fonts/made.ttf
    cat > ~/.config/fontconfig/fonts.conf <<'END'
<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig><match target="scan"><test name="file" compare="contains"><string>made.ttf</string></test>
<edit name="family" mode="assign" binding="same"><string>Made-Up Mono</string></edit></match></fontconfig>
END
    fc-cache -f
    mgem-control > /tmp/control.log 2>&1 & sleep 2
    pick "menu bar font" cantarell
    pick "terminal font" made
    check "each line has its own font" "$(setting barFont), $(setting terminalFont)" "Cantarell, Made-Up Mono"
    # The first after "As the system": of all fonts it would be Cantarell.
    pick "fixed-width font" -k Down
    check "only fonts of one width are offered there" "$(setting fixedFont)" "Cascadia Mono NF"
    pick "document font" "noto sans"
    check "documents too" "$(setting documentFont)" "Noto Sans"
    pick "menu bar font" "as the"
    check "and a line can follow the system again" "$(setting barFont)" ""
    # Back from the page is Cancel.
    type -k Escape; sleep 0.8
    check "Cancel puts the fonts back" "$(jq -c . ~/.config/mgem/settings.json)" "{}"
}

# Each of two programs saves before it has heard of what the other did.
together() {
    echo '{"gap": 4}' > ~/.config/mgem/settings.json
    cat > /tmp/together.qml << 'END'
import QtQuick
import Quickshell
import Mgem.Settings

ShellRoot {
    Settings { id: one }
    Settings { id: other }
    Timer { interval: 1; running: true; onTriggered: {
        const before = other.snapshot();
        one.save(values => StripLayouts.added(values, "One", { widths: [40, 60] }));
        other.save(values => StripLayouts.added(values, "Other", { widths: [30, 70] }));
        console.info("saved", other.values.stripLayouts.map(layout => layout.name).join());
        other.save({ gap: 9 });
        one.save({ corners: 3 });
        other.restore(before, ["gap"]);
        one.save({});
        console.info("back", one.values.gap, one.values.corners, one.values.stripLayouts.length);
        meanwhile.enabled = true;
        one.save({ corners: 5 });
        console.info("meanwhile", JSON.parse(one.snapshot()).gap, JSON.parse(one.snapshot()).corners, one.values.gap);
        // The folder cannot be written in.
        Quickshell.execDetached(["chmod", "555", Quickshell.env("HOME") + "/.config/mgem"]);
        locked.start();
    } }
    // Saves something while the first one takes on its change.
    Connections {
        id: meanwhile
        target: one
        enabled: false
        function onValuesChanged() {
            enabled = false;
            other.save({ gap: 11 });
        }
    }
    Timer { id: locked; interval: 500; onTriggered: {
        const turn = values => ({ dark: !values.dark });
        console.info("locked", one.save(turn) !== "", one.values.dark, one.save(turn) !== "", one.values.dark);
        Qt.quit();
    } }
}
END
    QML_IMPORT_PATH=/usr/share/mgem/qml timeout 10 quickshell --path /tmp/together.qml > /tmp/together.log 2>&1
    check "both have their layout" "$(grep -o 'saved.*' /tmp/together.log)" "saved One,Other"
    check "going back leaves what the other one saved" "$(grep -o 'back.*' /tmp/together.log)" "back 4 3 2"
    check "what is saved while a change is taken on stays" "$(grep -o 'meanwhile.*' /tmp/together.log)" "meanwhile 11 5 11"
    check "a file that cannot be written is told of, and the look stays as in it" \
        "$(grep -o 'locked.*' /tmp/together.log)" "locked true false true false"
    chmod 755 ~/.config/mgem
}

commands() {
    bar() { hyprctl -j monitors | jq -c '.[0].reserved'; }
    sleep 1
    local usual
    usual=$(bar)
    check "a change is made" "$(mgem set barFontSize 20 2>&1; echo $?)" 0
    comes "the bar follows at once" "[0,34,0,0]" bar
    mgem set gap 0
    mgem set dark true
    comes "other programs get dark colours" "'prefer-dark'" gsettings get org.gnome.desktop.interface color-scheme
    check "all of it is in the file" "$(jq -cS . ~/.config/mgem/settings.json)" '{"barFontSize":20,"dark":true,"gap":0}'
    # mgem-shell saves this one itself.
    mgem light
    mgem unset barFontSize
    comes "and the usual bar comes back" "$usual" bar
    check "what mgem-shell saved stays" "$(jq -cS . ~/.config/mgem/settings.json)" '{"dark":false,"gap":0}'
}

if [ -n "${1:-}" ]; then
    settings '{}'
    case "$1" in
        fonts | chooser | together) "$1" ;;
        command) commands ;;
        *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
    esac
    exit "$failed"
fi

settings '{}'
check "the usual values" "$(option input:follow_mouse) $(option input:repeat_delay) $(option decoration:dim_inactive)" "2 600 true"

mkdir -p ~/one ~/two
mgem mode grid > /dev/null
mgem-files ~/one > /dev/null 2>&1 & sleep 1.5
mgem-files ~/two > /dev/null 2>&1 & sleep 1.5
settings '{"clickFocus": false}'
hover 300 400; left="$(active)"
hover 1000 400; right="$(active)"
check "the focus follows the pointer where that is chosen" "$([ "$left" != "$right" ] && echo yes)" yes

settings '{}'
hover 300 400
check "it stays until a click" "$(active)" "$right"
click; sleep 0.3
check "and goes to the window that is clicked" "$(active)" "$left"
point 30 14; click; sleep 0.4; point 700 600; click; sleep 0.3
check "a menu leaves it where it was" "$(active)" "$left"

settings '{"dimOthers": 30, "pointerSpeed": -5, "pointerAcceleration": false, "leftHanded": true, "hidePointer": 5,
    "hidePointerTyping": true, "mouseNatural": true, "padNatural": false, "padTap": false, "padDrag": false,
    "padDragLock": true, "padOffTyping": false, "repeatDelay": 300, "repeatRate": 40}'
check "windows" "$(option decoration:dim_inactive) $(option decoration:dim_strength | cut -c1-3)" "true 0.3"
check "pointer" "$(for name in input:sensitivity input:accel_profile input:left_handed cursor:inactive_timeout \
    cursor:hide_on_key_press input:natural_scroll; do option $name; done | sed 's/\.\([0-9]*[1-9]\)*0*$/.\1/; s/\.$//' | xargs)" "-0.5 flat true 5 true true"
check "touchpad" "$(for name in natural_scroll tap_to_click tap_and_drag drag_lock disable_while_typing; do
    option input:touchpad:$name; done | xargs)" "false false false 2 false"
check "keyboard" "$(option input:repeat_delay) $(option input:repeat_rate)" "300 40"
# The names of devices come from the hardware.
settings "$(jq -nc '{pointers: [{name: "wl_pointer", pointerSpeed: 5}, {name: "an \"odd\" \\ mouse®]]", natural: true}]}')"
check "a device of its own" "$(hyprctl configerrors | tr -d '\n')$(grep -c 'name = "an \\"odd\\" \\\\ mouse®]]"' ~/.local/state/mgem/hyprland-look.lua)" 1
settings '{"layouts": "no,us(altgr-intl)", "capsLock": "caps:escape"}'
check "layouts" "$(option input:kb_layout) $(option input:kb_variant) $(option input:kb_options)" \
    "no,us ,altgr-intl caps:escape,grp:alt_shift_toggle"
check "no mistakes in the config" "$(hyprctl configerrors | tr -d '\n')" ""

settings '{}'
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.4
hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.4
mgem-control > /dev/null 2>&1 & sleep 1.5
read -r x y < <(hyprctl -j clients | jq -r '.[0].at | "\(.[0]) \(.[1])"')
for page in 0 1 2 3 4 5 6 7 8; do
    point $((x + 70)) $((y + 96 + page * 36)); click; sleep 0.4; grim /tmp/page$page.png
done
point $((x + 70)) $((y + 96 + 4 * 36)); click; sleep 0.3
point $((x + 385)) $((y + 130)); click; sleep 0.6; grim /tmp/layouts.png
type swedish; type -k Return; sleep 1
check "a layout is added from the list" "$(jq -r .layouts ~/.config/mgem/settings.json)" "us,se"
grim /tmp/page3.png
exit "$failed"
