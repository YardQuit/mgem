#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks completion in Bash: that it offers what the usage of each program names and no more, the names of themes,
# layouts, sizes, programs, parts, settings and files, the words that a setting can be,
# what a real Tab leaves on the line for hostile names, that a Tab changes,
# starts and prints nothing, and that it is quick. The programs stand in a scratch folder as the package installs
# them, with a made-up home. Needs no screen: "dev run tests/completion.sh".
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
cd "$(dirname "$0")/.." || exit 1
project=$PWD failed=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

# As installed, but for the helper that resets, which is looked for in the scratch folder. The stand-in says for
# --help what the helper's source says, and notes how it was called.
mkdir -p "$work"/usr/{bin,libexec,share/mgem/qml} "$work"/{spies,home,files}
cp bin/mgem* terminal/bin/mgem-terminal "$work/usr/bin/"
cp -r qml/Mgem "$work/usr/share/mgem/qml/"
cp -r apps "$work/usr/share/mgem/"
sed -i "s|/usr/share/mgem|$work/usr/share/mgem|g" "$work/usr/bin/mgem"
sed -i "s|/usr/libexec/mgem-reset|$work/usr/libexec/mgem-reset|g" "$work/usr/bin/mgem"
{
    sed -n '/^const usage = `/,/^`/{s/^const usage = `//;/^`/d;p}' helpers/cmd/mgem-reset/main.go
    echo "Parts:"
    sed -n 's/^\t{"\([a-z]*\)", "\(.*\)",.*/  \1 \2/p' helpers/cmd/mgem-reset/parts.go
    sed -n 's/^\t{everything, "\(.*\)",.*/  all \1/p' helpers/cmd/mgem-reset/parts.go
    printf '\nIt asks first.\n'
} > "$work/help"
cat > "$work/usr/libexec/mgem-reset" << END
#!/usr/bin/sh
[ "\$*" = --help ] || echo "mgem-reset \$*" >> "$work/ran"
cat "$work/help"
END
# What a Tab has no business with.
for spy in quickshell hyprctl gio sudo su pkexec notify-send xdg-open systemctl; do
    printf '#!/usr/bin/sh\necho "%s $*" >> "%s/ran"\n' "$spy" "$work" > "$work/spies/$spy"
done
# Quickshell does run for the words of a setting, which the program that reads the settings knows.
cat > "$work/spies/quickshell" << END
#!/usr/bin/sh
case "\$*" in
    */apps/settings.qml) exec "$(command -v quickshell)" "\$@" ;;
    *) echo "quickshell \$*" >> "$work/ran" ;;
