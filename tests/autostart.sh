#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The programs that start at login, one part at a time:
#
#   system   with a real systemd and logind: those that mgem-autostart lists as on start, once the menu
#            bar takes icons, end with the session, start anew at the next login and leave those of another
#            desktop alone. Hyprland and the menu bar are stand-ins. "dev network /mgem/tests/autostart.sh system"
#   page     in an MGEM session: the Control Panel's page shows them, switches them off and on, follows a
#            program that adds itself and adds an installed one. A command is added, changed and deleted. "dev session x.png '/mgem/tests/autostart.sh page'"
#
# Both need the helpers first: "go/run helpers/build.sh dist/helpers". It runs only in a container that is
# thrown away.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

system_part() {
[ "$(id -u)" = 0 ] || { echo "This part runs as the root of a container." >&2; exit 2; }
OWN=/usr/lib64/mgem/hyprland/bin
HELPER=/mgem/dist/helpers/mgem-autostart
[ -x "$HELPER" ] || { echo "Build the helpers first: go/run helpers/build.sh dist/helpers" >&2; exit 2; }
id="$(id -u dev)"
as_dev() {
    runuser -u dev -- env HOME=/home/dev XDG_RUNTIME_DIR="/run/user/$id" XDG_CURRENT_DESKTOP=MGEM:Hyprland "$@"
}
user() { as_dev systemctl --user "$@"; }
autostart() { as_dev "$HELPER" "$@"; }

cp /mgem/libexec/mgem-login-programs /usr/libexec/
cp /mgem/session/mgem-session.target /mgem/session/mgem-login-programs.* /etc/systemd/user/
# MGEM's portal, which bin/mgem-session stops in one command with the target.
printf '%s\n' '[Service]' 'ExecStart=/usr/bin/sleep infinity' > /etc/systemd/user/mgem-portal.service
mkdir -p "$OWN" /etc/xdg/autostart /usr/share/applications
install -d -o dev -g dev /home/dev/.config /home/dev/.config/autostart
: > /tmp/started
: > /tmp/saved
chmod 666 /tmp/started /tmp/saved

# A program says that it has started, and whether the menu bar was there, and stays.
cat > /usr/local/bin/stays <<'END'
#!/usr/bin/sh
echo "$1 $([ -e /tmp/bar ] && echo with-bar || echo early)" >> /tmp/started
[ "$1" != hangs ] || trap '' TERM HUP INT
# One that needs six seconds to save.
[ "$1" != saves ] || trap 'echo saving >> /tmp/saved; sleep 6; echo saved >> /tmp/saved; exit 0' TERM
while :; do sleep 100; done
END
# The menu bar: it takes the name of the place for icons two seconds after the session has begun.
cat > /usr/local/bin/bar <<'END'
#!/usr/bin/python3
import time
from gi.repository import Gio, GLib
time.sleep(2)
open("/tmp/bar", "w").close()
Gio.bus_own_name(Gio.BusType.SESSION, "org.kde.StatusNotifierWatcher", 0, None, None, None)
GLib.MainLoop().run()
END
# What hyprland/mgem.lua does when Hyprland is there, taken from it.
python3 - <<'END' > /usr/local/bin/hyprland-is-there
import re
lua = open("/mgem/hyprland/mgem.lua").read()
told = lua[lua.index('hl.on("hyprland.start", function()\n    hl.exec_cmd("dbus'):]
print("".join(re.findall(r'"([^"]*)"', told[:told.index('")\n') + 1])[1:]))
END
# Where the image lacks it: what dbus-update-activation-environment --systemd does for systemd.
command -v dbus-update-activation-environment > /dev/null ||
    printf '#!/usr/bin/sh\nshift\nexec systemctl --user import-environment "$@" 2> /dev/null\n' \
        > /usr/local/bin/dbus-update-activation-environment
cat > "$OWN/Hyprland" <<'END'
#!/usr/bin/sh
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
sh /usr/local/bin/hyprland-is-there
rm -f /tmp/bar
[ -e /tmp/no-bar ] || systemd-run --user --quiet --collect --unit=bar /usr/local/bin/bar
touch /tmp/runs
while [ -e /tmp/runs ]; do sleep 0.1; done
# As hyprland/mgem.lua says that the person logs out. Else it would count as a crash.
[ -e /tmp/crashes ] || touch "$XDG_RUNTIME_DIR/mgem-leaves"
systemctl --user stop bar 2>/dev/null
END
[ -e /usr/bin/gsettings ] || printf '#!/usr/bin/sh\n' > /usr/bin/gsettings
chmod +x "$OWN/Hyprland" /usr/bin/gsettings /usr/local/bin/stays /usr/local/bin/bar
chmod +x /usr/local/bin/dbus-update-activation-environment 2> /dev/null

entry() { # folder, name, more lines
    printf '%s\n' '[Desktop Entry]' Type=Application "Name=$2" "${@:3}" > "$1/$2.desktop"
}
everyones() { entry /etc/xdg/autostart "$1" "Exec=/usr/local/bin/stays \"$1\"" "${@:2}"; }
everyones plain
everyones "with space"
everyones hangs
everyones saves
everyones not-here "NotShowIn=MGEM;"
everyones not-kde "NotShowIn=KDE;GNOME;"
everyones for-hyprland "OnlyShowIn=GNOME;Hyprland;"
everyones for-kde "OnlyShowIn=KDE;"
everyones for-gnome "OnlyShowIn=GNOME;Unity;"
everyones skipped X-systemd-skip=true
everyones phase X-GNOME-Autostart-Phase=Initialization
everyones kept-off Hidden=true
everyones switched-off
everyones missing-try TryExec=no-such-program
everyones link-type
sed -i s/Type=Application/Type=Link/ /etc/xdg/autostart/link-type.desktop
entry /etc/xdg/autostart crashes Exec=/usr/bin/false
entry /etc/xdg/autostart no-program Exec=no-such-program
entry /usr/share/applications added "Exec=/usr/local/bin/stays added %U"
# Programs that are found by their names: one where the person has told systemd to look, one that
# only the login finds.
mkdir -p /home/dev/env-bin /home/dev/login-bin /home/dev/.config/environment.d
printf 'PATH=/home/dev/env-bin:/usr/local/bin:/usr/bin\n' > /home/dev/.config/environment.d/path.conf
ln -s /usr/local/bin/stays /home/dev/env-bin/told
ln -s /usr/local/bin/stays /home/dev/login-bin/unseen
entry /etc/xdg/autostart told "Exec=told told"
entry /etc/xdg/autostart unseen "Exec=unseen unseen"
# One that the person masks, one whose name brings lines of its own into its unit, which systemd then
# refuses, and one for which the person has set something in systemd.
everyones masked
entry /etc/xdg/autostart broken 'Exec=/usr/local/bin/stays broken'
sed -i 's|^Name=broken$|Name=broken\\n[Service]\\nExecStart=/bin/true|' /etc/xdg/autostart/broken.desktop
mkdir -p '/home/dev/.config/systemd/user/app-plain@autostart.service.d'
printf '%s\n' '[Service]' Environment=MINE=1 > '/home/dev/.config/systemd/user/app-plain@autostart.service.d/mine.conf'
chown -R dev:dev /home/dev/env-bin /home/dev/login-bin /home/dev/.config

# The person's systemd then lasts from one session to the next, as it can.
systemctl start systemd-logind "user@$id"
loginctl enable-linger dev
autostart off switched-off.desktop || echo "FAIL off"
autostart add added || echo "FAIL add"

login() { # name, command
    systemd-run --quiet --collect --unit="$1" --uid=dev --property=PAMName=login --property=KillMode=mixed \
        --setenv=XDG_SESSION_TYPE=wayland --setenv=HOME=/home/dev \
        --setenv=PATH=/home/dev/login-bin:/usr/local/bin:/usr/bin "${@:2}"
}
start() {
    rm -f /tmp/runs
    login mgem /mgem/bin/mgem-session
    for _ in $(seq 100); do [ -e /tmp/runs ] && return; sleep 0.1; done
    echo "FAIL the session does not start"; journalctl -u mgem --no-pager | tail; exit 1
}
over() { for _ in $(seq 120); do systemctl -q is-active mgem || break; sleep 0.1; done; }
stop() { rm -f /tmp/runs; over; }
# The autostart programs that run, by name.
running() {
    user list-units --plain --no-legend --full --state=active 'app-*@autostart.service' 'app-*@mgem.service' |
        awk '{ print $1 }' | sed 's/^app-//; s/@[a-z]*\.service$//; s/\\x2d/-/g; s/\\x20/ /g' |
        LC_ALL=C sort | paste -sd , -
}
# Waits until just these run, and prints which do.
become() { # names, tries
    for _ in $(seq "${2:-100}"); do [ "$(running)" = "$1" ] && break; sleep 0.1; done
    sleep 0.3; running
}
started() { LC_ALL=C sort /tmp/started | paste -sd , -; }
listed() {
    autostart list | python3 -c 'import json, sys
print(",".join(sorted(one["name"].removesuffix(".desktop") for one in json.load(sys.stdin)["programs"]
    if one["on"] and not one["lost"])))'
}

stays="added,for-hyprland,hangs,not-kde,phase,plain,saves,told,with space"
user daemon-reload
user mask 'app-masked@autostart.service' 2> /dev/null
start
check "the session does not wait for them" "$(user is-active mgem-session.target) $(wc -l < /tmp/started)" "active 0"
check "what is for this desktop runs" "$(become "$stays")" "$stays"
check "and was started when the menu bar took icons" "$(started)" \
    "added with-bar,for-hyprland with-bar,hangs with-bar,not-kde with-bar,phase with-bar,plain with-bar,saves with-bar,told with-bar,with space with-bar"
# The one that fails is on too, and has ended.
check "mgem-autostart lists just what systemd starts" "$(listed)" \
    "added,crashes,for-hyprland,hangs,not-kde,phase,plain,saves,told,with space"
# systemd's own process has CAP_WAKE_ALARM, so what has not got that may not read its environment. A
# program that comes down from a login at a seat has it, one that systemd or SSH started has not.
manager="$(systemctl show -P MainPID "user@$id")"
with_alarm() {
    setpriv --reuid=dev --regid=dev --init-groups --inh-caps=+wake_alarm --ambient-caps=+wake_alarm \
        env HOME=/home/dev XDG_RUNTIME_DIR="/run/user/$id" XDG_CURRENT_DESKTOP=MGEM:Hyprland "$@"
}
reads() { "$@" head -c 1 "/proc/$manager/environ" > /dev/null 2>&1 && echo reads || echo refused; }
refused() {
    as_dev "$HELPER" list | python3 -c 'import json, sys
print(",".join(sorted(one["name"].removesuffix(".desktop") + ":" + one["lost"]
    for one in json.load(sys.stdin)["programs"] if one["lost"] in ("masked", "refused"))))'
}
check "one that is masked and one that systemd refuses are said not to start" "$(refused)" \
    "broken:refused,masked:masked"
of() { user show -p "$1" --value 'app-plain@mgem.service'; }
check "a copy has no tie to the session" "$(echo "$(of PartOf) $(of After)" | tr ' ' '\n' | grep -cx graphical-session.target)" 0
check "and a time to save, and a short one after it" "$(of TimeoutStopUSec) $(of TimeoutAbortUSec)" "30s 5s"
check "what the person has set in systemd holds for it" "$(of Environment)" "MINE=1"
check "one of the two ways may read it" "$(reads as_dev) $(reads with_alarm)" "refused reads"
lost() {
    "$@" env PATH=/home/dev/login-bin:/usr/bin "$HELPER" list | python3 -c 'import json, sys
print(",".join(sorted(one["name"] for one in json.load(sys.stdin)["programs"] if one["lost"] == "program")))'
}
for way in as_dev with_alarm; do
    check "says of one that only the login finds that it does not start ($way)" "$(lost "$way")" \
        "no-program.desktop,unseen.desktop"
done
mv "/run/user/$id/mgem-folders.before" /tmp/folders.before
check "without the note of what systemd had it says that it cannot tell" \
    "$(as_dev "$HELPER" list 2>&1 > /dev/null | grep -c 'cannot say')" 1
mv /tmp/folders.before "/run/user/$id/mgem-folders.before"
check "the one that failed holds nothing up" \
    "$(user show -P Result 'app-crashes@mgem.service') $(user is-active mgem-login-programs.service)" "exit-code active"
since=$(date +%s%N)
stop
check "logging out does not wait for them" "$(( ($(date +%s%N) - since) / 1000000 < 4000 ))" 1
# One saves for six seconds and one never answers. A login right after waits for neither.
since=$(date +%s%N)
start
check "nor does the next login" "$(( ($(date +%s%N) - since) / 1000000 < 4000 ))" 1
others="added,for-hyprland,not-kde,phase,plain,told,with space"
check "and the other programs start while those two end" "$(become "$others")" "$others"
check "the one that saves gets the time it needs" "$(cat /tmp/saved | paste -sd ,)" "saving"
others="added,for-hyprland,not-kde,phase,plain,saves,told,with space"
check "and starts anew once it has saved" "$(become "$others") $(cat /tmp/saved | paste -sd ,)" "$others saving,saved"
check "the one that never answers is ended at last, and starts anew" "$(become "$stays" 400)" "$stays"
# The rest goes on without the two that are slow to end.
rm /etc/xdg/autostart/hangs.desktop /etc/xdg/autostart/saves.desktop /etc/xdg/autostart/broken.desktop \
    /etc/xdg/autostart/masked.desktop
since=$(date +%s)
stop
left() { for _ in $(seq 450); do pgrep -f 'usr/local/bin/[s]tays' > /dev/null || break; sleep 0.1; done; pgrep -fc 'usr/local/bin/[s]tays'; }
check "all of them end with the session" "$(left) $(become "")" "0 "

# One that a program adds by itself, between two logins.
entry /home/dev/.config/autostart by-itself "Exec=/usr/local/bin/stays by-itself"
autostart off plain.desktop || echo "FAIL off"
autostart on switched-off.desktop || echo "FAIL on"
stays="added,by-itself,for-hyprland,not-kde,phase,switched-off,told,with space"
: > /tmp/started
start
check "the next login starts them anew, with what was changed" "$(become "$stays")" "$stays"
stop
autostart on plain.desktop || echo "FAIL on"

stays="added,by-itself,for-hyprland,not-kde,phase,plain,switched-off,told,with space"
start
become "$stays" > /dev/null
first="$(user show -P MainPID 'app-plain@mgem.service')"
systemctl kill --signal=KILL mgem
over
start
check "after a session that was cut off too" "$(become "$stays")" "$stays"
now="$(user show -P MainPID 'app-plain@mgem.service')"
check "as new processes" "$([ "$now" != "$first" ] && [ "$now" != 0 ] && echo new)" new
stop
become "" > /dev/null

# Another desktop of the same person, with a screen and a program of its own that runs.
printf '%s\n' '[Unit]' PartOf=graphical-session.target '[Service]' 'ExecStart=/usr/bin/sleep infinity' \
    > '/etc/systemd/user/app-theirs@autostart.service'
# Its part of systemd holds graphical-session.target and has been through the autostart folders, as
# that of KDE or GNOME does.
printf '%s\n' '[Unit]' BindsTo=graphical-session.target \
    'Wants=app-theirs@autostart.service xdg-desktop-autostart.target' Before=xdg-desktop-autostart.target \
    > /etc/systemd/user/other.target
login other /usr/bin/sleep infinity
user daemon-reload
user set-environment XDG_CURRENT_DESKTOP=KDE
user start other.target
# Those of them that are for KDE, and what it has of its own.
theirs="added,by-itself,for-kde,not-here,phase,plain,switched-off,theirs,told,with space"
become "$theirs" > /dev/null
# One of its own has ended before ours begin.
user stop 'app-for\x2dkde@autostart.service'
start
check "it has brought in systemd's target" "$(user is-active xdg-desktop-autostart.target)" active
both="added,by-itself,for-hyprland,not-here,not-kde,phase,plain,switched-off,theirs,told,with space"
check "beside another desktop ours start too" "$(become "$both")" "$both"
# It starts one of its own from the autostart folders while ours runs.
user set-environment XDG_CURRENT_DESKTOP=KDE
user start 'app-for\x2dkde@autostart.service'
stop
check "and end alone, while its own go on" \
    "$(become "$theirs") $(user is-active graphical-session.target)" "$theirs active"
systemctl stop other
user stop graphical-session.target other.target xdg-desktop-autostart.target

touch /tmp/no-bar
: > /tmp/started
start
check "without a menu bar they are waited for a while" "$(sleep 5; running)" ""
check "and then start all the same" "$(become "$stays" 150)" "$stays"
stop
become "" > /dev/null
: > /tmp/started
start
sleep 1
stop
sleep 11
check "a session that ends before they have started leaves none" \
    "$(user show-environment > /dev/null && echo up) $(running) $(wc -l < /tmp/started)" "up  0"
rm /tmp/no-bar

: > /tmp/started
rm -f /tmp/runs
login mgem --setenv=MGEM_SHELL_PLAIN=1 /mgem/bin/mgem-session
for _ in $(seq 100); do [ -e /tmp/runs ] && break; sleep 0.1; done
sleep 5
check "a safe start leaves them out" "$(user is-active mgem-session.target) $(running) $(wc -l < /tmp/started)" "active  0"
stop
start
check "and the next one does not" "$(become "$stays")" "$stays"
touch /tmp/crashes
stop
start
stop
become "" 400 > /dev/null
: > /tmp/started
rm /tmp/crashes
start
sleep 5
check "after two crashes they are left out too" "$(user is-active mgem-session.target) $(running) $(wc -l < /tmp/started)" "active  0"
stop
start
check "and are there again after that" "$(become "$stays")" "$stays"
stop
become "" > /dev/null

# Commands of one's own: what is run has to be what was typed, word by word, and one that goes to the
# background by itself, as a daemon does, lives on until the session ends.
cat > /usr/local/bin/says <<'END'
#!/usr/bin/python3
import json, sys
open("/tmp/said", "w").write(json.dumps(sys.argv[1:]))
END
cat > /usr/local/bin/goes-back <<'END'
#!/usr/bin/python3
import os, time
if os.fork() == 0:
    os.setsid()
    if os.fork() == 0:
        open("/tmp/daemon", "a").write("up\n")
        time.sleep(1000)
END
chmod +x /usr/local/bin/says /usr/local/bin/goes-back
: > /tmp/daemon
: > /tmp/said
chmod 666 /tmp/daemon /tmp/said
line="$(cat <<'END'
says "/mnt/My disk" "it's" 'q"' a\\b 'c\d' 100% %f %h '*?' "" ~ ~/x ';' '|' '&&' x\ y é
END
)"
words='["/mnt/My disk", "it'\''s", "q\"", "a\\b", "c\\d", "100%", "%f", "%h", "*?", "", "/home/dev", "/home/dev/x", ";", "|", "&&", "x y", "\u00e9"]'
autostart add-command Says "$line" || echo "FAIL add-command"
autostart add-command "Goes back" goes-back || echo "FAIL add-command"
daemons() { pgrep -fc 'usr/local/bin/[g]oes-back'; }
start
for _ in $(seq 100); do [ -s /tmp/said ] && [ -s /tmp/daemon ] && break; sleep 0.1; done
sleep 1
check "a typed command is run word by word" "$(cat /tmp/said)" "$words"
check "one that goes to the background lives on" "$(daemons) $(user is-active 'app-mgem_command_goes_back@mgem.service')" \
    "1 active"
