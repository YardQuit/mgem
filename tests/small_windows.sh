#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks in a real MGEM session that MGEM's small programs, such as the Control Panel, stand among other windows
# where those are laid out, and float with a small frame on a desktop. Runs inside a session on a screen of
# 1280 x 720 at scale 1, started by "dev session". The parts do not depend on each other:
#   small_windows.sh forms 1|2|3   place and frame of each program in every mode, a third of the programs in each
#   small_windows.sh dialogs       what the programs ask floats in every mode
#   small_windows.sh usual         the size on a desktop after opening elsewhere
#   small_windows.sh beside        a place among others in a strip, keys that close, and stacks
#   small_windows.sh buttons       the button "Close" in every small window
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export XDG_CURRENT_DESKTOP=MGEM:Hyprland

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
look() { echo "$1" > ~/.config/mgem/settings.json; sleep "${2:-1}"; }
mode() { hyprctl dispatch "function() mgem.set('$1', '1') end" > /dev/null; sleep 0.8; }
act() { hyprctl eval "hl.dispatch(hl.dsp.$1)" > /dev/null; sleep "${2:-0.4}"; }
start() { "$1" > /tmp/program.log 2>&1 & sleep "${2:-2}"; }
end() { kill %% 2> /dev/null; wait %% 2> /dev/null; sleep 0.3; }
# Prints a value of the window with this title or class.
of() { hyprctl -j clients | jq -c --arg name "$1" "[.[] | select(.title == \$name or .class == \$name)][0] | $2"; }
floats() { if [ "$(of "$1" .floating)" = true ]; then echo floats; else echo "laid out"; fi; }

# Prints which parts of MGEM's frame are seen on a window: its title, with the close box, and the sizer.
frame() {
    local x y width height
    read -r x y width height < <(of "$1" '.at + .size | join(" ")' | tr -d '"')
    grim -g "$x,$y ${width}x$height" -t ppm - | python3 -c '
import sys
data = sys.stdin.buffer.read()
width, height = map(int, data.split(maxsplit=3)[1:3])
points = data[-width * height * 3:]
def ink(x, y): return sum(points[(y * width + x) * 3:][:3]) < 150
# Whether something is drawn on a part, which has ink and paper then.
def drawn(left, top, right, bottom): return len({ink(x, y) for y in range(top, bottom) for x in range(left, right)}) > 1
parts = []
if all(ink(x, 28) for x in range(4, width - 4)):
    parts.append("title")
    # Without the box the pattern of the title begins there, and leaves no room beside a mark.
    if drawn(8, 8, 19, 20) and not drawn(22, 8, 27, 20): parts.append("close")
if drawn(width - 13, height - 13, width - 4, height - 4): parts.append("sizer")
print(*parts or ["nothing"])'
}