esac
END
chmod 755 "$work"/usr/libexec/* "$work"/spies/*
export QML_IMPORT_PATH="$work/usr/share/mgem/qml"

export HOME="$work/home" XDG_DATA_DIRS="$work/system" XDG_CURRENT_DESKTOP=MGEM:Hyprland
export PATH="$work/spies:$work/usr/bin:$PATH"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_RUNTIME_DIR MGEM_USUAL
config=$HOME/.config/mgem themes=$HOME/.local/share/mgem/themes programs=$work/system/applications
mkdir -p "$config" "$themes" "$programs"
cd "$work/files" || exit 1
. "$project/completions/mgem"

# Sets COMPREPLY as for a Tab at the end of a line. What it says on the way goes to a file that has to stay empty.
tab() {
    local COMP_LINE=$1 COMP_POINT=${#1} COMP_WORDS COMP_CWORD
    read -ra COMP_WORDS <<< "$1"
    while [[ ${COMP_WORDS[0]} == *=* ]]; do COMP_WORDS=("${COMP_WORDS[@]:1}"); done
    [[ $1 != *" " ]] || COMP_WORDS+=("")
    COMP_CWORD=$((${#COMP_WORDS[@]} - 1))
    # Outside a Tab there is no compopt, which the calls put up with.
    _mgem_complete "${COMP_WORDS[0]}" "${COMP_WORDS[COMP_CWORD]}" "" 2>> "$work/errors"
}
# The offers for a line, sorted, on one line.
offers() {
    tab "$1"
    ((!${#COMPREPLY[@]})) || printf '%s\n' "${COMPREPLY[@]}" | LC_ALL=C sort | paste -sd' '
}
sorted() { tr ' ' '\n' | grep . | LC_ALL=C sort -u | paste -sd' '; }
offered() { tab "$1"; printf '%s\n' "${COMPREPLY[@]}" | grep -qxF -- "$2" && echo yes || echo no; }

# What there is to name.
echo '{}' > "$themes/clay.json"; echo '{}' > "$themes/own_1.json"
echo '{}' > "$themes/Not a theme.json"; echo '{}' > "$themes/\$(touch pwned).json"
printf '%s' '{ "stripUses": [{"name": "1", "layout": "Gone"}],
  "stripLayouts": [ {"name": "Code", "widths": [50, 50]}, {"widths": [100], "name": "Wide one"},
    {"name": "-dash", "widths": [100]}, {"name": "new\nline", "widths": [100]} ],
  "windowSizes": [{"name": "800x600"}, {"name": "$(touch pwned)"}], "other": {"stripLayouts": [{"name": "Deep"}]} }' \
    > "$config/settings.json"
entry() { printf '%s\n' "[Desktop Entry]" "Name=A program" "$2" "${3-}" > "$programs/$1.desktop"; }
entry editor "Exec=true"
entry "two words" "Exec=true"
entry '$(touch pwned)' "Exec=true"
entry secret "Exec=true" "NoDisplay=true"
entry removed "Exec=true" "Hidden=true"
entry other "Exec=true" "OnlyShowIn=KDE;"
entry missing "Exec=true" "TryExec=no-such-program"
entry link "Type=Link"
entry action "Type=Application" $'[Desktop Action new]\nExec=true'

mkdir -p "$HOME/.ssh"
printf '%s\n' 'Host nas "pi"' '  HostName 192.0.2.1' 'Host *.example.org !bad $(touch pwned) -oX=y' 'host=old' 'Match host never' \
    > "$HOME/.ssh/config"

# The usage and the completion say the same. Each way that the usage names is typed, with a name for each word in
# capitals, and each word it has next must be offered.
usage="$(mgem 2>&1; mgem reset --help)"
check "the usage is printed" "$(grep -c '^ *\(Usage: \)\?mgem ' <<< "$usage")" \
    "$(($(grep -c '^#   mgem ' "$project/bin/mgem") + 3))"
declare -A sample=([THEME]=clay [LAYOUT]=Code [SIZE]=800x600 [ID]=editor [FILE]=none [FOLDER]=. [PART]=look
    [COMPUTER]=nas [NAME]=dark [VALUE]=true)
commands="" unknown="" missing=""
while IFS= read -r line; do
    line=${line#"${line%%mgem *}"mgem }
    line=${line%%  *}
    read -ra tokens <<< "$line"
    [[ -n ${tokens[0]-} ]] || continue
    commands+=" ${tokens[0]}"
    typed="mgem "
    for token in "${tokens[@]}"; do
        token=${token#[} token=${token%]} token=${token%...}
        [[ $token != COMMAND ]] || continue
        IFS='|' read -ra words <<< "$token"
        for word in "${words[@]}"; do
            if [[ $word == [A-Z]* ]]; then
                [[ -n ${sample[$word]-} ]] || unknown+=" $word"
                # A folder is left to readline, and a file is when the word is not the start of "none".
                [[ $word == FILE || $word == FOLDER ]] || [[ $(offered "$typed" "${sample[$word]-}") == yes ]] ||
                    missing+=" '$typed$word'"
            elif [[ $(offered "$typed" "$word") == no ]]; then
                missing+=" '$typed$word'"
            fi
        done
        word=${words[0]}
        [[ $word != [A-Z]* ]] || word=${sample[$word]-}
        typed+="$word "
    done
done < <(grep '^ *\(Usage: \)\?mgem ' <<< "$usage")
check "every word of the usage is offered" "$missing" ""
check "every word in capitals has its names" "$unknown" ""
check "the commands that are offered are those of the usage" "$(offers 'mgem ' | sorted)" "$(sorted <<< "$commands")"
# A command that the program has and its usage leaves out would be left out of the completion too.
cases="terminal $(sed -n '/^case "\$1:\$#"/,/^esac/s/^    \([a-z-]*\|--version\):.*/\1/p' "$project/bin/mgem" | tr '\n' ' ')"
check "the usage has every command" "$(sorted <<< "$commands")" "$(sorted <<< "$cases")"
check "the modes are those there are" "$(offers 'mgem mode ' | sorted)" \
    "$(sed -n 's/^const names = \[\(.*\)\];$/\1/p' "$project/qml/Mgem/Hyprland/Modes.js" | tr -d '",' | sorted)"

check "the other programs" \
    "$(offers 'mgem-control '); $(offers 'mgem-shortcuts '); $(offers 'mgem-reload '); $(offers 'mgem-lock '); $(offers 'mgem-open-terminal '); $(offers 'mgem-greeter ')" \
    "--usual --version; --layout --version; --now --version; --version wait; -- --print-id --version; --version off on try"