# Asked to start it again, by hand and as the start of the login's programs does.
user start 'app-mgem_command_goes_back@mgem.service'
as_dev /usr/libexec/mgem-login-programs start
sleep 2
check "and is not started twice" "$(daemons) $(wc -l < /tmp/daemon)" "1 1"
stop
for _ in $(seq 100); do [ "$(daemons)" = 0 ] && break; sleep 0.1; done
check "and ends with the session" "$(daemons)" 0
}

# What the page is to show, of a program's own and of the computer's.
page_part() {
# systemd is a stand-in, which looks in another folder than the login does, as where only the login sets
# XDG_CONFIG_HOME, and whose process cannot be read.
own=~/systemd-config/autostart
export XDG_CURRENT_DESKTOP=MGEM:Hyprland XDG_CONFIG_DIRS=~/computer
mkdir -p "$own" ~/computer/autostart ~/.local/share/applications ~/stand-in
cat > ~/stand-in/systemctl <<'END'
#!/usr/bin/sh
# Once, ends what asks, as when a helper is killed while it makes a change.
[ ! -e ~/stand-in/kill ] || { rm ~/stand-in/kill; kill -9 "$PPID"; }
case "$*" in *--property=MainPID*) exit 1 ;; esac
exec /usr/bin/systemctl "$@"
END
cat > ~/stand-in/busctl <<'END'
#!/usr/bin/sh
case "$*" in
    *get-property*systemd1*Environment) printf '{"type":"as","data":["HOME=%s","XDG_CONFIG_HOME=%s","XDG_CONFIG_DIRS=%s","PATH=/usr/bin"]}\n' \
        "$HOME" "$HOME/systemd-config" "$HOME/computer" ;;
    *) exec /usr/bin/busctl "$@" ;;
