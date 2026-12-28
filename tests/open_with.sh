#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks opening files with a program that the person chooses. The parts:
#   open_with.sh kinds     what the system is asked, and names of files on their way to a program, in "dev run"
#   open_with.sh unknown   a file that no program is known for, and keeping the choice
#   open_with.sh choose    "Open with..." in a file window, and which programs are there
#   open_with.sh several   the same for several files, and that the window is in front of its own
#   open_with.sh found     programs that are left out, one in a terminal, and choosing with the mouse
#   open_with.sh desktop   the same on the desktop, and for a program
#   open_with.sh trash     the same for a file in the trash
#   open_with.sh terminal  a usual program that needs a terminal which GIO does not know
#   open_with.sh changes   programs that come and go while the window is there
#   open_with.sh quoted    programs that would read the name of a file as a command
#   open_with.sh slow      a system that does not answer, and a file that becomes a program
#   open_with.sh many      more files than are opened at a time
#   open_with.sh none      a computer without any program that takes files
# All but the first run in a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives them
# "point", "click", "double" and "type". The programs are made up and write down what they were given.
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This writes .desktop files, so it runs only in the container." >&2; exit 2; }
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
own=~/.local/share/applications
tools=/mgem/qml/Mgem/Launcher

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" / ")'; }
picture() { grim "/mgem/.project/tools/check/tmp-open-$1.png" 2> /dev/null; }
# Waits up to four seconds for what a command prints to become this.
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 40); do found="$("${@:3}")"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
# What was started since the last time, a line for each: the name and each word it was given.
got() { sleep 0.8; sort /tmp/got 2> /dev/null | sed "s|$HOME|~|g" | paste -sd' '; rm -f /tmp/got; }

program() { # name, code for files, further lines
    printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=$1" "Exec=$HOME/bin/say $1 $2" "${@:3}" > "$own/$1.desktop"
}
programs() {
    mkdir -p "$own" ~/bin ~/work
    printf '#!/usr/bin/bash\n{ printf "[%%q]" "$@"; echo; } >> /tmp/got\n' > ~/bin/say
    chmod +x ~/bin/say
    program Apple %f "MimeType=application/x-apple;"
    program Banana "--all %F" "MimeType=application/x-apple;"
    program Cherry %u
    program Damson "" "MimeType=application/x-apple;"
    program Elder %f "NoDisplay=true" "MimeType=application/x-apple;"
    program Fig %f "OnlyShowIn=KDE;"
    program Grape %f "Terminal=true" "MimeType=application/x-grape;"
    # As update-desktop-database writes it, which is not here.
    printf '%s\n' "[MIME Cache]" "application/x-apple=Apple.desktop;Banana.desktop;Damson.desktop;Elder.desktop;" \
        "application/x-grape=Grape.desktop;" > "$own/mimeinfo.cache"
    # Kinds of files that nothing else knows.
    mkdir -p ~/.local/share/mime/packages
    cat > ~/.local/share/mime/packages/made-up.xml <<'XML'
<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
<mime-type type="application/x-apple"><comment>Apple &amp; pear</comment><comment xml:lang="sv">Fel</comment><glob pattern="*.apple"/></mime-type>
<mime-type type="application/x-grape"><comment>Grape</comment><glob pattern="*.grape"/></mime-type>
<mime-type type="application/x-plum"><comment>Plum</comment><glob pattern="*.plum"/></mime-type>
</mime-info>
XML
    update-mime-database ~/.local/share/mime
}
window() { mgem-files ~/work > /tmp/files.log 2>&1 & sleep 2.5; }
faults() { grep -E 'ERROR|TypeError|ReferenceError|Launcher/' /tmp/files.log | head -5; }
# The first file in the window, and "Open with..." for it.
first() { point 377 230; }
with() { click right; sleep 0.4; type -k Home -k Down -k Return; sleep 1.2; }
# The same for several files, for which there is no "Open".
with_all() { click right; sleep 0.4; type -k Home -k Return; sleep 1.2; }