check "nothing after all of it" "$(offers 'mgem-control --usual ')$(offers 'mgem light ')$(offers 'mgem reload --now ')" ""
options="$(sed -n '/^while /,/^done/s/^        \(-[-a-z| ]*\)).*/\1/p' "$project/terminal/bin/mgem-terminal" |
    tr '|' ' ' | sorted)"
check "the terminal's options are all there" "$(offers 'mgem-terminal -' | sorted)" "$(sorted <<< "$options --version")"
check "a program for the terminal" "$(offered 'mgem-terminal --hold bas' bash)$(offered 'mgem-terminal -e bas' bash)" \
    yesyes
check "a command for mgem's" "$(offered 'mgem terminal -- bas' bash)" yes

check "themes" "$(offers 'mgem theme ')" "clay own_1"
check "the settings are those of the table" "$(offers 'mgem get ' | sorted)" \
    "$(mgem settings 2> /dev/null | awk '{ sub(/^[* ] /, ""); print $1 }' | sorted)"
check "a setting to set or put back" "$(offers 'mgem set fontS'); $(offers 'mgem unset promptL')" \
    "fontSize; promptLines"
check "the words of a setting" "$(offers 'mgem set firstMenu ' | sorted); $(offers 'mgem set dark ' | sorted)" \
    "both logo name; false true"
check "a word with a sign of the shell" "$(offers 'mgem set composeKey com')" "compose:menu compose:ralt"
check "no words where there are none to choose" \
    "$(offers 'mgem set fontSize ')$(offers 'mgem set nothing ')$(offers 'mgem set $(id) ')" ""
check "themes and files where a setting is one" \
    "$(offers 'mgem set theme '); $(offered 'mgem set wallpaper ' none)" "clay own_1; no"
check "the options of reading" "$(offers 'mgem settings '); $(offers 'mgem get dark ' | sorted)" \
    "--json; --json --values"
check "themes for colours" "$(offers 'mgem colours o')" "own_1"
check "layouts, and the option" "$(offers 'mgem layout ')" '--none Code Wide\ one'
check "sizes" "$(offers 'mgem size ' | sorted)" "$(sorted <<< "1920x1080 1280x720 1080x1080 1080x1920 800x600")"
check "programs that can be started" "$(offers 'mgem launch ')" '\$\(touch\ pwned\) editor two\ words'
check "computers that have a name for ssh" "$(offers 'mgem prompt send ')" "nas old pi"
check "a computer and its options" "$(offers 'mgem prompt send na'); $(offers 'mgem prompt send nas ')" "nas; --remove --yes"
check "parts" "$(offers 'mgem reset ' | sorted)" \
    "$(sorted <<< "look windows depth shortcuts screens bar keyboard all --undo --list")"
check "a second part, not the first again" "$(offers 'mgem reset look ' | sorted)" \
    "$(sorted <<< "windows depth shortcuts screens bar keyboard all --yes")"
check "after --undo and --list" "$(offers 'mgem reset --undo '); $(offers 'mgem reset --list ')" "--yes; --json"
check "after what does not exist" "$(offers 'mgem nothing ')$(offers 'mgem theme clay ')$(offers 'mgem x theme ')" ""
check "with a variable and another command before it" "$(offers 'A=1 mgem mo')" "mode"
check "the usual settings of one session" "$(mkdir -p "$work/usual"
    echo '{"stripLayouts":[{"name":"Usual"}]}' > "$work/usual/settings.json"
    MGEM_USUAL="$work/usual" offers 'mgem layout ')" "--none Usual"

# Without the helpers, without a home and as a shell that is strict about names.
check "without the program that resets" "$(mv "$work/usr/libexec/mgem-reset" "$work/kept"; offers 'mgem reset ')" "--undo"
mv "$work/kept" "$work/usr/libexec/mgem-reset"
check "without a home" "$(unset HOME; set -u; offers 'mgem layout '; offers 'mgem theme x')" "--none"
check "a mgem that is not installed" "$(PATH=/usr/bin; offers 'mgem ')" ""
printf '#!/bin/sh\ntouch "%s/pwned"\n' "$work" > mgem && chmod 755 mgem
check "nor one in the folder of the shell" "$(PATH=.:/usr/bin; offers 'mgem ')" ""
rm mgem

# Settings that are damaged or are no file.
cp "$config/settings.json" "$work/settings"
damaged() { check "settings $1" "$(timeout 5 bash -c "$(declare -f tab offers); $(declare -p work)
    . '$project/completions/mgem'; offers 'mgem layout '")" "--none"; }
