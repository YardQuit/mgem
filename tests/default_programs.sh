#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the usual programs that are chosen in the Control Panel. The parts:
#   default_programs.sh keep       how the choice of a terminal is written, and the names of the kinds of files
#   default_programs.sh kinds      the same for kinds of files, and the folder that mgem-files opens
#   default_programs.sh page       choosing in the Control Panel, for pictures and for the terminal
#   default_programs.sh second     one choice after another, and one that cannot be saved
#   default_programs.sh close      closing the Control Panel right after a choice
#   default_programs.sh start      what starts the terminal, and what is started when the chosen one is gone
#   default_programs.sh fails      what comes after a terminal that fails or is told to end
#   default_programs.sh hangs      and after one that has no window
#   default_programs.sh terminals  a program with arguments in each terminal that is installed
# All run in a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives them "type". The
# programs are made up, and so is the second terminal, except in the last part.
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes the usual programs, so it runs only in the container." >&2; exit 2; }
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
own=~/.local/share/applications
list=~/.config/xdg-terminals.list
kinds=/mgem/qml/Mgem/Launcher/kinds.sh

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Waits up to four seconds for what a command prints to become this.
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 40); do found="$("${@:3}")"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
picture() { grim "/mgem/.project/tools/check/tmp-default-$1.png" 2> /dev/null; }
classes() { hyprctl -j clients | jq -r '[.[].class] | sort | join(" ")'; }
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
usual() { xdg-terminal-exec --print-id; }
listed() { paste -sd, "$list"; }
of() { gio mime "$1" | sed -n '1s/.*: //p'; }
faults() { grep -E 'ERROR|TypeError|ReferenceError|Launcher/|Control/' /tmp/control.log | grep -v pipewire | head -5; }