case "$1" in
kinds)
    programs
    of() { bash "$tools/kinds.sh" of "$@" | paste -sd,; }
    check "a kind with programs" "$(of application/x-apple)" "name Apple & pear,fits Apple,fits Banana,fits Damson,fits Elder,usual Apple"
    check "one without" "$(LANGUAGE=sv LANG=sv_SE.UTF-8 of application/x-plum)" "name Plum"
    check "the usual one is changed" "$(bash "$tools/kinds.sh" keep application/x-plum Cherry | paste -sd,)" "fits Cherry,usual Cherry"
    check "in the file that all desktops read" "$(grep -c '^application/x-plum=Cherry.desktop' ~/.config/mimeapps.list)" 2
    check "one that cannot be kept is told by nothing" "$(bash "$tools/kinds.sh" keep application/x-plum Nothing 2> /dev/null)" ""
    chmod 555 ~/.config
    check "nor by one that cannot be written" "$(bash "$tools/kinds.sh" keep application/x-plum Apple 2> /dev/null)" ""
    chmod 755 ~/.config
    printf '[Default Applications]\napplication/x-plum=Apple.desktop\n' > ~/.config/mgem-mimeapps.list
    check "one that MGEM has for itself goes before" "$(bash "$tools/kinds.sh" keep application/x-plum Cherry | grep usual)" "usual Apple"
    start() { bash "$tools/start.sh" ~/bin/say "$@"; got; }
    check "a path of any name" "$(start $'\1file:///a%20b/%27%22%25%5Cn%24(x)%0A-\1' $'--f=\1file:///%C3%A9\1.' "")" \
        "$(printf '[%q]' $'/a b/\'"%\\n$(x)\n-' '--f=/é.' "")"
    check "also one that is no text, and one that ends in a line feed" "$(start $'\1file:///%FF%0A\1')" "$(printf '[%q]' $'/\xff\n')"
    check "what has no path stays an address" "$(start $'\1trash:///a%20b\1')" "[trash:///a%20b]"
    check "words of the program stay as they are" "$(start '%41\n' 'a b')" "$(printf '[%q]' '%41\n' 'a b')" ;;
unknown)
    programs; printf '\1\2' > ~/work/one.plum; window
    first; double
    soon "a file that no program is known for asks for one" "Home/work/ / Open with" titles; sleep 0.5; picture unknown
    type -k Return
    check "Return alone opens nothing" "$(got) $(titles)" " Home/work/ / Open with"
    type -k Escape; sleep 0.3
    check "Escape closes it" "$(titles)" "Home/work/"
    double; sleep 1.5; type "cher" -k Return
    check "one that is typed opens it" "$(got) $(titles)" "[Cherry][~/work/one.plum] Home/work/"
    double; sleep 1.5
    check "without being kept" "$(titles) $(ls ~/.config/mimeapps.list 2> /dev/null)" "Home/work/ / Open with "
    # Always is the first button after the box.
    type "cher" -k Tab -k space; picture always; type -M shift -k Tab -m shift -k Return
    check "it opens" "$(got)" "[Cherry][~/work/one.plum]"
    double
    check "and is the usual one from then on" "$(got) $(titles)" "[Cherry][~/work/one.plum] Home/work/"
    mkdir -p ~/.config; printf '[Default Applications]\napplication/x-plum=Banana.desktop\n' > ~/.config/mgem-mimeapps.list
    with; type "cher" -k Tab -k space -M shift -k Tab -m shift -k Return; got > /dev/null; picture kept-not
    double
    check "MGEM's own list goes before it" "$(got)" "[Banana][--all][~/work/one.plum]"
    rm ~/.config/mgem-mimeapps.list; chmod -x ~/bin/say; sleep 0.2; rm "$own/Cherry.desktop"
    double; soon "a program that is gone is asked for again" "Home/work/ / Open with" titles
    check "nothing went wrong" "$(faults)" "" ;;
choose)
    programs; printf '\1\2' > ~/work/one.apple; window
    first; with; picture choose
    check "the menu asks" "$(titles)" "Home/work/ / Open with"
    type -k Return
    check "the usual one is lit" "$(got)" "[Apple][~/work/one.apple]"
    with; type -k Down -k Return
    check "then another that says it opens these" "$(got)" "[Banana][--all][~/work/one.apple]"
    with; type -k Down -k Down -k Return
    check "then the others, without those that take no files" "$(got)" "[Cherry][~/work/one.apple]"
    check "nothing went wrong" "$(faults)" "" ;;