: > "$config/settings.json"; damaged "that are empty"
head -c 3000000 /dev/urandom > "$config/settings.json"; damaged "of chance"
printf '{"stripLayouts": [{"name": "Cu' > "$config/settings.json"; damaged "cut off"
printf ']]}}}{"stripLayouts": 7}' > "$config/settings.json"; damaged "out of order"
rm "$config/settings.json"; mkdir "$config/settings.json"; damaged "that are a folder"
rmdir "$config/settings.json"; mkfifo "$config/settings.json"; damaged "that are a pipe"
rm "$config/settings.json"; damaged "that are not there"

# A real Tab, in a shell on a terminal of its own. In it "mgem" notes what it was given.
cat > "$work/rc" << END
. '$project/completions/mgem'
mgem() { printf '[%s]' "\$@" > '$work/given'; }
mgem-terminal() { mgem "\$@"; }
PS1='$ ' HISTFILE=
bind 'set bell-style none'
END
cat > "$work/type.py" << 'END'
import os, pty, select, sys, time

def read(end, seconds, until=None):
    """Reads what the shell writes, for so long, or until it ends with a text or the shell is gone."""
    seen = b""
    limit = time.time() + seconds
    while time.time() < limit and not (until and seen.endswith(until)):
        if select.select([end], [], [], 0.05)[0]:
            try:
                seen += os.read(end, 4096)
            except OSError:
                return True
    return False

child, end = pty.fork()
if child == 0:
    os.execvp("bash", ["bash", "--noprofile", "--rcfile", sys.argv[1], "-i"])
read(end, 10, b"$ ")
# "\t" in the line is a Tab.
pieces = sys.argv[2].encode().split(b"\t")
for piece in pieces[:-1]:
    os.write(end, piece + b"\t")
    read(end, 0.2)
os.write(end, pieces[-1] + b"\nexit\n")
# A line that is left with an open quote never ends.
if not read(end, 3):
    os.kill(child, 9)
os.waitpid(child, 0)
END
typed() {
    rm -f "$work/given"
    TERM=dumb LANG=C.UTF-8 python3 -I "$work/type.py" "$work/rc" "$1"
    cat "$work/given" 2> /dev/null
}

names=('Alpha $(touch pwned) x' "Bit's here" 'Cat "quoted" `touch pwned`' 'Dog\back\slash' 'Elk;touch pwned' 'Fox:colon x'
    'Gnu=equal y' 'Hen!! !x' 'Ibis #1 & (2) <3> |4| {a,b} [c] * ?' 'Jay ünï cöde' '~Kite' '@Lynx>x')
list=""
for name in "${names[@]}"; do
    name=${name//\\/\\\\}
    list+="{\"name\": \"${name//\"/\\\"}\"},"
done
printf '{"stripLayouts": [%s {"name": "Pair one"}, {"name": "Pair$two"}]}' "$list" > "$config/settings.json"
for name in "${names[@]}"; do
    first=${name:0:1}
    [[ $first != "~" ]] || first='\~'
    check "typed: $name" "$(typed "mgem layout $first"$'\t')" "[layout][$name]"
    check "typed in single quotes: $name" "$(typed "mgem layout '${name:0:1}"$'\t')" "[layout][$name]"
    check "typed in double quotes: $name" "$(typed "mgem layout \"${name:0:1}"$'\t')" "[layout][$name]"
done
check "typed on, past a colon" "$(typed 'mgem layout Fox:c'$'\t')" "[layout][Fox:colon x]"
check "typed on, past an equals sign" "$(typed 'mgem layout Gnu=e'$'\t')" "[layout][Gnu=equal y]"
check "typed on, after a backslash" "$(typed 'mgem layout Alpha\'$'\t')" "[layout][${names[0]}]"
check "typed on, inside quotes" "$(typed "mgem layout 'Bit'\\''s h"$'\t')" "[layout][Bit's here]"
check "typed, two that begin alike" "$(typed 'mgem layout P'$'\t'' '$'\t')" "[layout][Pair one]"
check "typed, the other of the two" "$(typed 'mgem layout P'$'\t''$'$'\t')" '[layout][Pair$two]'
check "typed after a variable" "$(typed 'A=1 mgem layout Ja'$'\t')" "[layout][Jay ünï cöde]"
check "typed after another command" "$(typed 'true; mgem layout Ja'$'\t')" "[layout][Jay ünï cöde]"
check "typed, a program" "$(typed 'mgem launch \$'$'\t')" '[launch][$(touch pwned)]'
check "typed, a command" "$(typed 'mgem the'$'\t''cl'$'\t')" "[theme][clay]"