esac
END
chmod +x ~/stand-in/systemctl ~/stand-in/busctl
printf 'PATH\n\n\n' > "$XDG_RUNTIME_DIR/mgem-folders.before"
export PATH="$HOME/stand-in:$PATH"
# A bus of the session, where the portal's store of permissions is started. What the script runs is not given Hyprland's.
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
dbus-daemon --session --fork --address="$DBUS_SESSION_BUS_ADDRESS"
entry() { # file, name, command, more lines
    printf '%s\n' '[Desktop Entry]' Type=Application "Name=$2" "Exec=$3" "${@:4}" > "$1"
}
entry "$own/vault.desktop" Vault "sh -c 'sleep 100' --silent" Icon=dialog-password
entry ~/computer/autostart/agent.desktop "Location agent" "/usr/bin/sleep 100"
entry ~/computer/autostart/hostile.desktop $'<b>Bold</b> \xe2\x80\xaegnp.exe' "sh -c '<img src=/etc/passwd>'" Icon=/etc/shadow
entry ~/computer/autostart/elsewhere.desktop "Not here" sleep OnlyShowIn=KDE\;
entry ~/computer/autostart/ghost.desktop "Ghost" no-such-program
entry ~/.local/share/applications/aardvark.desktop "Aardvark chat" "/usr/bin/sleep 100" Icon=internet-chat
# All that the windows of the Control Panel say, as a screen reader gets it.
said() {
    python3 - <<'END'
import gi
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi

def walk(node):
    if node is None or not node.get_state_set().contains(Atspi.StateType.SHOWING):
        return
    print(node.get_name() or "")
    for i in range(node.get_child_count()):
        walk(node.get_child_at_index(i))

desktop = Atspi.get_desktop(0)
for i in range(desktop.get_child_count()):
    app = desktop.get_child_at_index(i)
    for j in range(app.get_child_count() if app else 0):
        walk(app.get_child_at_index(j))
END
}
picture() { grim "/mgem/.project/tools/check/tmp-autostart-$1.png" 2> /dev/null; }
hidden() { grep -c '^Hidden=true' "$1" 2> /dev/null; }
wait_for() { for _ in $(seq 50); do eval "$1" && return; sleep 0.1; done; }
QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 mgem-control > /tmp/control.log 2>&1 &
sleep 2.5
type "start at login"; type -k Return; sleep 1
picture page
# The first line, by its name, is that of the program with the hostile name.
type -k Tab -k space; wait_for '[ -n "$(ls "$own"/hostile.desktop 2> /dev/null)" ]'
check "Off writes a file of one's own" "$(hidden "$own/hostile.desktop")" 1
check "and leaves the computer's as it was" "$(hidden ~/computer/autostart/hostile.desktop)" 0
picture off
type -M shift -k Tab -m shift -k space; wait_for '[ ! -e "$own/hostile.desktop" ]'
check "On takes that back" "$(ls "$own")" vault.desktop
entry "$own/mail.desktop" "Mail notifier" sleep
sleep 1.5
picture added
# Found by its name on the page, so it is listed; then switched off from there.
type -M ctrl f -m ctrl; type "mail notifier at login"; type -k Return; sleep 0.5
type -k Tab -k space; wait_for '[ "$(hidden "$own/mail.desktop")" = 1 ]'
check "a program that adds itself is there at once" "$(hidden "$own/mail.desktop")" 1
type -M ctrl f -m ctrl; type "vault at login"; type -k Return; sleep 0.5
# Past Off, Change and Delete.
type -k Tab -k Tab -k Tab -k Tab -k space; sleep 1
picture choose
type "aardvark"; sleep 0.5; type -k Return; wait_for '[ -e "$own/aardvark.desktop" ]'
check "an installed program is added" "$(grep -c '^Exec=/usr/bin/sleep 100$' "$own/aardvark.desktop" 2> /dev/null)" 1
sleep 1
picture with-it
# The list to add from is opened after the programs have been read, and has pictures all the same.
mkdir -p ~/probe
printf '%s\n' '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><rect width="8" height="8"/></svg>' > ~/probe/own.svg
entry ~/.local/share/applications/pictured.desktop "Pictured" true "Icon=$HOME/probe/own.svg"
printf '%s\n' 'import QtQuick' 'import Quickshell' 'import Mgem.Launcher' 'ShellRoot {' \
    '    ProgramList { id: list; pictured: false }' \
    '    Timer { interval: 1000; running: true; onTriggered: list.pictured = true }' \
    '    Timer { interval: 4000; running: true; onTriggered: {' \
    '        console.warn("PICTURED " + !!list.items.find(one => one.value === "pictured")?.picture); Qt.quit(); } }' \
    '}' > ~/probe/shell.qml