program() { # name, further lines
    printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=$1" "Exec=$HOME/bin/say $1 %U" "${@:2}" > "$own/$1.desktop"
}
# A terminal that writes down what it was given, and programs for pictures.
programs() {
    mkdir -p "$own" ~/bin
    printf '#!/usr/bin/bash\n{ printf "[%%q]" "$@"; echo; } >> /tmp/got\n' > ~/bin/say; chmod +x ~/bin/say
    program Aterm "Categories=System;TerminalEmulator;" "X-TerminalArgExec=--run"
    sed -i 's/ %U//' "$own/Aterm.desktop"
    program Paint "MimeType=image/jpeg;image/png;"
    program Post "MimeType=x-scheme-handler/mailto;"
    program Inside "Terminal=true"
    update-desktop-database "$own" 2> /dev/null ||
        printf '%s\n' "[MIME Cache]" "image/jpeg=Paint.desktop;" "image/png=Paint.desktop;" "x-scheme-handler/mailto=Post.desktop;" > "$own/mimeinfo.cache"
    sleep 1
}
# From here on there is no xdg-terminal-exec.
without() {
    mkdir ~/system; ln -s /usr/bin/* "$(command -v hyprctl)" ~/system; rm ~/system/xdg-terminal-exec; export PATH="/mgem/bin:$HOME/system"
}
# Puts a script in the place of MGEM's own terminal, which is the one that is tried first.
stand_in() { printf '#!/usr/bin/bash\n%s\n' "$1" > ~/system/mgem-terminal; chmod +x ~/system/mgem-terminal; }
got() { sleep 0.8; paste -sd' ' /tmp/got 2> /dev/null; rm -f /tmp/got; }

# Opens the list for a line of the panel that is open.
# The panel finds it when the programs have been read, which takes a while on a busy computer. Then the line is dark.
choose() {
    type -M ctrl f -m ctrl; type "$1"; sleep 0.5
    for _ in $(seq 60); do
        [ "$(grim -g "520,160 1x1" -t ppm - | tail -c 3 | od -An -tu1 | tr -s ' ')" = " 0 0 0" ] && break
        sleep 0.1
    done
    sleep 0.3; type -k Return; sleep 0.4; type -k space; sleep 0.5
}

case "$1" in
keep)
    programs; keep() { bash "$kinds" keep "$1" terminal | paste -sd,; }
    check "kitty is the usual one" "$(bash "$kinds" of terminal | paste -sd,) $(ls "$list" 2> /dev/null)" "type terminal,usual kitty "
    check "another is chosen" "$(keep Aterm) $(listed)" "type terminal,usual Aterm Aterm.desktop"
    # Names of one length within one minute: xdg-terminal-exec would answer with what it remembers.
    sed 's/Aterm/Bterm/' "$own/Aterm.desktop" > "$own/Bterm.desktop"; usual > /dev/null; xdg-terminal-exec true; sleep 0.5
    check "and at once another" "$(keep Bterm) $(usual) $(stat -c %a "$list")" "type terminal,usual Bterm Bterm.desktop 644"
    mkdir ~/dots; printf '# mine\n/enable_cache\nAterm.desktop\n-foot.desktop\nxterm.desktop' > ~/dots/list; chmod 600 ~/dots/list; ln -sf ~/dots/list "$list"
    check "the rest of a list of one's own stays" "$(keep kitty) $(listed)" "type terminal,usual kitty # mine,/enable_cache,kitty.desktop,-foot.desktop,xterm.desktop"
    check "and so do a link and the permissions" "$(readlink "$list") $(stat -c %a ~/dots/list) $(ls ~/dots)" "$HOME/dots/list 600 list"
    check "one that is no terminal does not count" "$(keep Paint)" "type terminal,usual xterm"
    check "nor is a name anything but a name" "$(keep 'a$(touch ~/pwned)\n;b') $(ls ~/pwned 2> /dev/null)" "type terminal,usual xterm "
    rm "$list"; printf '\t Aterm.desktop \nxterm.desktop\n' > "$list"
    check "a line with room before it is one too" "$(keep kitty) $(listed)" "type terminal,usual kitty kitty.desktop,xterm.desktop"
    chmod 444 "$list"
    check "a list that is not to be written stays" "$(keep Aterm) $(listed)" "type terminal,usual kitty,failed kitty.desktop,xterm.desktop"
    rm "$list"; ln -s "$list" "$list"
    check "and so does a link to itself" "$(keep Aterm 2> /dev/null) $(readlink "$list")" "type terminal,usual kitty,failed $list"
    rm "$list"; echo Aterm.desktop > ~/.config/hyprland-xdg-terminals.list
    check "a list for this desktop goes before" "$(keep kitty)" "type terminal,usual Aterm,before hyprland-xdg-terminals.list"
    rm ~/.config/hyprland-xdg-terminals.list "$list"; chmod 555 ~/.config
    check "a list that cannot be written is told of" "$(keep Aterm 2> /dev/null)" "type terminal,usual kitty,failed"
    chmod 755 ~/.config
    without
    check "without xdg-terminal-exec it is still kitty" "$(keep Aterm)" "type terminal,usual kitty" ;;
kinds)
    programs; keep() { bash "$kinds" keep "$@" 2> /dev/null | paste -sd,; }
    check "a choice is told with all that is known" "$(keep Paint image/png)" \
        "type image/png,name PNG image,fits Paint,says Paint,usual Paint"
    chmod 444 ~/.config/mimeapps.list
    check "a list that is not to be written stays" "$(keep mgem-pictures image/png | grep -oE 'usual.*')" "usual Paint,failed"
    chmod 644 ~/.config/mimeapps.list; chmod 555 ~/.config
    check "and what was usual is told when it cannot be" "$(keep mgem-pictures image/png | grep -oE 'usual.*')" "usual Paint,failed"
    chmod 755 ~/.config
    cp "$own/Paint.desktop" "$own/-x.desktop"; sed -i 's/=Paint.desktop;/=Paint.desktop;-x.desktop;/' "$own/mimeinfo.cache"
    check "a name that gio takes for an option is not offered" "$(bash "$kinds" of image/png | grep -c 'says -x')" 0
    echo "image/png=Paint.desktop" | sed '1i [Default Applications]' > ~/.config/mgem-mimeapps.list
    check "a list for this desktop is named" "$(keep mgem-pictures image/png | grep -oE 'usual.*')" "usual Paint,before mgem-mimeapps.list"
    mkdir ~/fake; printf '#!/bin/sh\nprintf "uri: %%s\\ntype: regular\\n" "$3"\n' > ~/fake/gio
    printf '#!/bin/sh\necho "$MGEM_FOLDER"\n' > ~/fake/quickshell; chmod +x ~/fake/*
    for row in "file:///a.txt file:///" "file:///home/a.txt file:///home" "sftp://host/a.txt sftp://host/"; do
        check "the folder of ${row% *}" "$(PATH="$HOME/fake:$PATH" mgem-files "${row% *}")" "${row#* }"
    done
    names="$(sed -n '/^const purposes/,/^};/p' /mgem/qml/Mgem/Launcher/DefaultRules.js | grep -oE '"(text|image|audio|video|application|inode)/[^"]+"' | tr -d '"')"
    check "the kinds have names that the system knows" "$(for name in $names; do [ -e "/usr/share/mime/$name.xml" ] || echo "$name"; done)" ""
    check "and there are many" "$(($(echo "$names" | wc -l) > 40))" 1 ;;
page)
    programs; mgem-control > /tmp/control.log 2>&1 & sleep 2.5
    choose "default terminal"; picture terminals
    type "ater" -k Return
    soon "a terminal is chosen" Aterm.desktop usual; picture page
    choose "for pictures"; picture pictures; type "paint" -k Return
    soon "a program for pictures" Paint.desktop of image/jpeg; sleep 0.5; picture others
    check "for what it opens" "$(of image/png) $(of image/webp)" "Paint.desktop mgem-pictures.desktop"
    check "both in the file that all desktops read" "$(sed '/^\[Added/,$d' ~/.config/mimeapps.list | grep -c Paint)" 2
    echo kitty.desktop > ~/.config/mgem-xdg-terminals.list
    choose "default terminal"; type "aterm" -k Return; sleep 1; picture before
    type -k Escape; sleep 0.8
    check "Cancel leaves them as they are" "$(classes) $(of image/jpeg) $(listed)" " Paint.desktop Aterm.desktop"
    check "nothing went wrong" "$(faults)" "" ;;
second)
    programs; program View "MimeType=image/jpeg;image/png;"
    sed -i 's/=Paint.desktop;/&View.desktop;/' "$own/mimeinfo.cache"; sleep 1
    mgem-control > /tmp/control.log 2>&1 & sleep 2.5
    for name in View Paint View; do
        choose "for pictures"; type "$name" -k Return; soon "$name is chosen" "$name.desktop" of image/png
    done
    picture second
    check "for all that it opens" "$(of image/jpeg) $(of image/webp)" "View.desktop mgem-pictures.desktop"
    chmod 555 ~/.config; choose "for pictures"; type "paint" -k Return; sleep 1.5; picture refused
    check "one that cannot be saved changes nothing" "$(of image/jpeg)" View.desktop; chmod 755 ~/.config
    check "nothing went wrong" "$(faults)" "" ;;
close)
    programs; mkdir ~/slow; sed -i '/^MimeType/s/$/image\/webp;image\/gif;image\/bmp;image\/tiff;image\/avif;/' "$own/Paint.desktop"
    for type in webp gif bmp tiff avif; do echo "image/$type=Paint.desktop;" >> "$own/mimeinfo.cache"; done
    printf '#!/bin/sh\n[ "$1 $#" != "mime 3" ] || sleep 0.4\nexec /usr/bin/gio "$@"\n' > ~/slow/gio
    printf '#!/bin/sh\nsleep 1\nexec /usr/bin/awk "$@"\n' > ~/slow/awk; chmod +x ~/slow/*; export PATH="$HOME/slow:$PATH"
    panel() { mgem-control > /tmp/control.log 2>&1 & sleep 2.5; choose "$1"; }
    panel "for pictures"; type "paint" -k Return -k Escape -k Escape
    check "the panel is closed before all is written" "$(classes) $(($(cat ~/.config/mimeapps.list 2> /dev/null | grep -c =Paint) < 7))" " 1"
    written() { sed '/^\[Added/,$d' ~/.config/mimeapps.list | grep -c =Paint; }
    soon "a choice for several kinds is made whole" 7 written
    panel "default terminal"; type "ater" -k Return -k Escape -k Escape
    soon "and that of a terminal" Aterm.desktop listed
    check "with nothing left beside it" "$(ls ~/.config | grep -c xdg-term)" 1 ;;
start)
    programs
    key() { type -M logo -k Return -m logo; sleep 1.5; }
    hyprctl eval 'hl.config({ input = { resolve_binds_by_sym = true } })' > /dev/null
    key; soon "the key starts kitty" kitty classes
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; soon "and it is closed" "" classes
    bash "$kinds" keep Aterm terminal > /dev/null
    key; check "the key starts the chosen one" "$(got) $(classes)" "[Aterm] "
    point 88 14; click; sleep 0.5; picture menu; type -k Home -k Down -k Return
    check "and so does the menu" "$(got)" "[Aterm]"
    mgem launch; sleep 0.5; type "inside" -k Return
    check "a program for the terminal starts in it" "$(got)" "[Aterm][--run][$HOME/bin/say][Inside]"
    printf '\1' > ~/a.jpg; cp "$own/Inside.desktop" /tmp; echo "MimeType=image/jpeg;" >> "$own/Inside.desktop"
    gio mime image/jpeg Inside.desktop > /dev/null; gio open ~/a.jpg
    check "and so does one that GIO starts" "$(got)" "[Aterm][--run][$HOME/bin/say][Inside][$HOME/a.jpg]"
    rm "$own/Aterm.desktop"; key
    soon "when it is gone the usual one starts" kitty classes
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; soon "and is closed" "" classes
    mkdir ~/"a b"; gio open ~/"a b"; soon "a folder opens in MGEM's file window" "Home/a b/" titles
    mgem-files "file://$HOME/a.jpg" > /dev/null 2>&1 &
    soon "and a file shows the one it is in" "Home/ Home/a b/" titles
    kill $(hyprctl -j clients | jq '.[].pid'); soon "they are closed" "" classes; bash "$kinds" keep kitty terminal > /dev/null
    program Gone "Categories=TerminalEmulator;"; sed -i 's/^Exec=.*/Exec=no-such-program/' "$own/Gone.desktop"
    echo Gone.desktop > "$list"; mgem terminal -- sleep 30 & soon "one whose program is gone does not leave you without" kitty classes
    kill $(hyprctl -j clients | jq '.[].pid'); soon "that is closed" "" classes
    without; mgem terminal & soon "nor does a computer without xdg-terminal-exec" kitty classes
    printf '#!/usr/bin/bash\necho own "$@"\n' > ~/system/mgem-terminal; chmod +x ~/system/mgem-terminal
    check "MGEM's own goes before kitty where it is installed" "$(mgem terminal -- a "b c")" "own -- a b c"
    kill $(hyprctl -j clients | jq '.[].pid'); soon "all are closed" "" classes
    printf '#!/usr/bin/bash\nexit 255\n' > ~/system/mgem-terminal
    mgem terminal 2> /tmp/said & soon "when it cannot start the next one opens" kitty classes
    check "and that is told" "$(grep -c 'mgem-terminal could not start: it ended with 255' /tmp/said)" 1
    kill $(hyprctl -j clients | jq '.[].pid'); soon "that is closed too" "" classes
    printf '#!/usr/bin/bash\nrm "$MGEM_TERMINAL_NOTE"\nexec kitty\n' > ~/system/mgem-terminal
    mgem terminal & soon "one that has a window" kitty classes; sleep 0.5
    kill -KILL $(hyprctl -j clients | jq '.[].pid'); sleep 2
    check "is not followed by another when it ends with an error" "$(classes)" ""
    printf '#!/usr/bin/bash\nrm "$MGEM_TERMINAL_NOTE"\n"${@:2}"\n' > ~/system/mgem-terminal
    mgem terminal -- bash -c 'echo ran >> /tmp/ran; exit 7' > /dev/null 2>&1
    check "and a command that fails is not run again" "$? $(cat /tmp/ran) $(classes)" "7 ran "
    printf '#!/usr/bin/bash\nexit 1\n' > ~/system/mgem-terminal; ln -sf ~/system/mgem-terminal ~/system/kitty
    check "with none at all it says so" "$(mgem terminal 2>&1 | tail -n 1)" "mgem: no terminal could be opened" ;;
fails)
    without
    stand_in 'rm "$MGEM_TERMINAL_NOTE"; "${@:2}"; exit 255'
    mgem terminal -- bash -c 'echo ran >> /tmp/ran' 2> /dev/null
    check "a command is not run again when the window is lost after it" "$? $(cat /tmp/ran) $(classes)" "255 ran "
    stand_in 'exec sleep 1001'
    asleep() { cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ' | grep -o '[s]leep 1001' | sort -u; }
    mgem terminal & told=$!; soon "a terminal without a window runs" "sleep 1001" asleep
    kill $told; wait $told; check "a signal is passed on at once" "$? $(asleep)" "143 "
    stand_in 'rm "$MGEM_TERMINAL_NOTE"; kitty sh -c "sleep 2"; exit 1'
    mgem terminal 2> /dev/null; check "a window of another process counts too" "$? $(classes)" "1 "
    stand_in 'exit 255'
    mkdir -m 700 /tmp/shut; ln -s "$XDG_RUNTIME_DIR"/* /tmp/shut; chmod 500 /tmp/shut
    XDG_RUNTIME_DIR=/tmp/shut timeout 6 mgem terminal -- touch /tmp/noted 2> /tmp/said
    check "it does without a runtime folder that it can write in" "$(ls /tmp/noted)" /tmp/noted
    check "no note is left" "$(ls "$XDG_RUNTIME_DIR" /tmp | grep -c '^mgem-terminal\.')" 0 ;;
hangs)
    without; stand_in 'exec sleep 1000'
    mgem terminal 2> /tmp/hangs &
    mgem terminal -- touch /tmp/twice 2> /dev/null & given=$!
    env -u HYPRLAND_INSTANCE_SIGNATURE mgem terminal 2> /tmp/unseen & unseen=$!
    sleep 15; check "nothing opens before the 20 seconds" "$(classes)" ""
    for _ in $(seq 100); do [ -z "$(classes)" ] || break; sleep 0.1; done; sleep 2
    check "after them another opens, but not with a command" "$(classes) $(ls /tmp/twice 2> /dev/null)" "kitty "
    check "and that is told" "$(grep -c '^mgem: mgem-terminal has no window after 20 seconds' /tmp/hangs)" 1
    check "without an answer from Hyprland none is taken for one that hangs" "$(kill -0 $unseen && cat /tmp/unseen)" ""
    kill $given $unseen ;;
terminals)
    printf '#!/usr/bin/bash\nprintf "[%%q]" "$@" > /tmp/got\nsleep 1.5\n' > ~/tell; chmod +x ~/tell
    for id in $(bash /mgem/qml/Mgem/Launcher/entries.sh | sed -n 's/^terminal //p'); do
        bash "$kinds" keep "$id" terminal > /dev/null; rm -f /tmp/got
        hyprctl eval "hl.dispatch(hl.dsp.exec_cmd('xdg-terminal-exec -- $HOME/tell -e \"a b\" \"\" \"c;d\"'))" > /dev/null
        for _ in $(seq 50); do [ -s /tmp/got ] && break; sleep 0.1; done
        check "$id" "$(cat /tmp/got 2> /dev/null)" "$(printf '[%q]' -e 'a b' '' 'c;d')"
        sleep 2
    done ;;
esac
exit "$failed"