: > 'picture $(touch pwned).png'; : > "it's.png"; : > 'quo"te.png'; : > .hidden.png; : > $'new\nline.png'
mkdir 'some folder'; : > 'some folder/inner.png'
check "typed, a file" "$(typed 'mgem wallpaper pic'$'\t')" '[wallpaper][picture $(touch pwned).png]'
check "typed, a file with a quote" "$(typed 'mgem wallpaper it'$'\t')" "[wallpaper][it's.png]"
check "typed, a file in quotes" "$(typed "mgem wallpaper 'quo"$'\t')" '[wallpaper][quo"te.png]'
check "typed, a hidden file" "$(typed 'mgem wallpaper .h'$'\t')" "[wallpaper][.hidden.png]"
check "typed, no picture" "$(typed 'mgem wallpaper no'$'\t')" "[wallpaper][none]"
check "typed, a file in a folder" "$(typed 'mgem wallpaper so'$'\t''i'$'\t')" "[wallpaper][some folder/inner.png]"
check "typed, a folder" "$(typed 'mgem eject so'$'\t')" "[eject][some folder/]"
check "typed, the files of a command" "$(typed 'mgem terminal -- cat it'$'\t')" "[terminal][--][cat][it's.png]"
check "typed, the folder for the terminal" "$(typed 'mgem-terminal --working-directory so'$'\t')" \
    "[--working-directory][some folder/]"
check "files offered, and none" "$(offers 'mgem wallpaper ')" \
    'it\'"'"'s.png none picture\ \$\(touch\ pwned\).png quo\"te.png some\ folder/'

# A Tab reads and no more.
cp "$work/settings" "$config/settings.json"
# Quickshell keeps what it has compiled in the cache.
state() {
    find "$HOME" "$work/system" "$work/files" -path "$HOME/.cache*" -prune -o -printf '%p %s %T@\n' | LC_ALL=C sort
}
before="$(state)"
for line in 'mgem ' 'mgem theme ' 'mgem layout ' 'mgem size ' 'mgem launch ' 'mgem reset ' 'mgem wallpaper ' \
    'mgem wallpaper $(touch pwned)' 'mgem wallpaper `touch pwned`/' 'mgem layout "$(touch pwned)' \
    'mgem prompt send ' 'mgem prompt send $(touch pwned)' 'mgem terminal -- $(touch pwned)' 'mgem-terminal $(touch pwned)' \
    'mgem eject ' 'mgem get ' 'mgem set dark ' 'mgem set $(touch pwned) ' 'mgem set dark $(touch pwned)'; do
    tab "$line"
done
check "nothing changes" "$(state)" "$before"
check "nothing from a name or the line is run" "$(find "$work" -name pwned)" ""
check "nothing else is started" "$(cat "$work/ran" 2> /dev/null)" ""
check "nothing is printed" "$(grep -v compopt "$work/errors")" ""

# As much as a full computer has.
for n in $(seq 300); do entry "org.example.program$n" "Exec=true %U"; done
for n in $(seq 30); do echo '{}' > "$themes/theme$n.json"; done
printf '{"stripLayouts": [%s {"name": "Last"}]}' "$(for n in $(seq 39); do printf '{"name": "Layout %s", "widths": [50, 50]},' "$n"; done)" \
    > "$config/settings.json"
for line in 'mgem ' 'mgem theme ' 'mgem layout ' 'mgem size ' 'mgem launch ' 'mgem reset ' 'mgem wallpaper ' \
    'mgem set '; do
    times=()
    for _ in 1 2 3 4 5; do
        start=${EPOCHREALTIME//[.,]/}
        tab "$line"
        times+=($(((${EPOCHREALTIME//[.,]/} - start) / 1000)))
    done
    # The fastest of them is what the Tab costs; the others have what else the computer did in them too.
    best=$(printf '%s\n' "${times[@]}" | sort -n | head -n 1)
    check "'$line' takes $best ms, under 50" "$((best < 50))" 1
done
# In a folder with many files they are left to readline, which is quick with them.
mkdir "$work/many" && cd "$work/many" && seq -f 'picture %g.png' 2000 | xargs -d '\n' touch
start=${EPOCHREALTIME//[.,]/}
tab 'mgem wallpaper '
took=$(((${EPOCHREALTIME//[.,]/} - start) / 1000))
check "2000 files are left to readline, after $took ms" "$((took < 100)) ${#COMPREPLY[@]}" "1 0"
check "typed, one of many files" "$(typed 'mgem wallpaper picture\ 1234'$'\t')" "[wallpaper][picture 1234.png]"
exit "$failed"