# MGEM's programs that are large, have no window of their own, or open only when another program asks for something, as
# tests/portal_access.sh, tests/portal_files.sh and tests/portal_share.sh have it. Any other in apps/ is a small one.
others=" capture chooser colours files greeter lock pdf permission pictures programs settings share shell text usual "
small() {
    local file name
    for file in /mgem/apps/*.qml; do
        name="$(basename "$file" .qml)"
        [[ $others == *" $name "* ]] || echo "mgem-$name"
    done
}

# Those that float in every mode, until they are laid out by hand.
floating=" mgem-screenshot "
always() {
    local where place
    for where in desktop strip grid; do
        mode "$where"
        start "$1"
        place="$(of "$1" '[.at, .size]')"
        check "$1 floats where it opens, $where" "$(floats "$1"), $(frame "$1")" "floats, title close sizer"
        check "in the middle, $where" "$(of "$1" '[(.at[0] * 2 + .size[0] - 1280 | fabs) < 3,
            (.at[1] * 2 + .size[1] - 748 | fabs) < 3]')" "[true,true]"
        for other in strip grid desktop; do
            mode "$other"
            check "and stays there, $where to $other" "$(floats "$1"), $(of "$1" '[.at, .size]')" "floats, $place"
        done
        mode "$where"
        if [ "$where" != desktop ]; then
            hyprctl eval 'mgem.float()' > /dev/null; sleep 0.6
            check "until it is laid out, $where" "$(floats "$1")" "laid out"
        fi
        end
    done
    mode desktop
}

forms() {
    local program place
    for program in $(small | awk -v part="$1" 'NR % 3 == part - 1'); do
        look '{}' 0.2
        [[ $floating != *" $program "* ]] || { always "$program"; continue; }
        start "$program"
        place="$(of "$program" '[.at, .size]')"
        check "$program on a desktop" "$(floats "$program"), $(frame "$program")" "floats, title close sizer"
        mode strip
        check "$program in a strip" "$(floats "$program"), $(frame "$program")" "laid out, title close"
        look '{"stripTitles": false, "gridTitles": false}'
        check "$program in a strip without title bars" "$(frame "$program")" nothing
        mode grid
        check "$program in a grid without title bars" "$(floats "$program"), $(frame "$program")" "laid out, nothing"
        look '{}'
        check "$program in a grid" "$(frame "$program")" "title"
        mode desktop
        check "$program on a desktop again" "$(floats "$program"), $(frame "$program"), $(of "$program" '[.at, .size]')" \
            "floats, title close sizer, $place"
        end
    done
}

dialogs() {
    local where
    printf '{"stripLayouts": [{"name": "Wide", "widths": [70, 30]}]}' > ~/.config/mgem/settings.json; sleep 1
    for where in desktop strip grid; do
        mode "$where"
        local place=floats bars="title close sizer"
        [ "$where" = desktop ] || place="laid out" bars="title$([ "$where" = grid ] || echo " close")"
        start mgem-layout
        type -M ctrl -k Delete -m ctrl; sleep 0.5
        check "a question floats, $where" "$(floats Delete), $(frame Delete)" "floats, title close"
        check "the window that asks does not change, $where" "$(floats Layouts), $(frame Layouts)" "$place, $bars"
        type -k Escape; type -k F2; sleep 0.5
        check "one with a box to type in floats too, $where" "$(floats Rename), $(frame Rename)" "floats, title close"
        if [ "$where" = desktop ]; then
            mode grid
            check "the window behind an open question follows the mode" "$(floats Layouts), $(frame Layouts)" "laid out, title"
            check "and the question stays" "$(floats Rename)" floats
            mode desktop
        fi
        end
        start mgem-keys 2.5
        type "Take in" -k Return; sleep 0.3
        local x y width height
        read -r x y width height < <(of mgem-keys '.at + .size | join(" ")' | tr -d '"')
        point $((x + width - 141)) $((y + height - 30)); click; sleep 1
        local other='[.[] | select(.class == "mgem-keys" and .title != "Keys")][0]'
        check "a window to choose a file in floats, $where" "$(hyprctl -j clients | jq -c "$other | [.floating, .size]")" "[true,[740,520]]"
        end
    done

    # What opens from the menu of the bar.
    mode grid
    start mgem-files; hyprctl eval 'mgem.stacks.toggle()' > /dev/null; sleep 0.4
    point 28 13; click; point 60 45; click; sleep 1
    check "the window about a program floats, outside the stack in use" "$(of "About Files" '[.floating, .grouped]')" "[true,[]]"
}

usual() {
    local program size
    for program in mgem-network mgem-control mgem-layout; do
        mode desktop; start "$program" 2.5; size="$(of "$program" .size)"; end
        mode grid; start "$program" 2.5
        check "$program is laid out where it opens" "$(floats "$program")" "laid out"
        mode desktop
        check "and has its usual size on a desktop" "$(of "$program" .size)" "$size"
        check "all of it on the screen" "$(of "$program" '.at[0] >= 0 and .at[1] >= 56 - 28
            and .at[0] + .size[0] <= 1280 and .at[1] + .size[1] <= 720')" true
        end
    done
}

beside() {
    local program
    look '{"stripWindows": 2}'
    mode strip
    start mgem-files; start mgem-network
    check "it counts as one of two side by side" "$(of mgem-files '.size[0]') $(of mgem-network '.size[0]')" "625 625"
    end; kill %1; sleep 0.3
    look '{"stripTitles": false}'
    for program in mgem-network mgem-control mgem-drives; do
        start "$program"; type -k Escape; sleep 0.5
        check "Escape closes $program without a title bar" "$(of "$program" .class)" null
        start "$program"; type -M ctrl w -m ctrl; sleep 0.5
        check "and so does the key to close" "$(of "$program" .class)" null
        end
    done
    look '{}'

    start mgem-files; hyprctl eval 'mgem.stacks.toggle()' > /dev/null; sleep 0.4
    start mgem-network
    check "it joins the stack in use" "$(of mgem-network '.grouped | length')" 2
    check "which has the title for both" "$(frame mgem-network)" nothing
    mode desktop
    check "also on a desktop" "$(of mgem-network '.grouped | length'), $(frame mgem-network)" "2, nothing"
    hyprctl eval 'mgem.stacks.toggle()' > /dev/null; sleep 0.8
    check "taken out of it, it has its own frame again" "$(of mgem-network '.grouped | length'), $(frame mgem-network)" \
        "0, title close sizer"
}

# Every program in apps/ that has a small window is here by itself, a new one too.
buttons() {
    local program x y width height from at
    for program in $(small); do
        start "$program" 2.5
        # Without this a program that never opens would pass for one that was closed.
        check "$program opens" "$(of "$program" '. != null')" true
        read -r x y width height < <(of "$program" '.at + .size | join(" ")' | tr -d '"')
        # In the Control Panel "Save" has the corner, and in the Layouts window the button is at the top.
        from=50; [ "$program" != mgem-control ] || from=146
        at=$((y + height - 31)); [ "$program" != mgem-layout ] || at=$((y + 56))
        point $((x + width - from)) "$at"; click; sleep 0.8
        check "$program has a button that closes it" "$(of "$program" .class)" null
        end
    done
}
case "${1:-}" in
    forms) forms "$2" ;;
    dialogs | usual | beside | buttons) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
check "Hyprland has nothing to complain of" "$(hyprctl configerrors | tr -d '\n')" ""
exit "$failed"