QML_IMPORT_PATH=/usr/share/mgem/qml timeout 15 quickshell --path ~/probe/shell.qml > /tmp/probe.log 2>&1
check "pictures are read when they are asked for later" "$(grep -o 'PICTURED [a-z]*' /tmp/probe.log)" "PICTURED true"
# A Flatpak that is switched off has to ask the desktop portal from then on, with the portal's own store.
store() { # method, signature, arguments...
    busctl --user call org.freedesktop.impl.portal.PermissionStore /org/freedesktop/impl/portal/PermissionStore \
        org.freedesktop.impl.portal.PermissionStore "$@"
}
leave() { store GetPermission sss background background org.mgem.MadeUp.Talk; }
talk="$own/org.mgem.MadeUp.Talk.desktop"
entry "$talk" "Talk" "/usr/bin/sleep 100" X-Flatpak=org.mgem.MadeUp.Talk
sleep 1.5
type -M ctrl f -m ctrl; type "talk at login"; type -k Return; sleep 0.5
type -k Tab -k space; wait_for '[ "$(hidden "$talk")" = 1 ]'; sleep 1
check "Off has a Flatpak ask from now on" "$(hidden "$talk") $(leave)" '1 as 1 "ask"'
picture flatpak-off
store SetPermission sbssas background true background org.mgem.MadeUp.Talk 1 no
touch "$talk"; sleep 1.5
picture flatpak-no
type -M shift -k Tab -m shift -k space; wait_for '[ "$(hidden "$talk")" = 0 ]'; sleep 1
check "On allows one that might not run in the background" "$(hidden "$talk") $(leave)" '0 as 1 "yes"'
# A command of one's own, from the button under the lines.
command_file="$own/mgem_command_tuatara_daemon.desktop"
to_add_command() {
    type -M ctrl f -m ctrl; type "vault at login"; type -k Return; sleep 0.5
    type -k Tab -k Tab -k Tab -k Tab -k Tab -k space; sleep 1
}
to_add_command
type "Tuatara daemon"; type -k Tab; type "sleep 100 | true"; sleep 0.7; type -k Return; sleep 1.5
picture refused
check "a command that needs a shell is not taken" "$([ -e "$command_file" ] && echo written || echo none)" none
type -M ctrl a -m ctrl; type "sleep 100"; sleep 0.5
picture box
type -k Return; wait_for '[ -e "$command_file" ]'
check "the box adds a command" "$(grep '^Exec=\|^Name=' "$command_file" 2> /dev/null | paste -sd ,)" \
    "Name=Tuatara daemon,Exec=sleep 100"