several)
    programs; names=($'-a b' $'c\'"%41' $'d\ne')
    for name in "${names[@]}"; do printf '\1\2' > ~/work/"$name.apple"; done
    window; first; with
    check "the window stands over its own" "$(hyprctl -j clients | jq -r '[.[].title] | join(" < ")')" "Home/work/ < Open with"
    hyprctl dispatch 'hl.dsp.focus({ window = "title:Home/work/" })' > /dev/null; sleep 0.3
    point 300 600; click right; sleep 0.4; type -k Escape; type -M ctrl -k a -m ctrl
    # The menu key is not there, so the pointer goes to what is seen of the first file.
    point 335 230; with_all; picture twice
    check "asked again, it is there once" "$(titles)" "Home/work/ / Open with"
    type -k Escape; sleep 0.3
    first; click; type -M ctrl -k a -m ctrl; with_all; picture several; type "banana" -k Return
    check "several go to one that takes them all, whatever their names" "$(got | tr -d '\n')" \
        "$(printf '[Banana][--all]'; printf '%s\0' "${names[@]}" | sort -z | while IFS= read -r -d '' name; do printf '[%q]' "$HOME/work/$name.apple" | sed "s|$HOME|~|g"; done)"
    with_all; type "apple" -k Return
    check "and one by one to one that does not" "$(got | grep -o '\[Apple\]' | wc -l)" 3
    check "nothing went wrong" "$(faults)" "" ;;
desktop)
    programs; printf '#!/bin/sh\ntouch ~/started\n' > ~/Desktop/tool.sh; chmod +x ~/Desktop/tool.sh
    sleep 2.5; point 63 330; double; sleep 1.2; picture refused
    check "a program is not opened, and no other is asked for" "$(titles) $(ls ~/started 2> /dev/null)" "Not opened "
    type -k Escape; sleep 0.3
    with; picture program
    check "Open with... may give it to one" "$(titles)" "Open with"
    # The first button is the one to cancel then.
    type "cher" -k Tab -k space
    check "but not always" "$(got) $(titles)" " "
    with; type "cher" -k Return
    check "it gets the file" "$(got)" "[Cherry][~/Desktop/tool.sh]"
    rm ~/Desktop/tool.sh; printf '\1\2' > ~/Desktop/"a b.plum"; sleep 2.5
    point 63 330; double; soon "a file that no program is known for" "Open with" titles; sleep 0.5
    type "cher" -k Return
    check "is opened from the desktop" "$(got)" "[Cherry][~/Desktop/a\\ b.plum]" ;;
