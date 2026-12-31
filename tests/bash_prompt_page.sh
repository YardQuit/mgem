#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the Control Panel's page for the prompt of the terminal with the program itself behind it: what it writes into
# the settings and into ~/.bashrc, and that an open shell follows. It runs in a session on a screen of 1280 x 720 at
# scale 1, started by "dev session", after "helpers/build.sh dist/helpers". Pictures are left in .project/tools/check.
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes ~/.bashrc, so it runs only in the container." >&2; exit 2; }
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
settings=~/.config/mgem/settings.json
line='. /run/host/etc/profile.d/zz-mgem-prompt.sh'

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 40); do found="$("${@:3}")"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
picture() { grim "/mgem/.project/tools/check/tmp-prompt-$1.png" 2> /dev/null; }
# Goes to what a search finds, and gives the keyboard to its first button.
go() { type -M ctrl f -m ctrl; type "$1"; sleep 0.5; type -k Return; sleep 0.5; }
kept() { jq -c ".$1" "$settings" 2> /dev/null; }
panel() { mgem-control > /tmp/control.log 2>&1 & sleep 3; }

[ -x /usr/libexec/mgem-prompt ] || { echo "FAIL the program is not built"; exit 1; }
printf 'a=1' > ~/.bashrc
panel
go "terminal prompt"; sleep 1; picture light
go "prompt in toolboxes"; type -k space
soon "On puts the line into ~/.bashrc" 1 grep -c "$line" ~/.bashrc
picture toolboxes
type -k Tab -k space
soon "and Off takes it away, and nothing else" "a=1" cat ~/.bashrc
go "lines of the prompt"; type -k space
soon "one line is saved" 1 kept promptLines
type -k Escape
soon "and Cancel puts back what was" null kept promptLines
printf '{"dark": true}' > "$settings"
panel
go "terminal prompt"; sleep 1; picture dark
grep -E 'ERROR|TypeError|ReferenceError|Control/|Programs/' /tmp/control.log | grep -v pipewire | head -5
check "no fault is told" "$(grep -cE 'TypeError|ReferenceError|PromptPage|TerminalPrompt' /tmp/control.log)" 0
exit "$failed"