sleep 1
picture with-command
# Escape leaves the box and writes nothing.
to_add_command
type "Nothing"; type -k Escape; sleep 1
check "Escape leaves the box" "$(ls "$own" | grep -c nothing)" 0
# A helper that is killed has not done what was asked: the box stays, and Return asks again.
cut="$own/mgem_command_cut_off.desktop"
to_add_command
type "Cut off"; type -k Tab; type "sleep 100"; sleep 0.7
touch ~/stand-in/kill
type -k Return; sleep 1.5
picture killed
check "a helper that is killed writes nothing" "$([ -e "$cut" ] && echo written || echo none)" none
type -k Return; wait_for '[ -e "$cut" ]'
check "and the box stays to ask again" "$([ -e "$cut" ] && echo written || echo none)" written
sleep 1
# A program from the list gets another command.
type -M ctrl f -m ctrl; type "aardvark chat at login"; type -k Return; sleep 0.5
type -k Tab -k Tab -k space; sleep 1
picture change
type -k Tab; type -M ctrl a -m ctrl; type "sleep 100 --daemon"; sleep 0.7; type -k Return
wait_for 'grep -q daemon "$own/aardvark.desktop"'
check "Change writes the command and leaves the rest" \
    "$(grep '^Exec=\|^Name=\|^Icon=' "$own/aardvark.desktop" | paste -sd ,)" \
    "Name=Aardvark chat,Exec=sleep 100 --daemon,Icon=internet-chat"