trash)
    programs; printf '\1\2' > ~/Desktop/"a b.plum"
    gio trash ~/Desktop/"a b.plum"
    # Without the desktop there are inotify instances left, one of which the trash service needs. It starts again by itself,
    # before the window that needs some too.
    for process in /proc/[0-9]*; do
        if { tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null | grep -qE '^quickshell.*apps/shell.qml|gvfsd-trash|xdg-desktop-portal'; then kill "${process#/proc/}"; fi
    done
    sleep 1
    # From Hyprland, whose bus has the trash.
    hyprctl eval "hl.dispatch(hl.dsp.exec_cmd('gio list trash:/// > /dev/null; mgem-files trash:///'))" > /dev/null; sleep 3
    first; with; picture trash; type "apple" -k Return
    check "one that needs a path is not there for a file in the trash" "$(got) $(titles)" " Open with / Trash/"
    type -M ctrl -k a -m ctrl; type "cher" -k Return
    check "another gets its address" "$(got)" "[Cherry][trash:///a%20b.plum]" ;;
terminal)
    programs; printf '\1\2' > ~/work/one.grape
    # GIO finds no terminal then.
    mkdir ~/system; ln -s /usr/bin/* ~/system; rm ~/system/xterm
    export PATH="/mgem/bin:$HOME/system"
    check "GIO cannot start it" "$(gio open ~/work/one.grape 2>&1 | grep -ci terminal)" 1
    window; first; double; sleep 1.5
    check "it is opened in ours" "$(got) $(titles)" "[Grape][~/work/one.grape] Home/work/"; picture terminal
    check "nothing went wrong" "$(faults)" "" ;;
found)
    programs; printf '\1\2' > ~/work/one.apple; window; first
    for hidden in damson elder fig; do
        with; type "$hidden" -k Return
        check "$hidden is not there" "$(got) $(titles)" " Home/work/ / Open with"
        type -k Escape; sleep 0.3
    done
    with; type "grape" -k Return; sleep 1
    check "one in a terminal" "$(got)" "[Grape][~/work/one.apple]"
    with
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.title == "Open with") | "\(.at[0]) \(.at[1])"')
    # The second line of the list.
    point $((x + 150)) $((y + 206)); click; sleep 0.8
    check "one click only selects" "$(got) $(titles)" " Home/work/ / Open with"
    double
    check "two open" "$(got) $(titles)" "[Banana][--all][~/work/one.apple] Home/work/"
    check "nothing went wrong" "$(faults)" "" ;;
changes)
    programs; printf '\1\2' > ~/work/one.apple; window; first; with
    add() { printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=$1" "Exec=/bin/true" > "$own/$1.desktop"; sleep 2; }
    type -k Down; add Aardvark; type -k Return
    check "a new program does not change which one is lit" "$(got)" "[Banana][--all][~/work/one.apple]"
    with; type -k Down -k Down -k Tab -k space; add Zebra; type -M shift -k Tab -m shift -k Return
    check "nor which one is kept" "$(got) $(grep -m 1 x-apple ~/.config/mimeapps.list)" "[Cherry][~/work/one.apple] application/x-apple=Cherry.desktop"
    with; type "bana"; rm "$own/Banana.desktop"; sleep 2; picture gone; type -k Return
    check "one that is gone is not replaced" "$(got) $(titles)" " Home/work/ / Open with"
    kill %1; soon "the window goes with its own" "" titles
    check "nothing went wrong" "$(faults)" "" ;;
quoted)
    programs; own_name='a$(touch pwned);touch pwned.grape'
    printf '%s\n' "[Desktop Entry]" "Type=Application" "Name=Quoted" "Exec=sh -c \"$HOME/bin/say Quoted %f\"" > "$own/Quoted.desktop"
    sed "s/Name=Quoted/Name=Terminal/; \$aTerminal=true" "$own/Quoted.desktop" > "$own/Terminal.desktop"
    printf '%s\n' "[MIME Cache]" "application/x-grape=Terminal.desktop;Quoted.desktop;" > "$own/mimeinfo.cache"
    printf '\1\2' > ~/work/"$own_name"
    # GIO finds no terminal then.
    mkdir ~/system; ln -s /usr/bin/* ~/system; rm ~/system/xterm; export PATH="/mgem/bin:$HOME/system"
    made() { find / -name 'pwned*' 2> /dev/null; }
    window; first; with; type "quoted" -k Return; sleep 0.5
    check "a program with the file in quotes is not there" "$(got) $(made) $(titles)" "  Home/work/ / Open with"
    type -k Escape; sleep 0.3; double; sleep 2.5; picture quoted
    check "nor is a usual one in a terminal started" "$(got) $(made) $(titles)" "  Home/work/"
    check "nothing went wrong" "$(faults)" "" ;;
slow)
    # A gio that does what the files in the home folder say.
    programs; mkdir ~/slow; printf '\1\2\3' > ~/work/thing
    cat > ~/slow/gio <<'SH'
#!/usr/bin/bash
if [ "$1" = open ]; then
    [ ! -e ~/swap ] || { printf '#!/bin/sh\n' > ~/work/thing; chmod +x ~/work/thing; }
    [ ! -e ~/hold ] || touch ~/wait
    exit 2
fi
[ ! -e ~/wait ] || sleep 60
exec /usr/bin/gio "$@"
SH
    chmod +x ~/slow/gio; export PATH="$HOME/slow:$PATH"; window; first
    touch ~/hold; double; sleep 2; picture slow
    check "something is seen while the answer is waited for" "$(titles)" "Home/work/ / Open with"
    type "cher" -k Return
    check "nothing is opened before it is there" "$(got) $(titles)" " Home/work/ / Open with"
    sleep 17; picture slow-end
    check "the wait has an end" "$(titles)" "Home/work/"
    rm ~/hold ~/wait; touch ~/swap; double; sleep 2.5; picture swapped
    check "the window does not come by itself for a program" "$(titles)" "Home/work/"
    check "nothing went wrong" "$(faults)" "" ;;
many)
    programs; for i in $(seq 60); do printf '\1\2' > ~/work/$i.apple; done; window
    first; click; type -M ctrl -k a -m ctrl; with_all; type "banana" -k Return
    check "sixty files go to a program that takes them all" "$(got | grep -o '\.apple\]' | wc -l)" 60
    with_all; type "apple" -k Return; sleep 0.5; picture many
    check "but no program is started sixty times" "$(got) $(titles)" " Home/work/"
    for i in $(seq 61 1001); do printf '\1\2' > ~/work/$i.apple; done; sleep 6
    first; click; type -M ctrl -k a -m ctrl; with_all; sleep 1; picture too-many
    check "more than a thousand are not looked at" "$(titles)" "Home/work/"
    check "nothing went wrong" "$(faults)" "" ;;
none)
    mkdir -p ~/work ~/none; ln -s /usr/share/mime ~/none/mime; printf '\1\2' > ~/work/one.plum
    export XDG_DATA_DIRS="$HOME/none"; window
    first; double; soon "the window comes also when there is no program" "Home/work/ / Open with" titles; sleep 0.5; picture none
    type -k Down -k Return; sleep 0.5
    check "and nothing can be chosen" "$(titles)" "Home/work/ / Open with" ;;
esac
exit "$failed"