# Delete asks, and Return cancels.
type -M ctrl f -m ctrl; type "tuatara daemon at login"; type -k Return; sleep 0.5
type -k Tab -k Tab -k Tab -k space; sleep 1.5
picture question
asked="$(said)"
check "the question names what is to be deleted" "$(grep -c 'Delete "Tuatara daemon"?' <<< "$asked")" 1
check "and its command" "$(grep -A1 'The command is lost with it:' <<< "$asked" | sed -n 2p)" "sleep 100"
type -k Return; sleep 1
check "Return cancels the question" "$([ -e "$command_file" ] && echo there)" there
type -k space; sleep 1.5
type -k Tab -k Tab -k space; wait_for '[ ! -e "$command_file" ]'
check "Delete removes the file" "$([ -e "$command_file" ] && echo there || echo gone)" gone
sleep 1
picture deleted
# The line after it, that of Vault, has the keyboard: Off is beside it.
type -k Tab -k space; wait_for '[ "$(hidden "$own/vault.desktop")" = 1 ]'
check "the keyboard goes to the next line" "$(hidden "$own/vault.desktop")" 1
# A name and a command with what stands for a place to fill in.
entry "$own/report.desktop" "Report %1 done" "sleep %%2 %%1"
sleep 1.5
type -M ctrl f -m ctrl; type "report %1 done at login"; type -k Return; sleep 0.5
type -k Tab -k Tab -k Tab -k space; sleep 1.5
asked="$(said)"
check "a name with %1 in it is asked about as it is" "$(grep -c 'Delete "Report %1 done"?' <<< "$asked")" 1
check "and so is such a command" "$(grep -A1 'The command is lost with it:' <<< "$asked" | sed -n 2p)" "sleep %2 %1"
type -k Escape; sleep 1
# One whose command cannot be typed has its name alone in the box.
entry "$own/shell.desktop" "Shell home" 'sh -c "echo $HOME"'
sleep 1.5
type -M ctrl f -m ctrl; type "shell home at login"; type -k Return; sleep 0.5
type -k Tab -k Tab -k space; sleep 1.5
picture name-only
check "the box has the name alone" "$(said | grep -cx 'Name\|Command')" 1
type -k Escape; sleep 1
check "the page has no complaints" "$(grep -ciE 'typeerror|referenceerror|binding loop|is not a type|unavailable' /tmp/control.log)" 0
}

case "${1:-}" in
    system) system_part ;;
    page) page_part ;;
    *) echo "usage: autostart.sh system|page" >&2; exit 2 ;;
esac
exit "$failed"
