#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the windows for what holds for the whole computer in a real MGEM session. The
# services are made up, and so are systemctl and pkexec:
#   system.sh firewall
#   system.sh zone
#   system.sh intruder    the Firewall window, while another program uses what it may do
#   system.sh later       the same without its window: what holds after a restart, and a helper that ends too early
#   system.sh ssh
#   system.sh users
#   system.sh leaving     the Users window, closed while it makes an account
#   system.sh names       the Users window, changing full names
#   system.sh groups      the Users window, the groups of an account
#   system.sh password    the Users window, one's own password with the real passwd
#   system.sh face        the Users window, the picture of an account
#   system.sh silent      the Users window, while AccountsService does not answer
#   system.sh shell       the Users window, the shell of an account and locking it
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Waits up to three seconds for what a command prints to become this.
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 30); do found="$("${@:3}")"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
picture() { grim "/mgem/.project/tools/check/tmp-$1.png" 2> /dev/null; }
at() { point $((x + $1)) $((y + $2)); click; }   # a place in the window, from its corner
row() { at 100 $((top + 30 * $1)); sleep 0.3; }  # a row of the list, from 0
main() { at 369 $((height - 31)); }               # the button at the right
upper() { at 450 $((height - 73)); }              # the same where "Close" is on a line of its own below
titles() { hyprctl -j clients | jq -r '.[].title' | sort | paste -sd,; }

. /mgem/tests/made_up_system.sh
/mgem/tests/made_up_services.py "$state" > "$state/services" 2>&1 &
services=$!
mkdir "$state/bin"
echo active > "$state/unit"
cat > "$state/bin/systemctl" <<SH
#!/bin/sh
echo "ActiveState=\$(cat "$state/unit")"; echo LoadState=loaded; grep -q inactive "$state/unit" && echo UnitFileState=disabled || echo UnitFileState=enabled
SH
cat > "$state/bin/pkexec" <<SH
#!/bin/sh
echo "\$*" >> "$state/told"
[ -e "$state/refuse" ] && exit 126
case "\$2" in
user-groups) [ -e "$state/slow" ] && sleep 2; [ -e "$state/no-groups" ] && exit 126; shift 2; exec regroup "\$@" ;;
user-password) cat > "$state/typed" ;;
user-picture) [ -e "$state/swap" ] && echo "no picture" > "\$XDG_RUNTIME_DIR/mgem-face.png"; cat > "$state/their.png"; keep-face "\$([ -s "$state/their.png" ] && echo "$state/their.png")" "\$3" ;;
user-add) cat > "$state/typed"; [ -e "$state/slow" ] && sleep 2; name="\$3" ;;
esac
case "\$2" in
user-*) [ -e "$state/last" ] && { echo "No other administrator can log in" >&2; exit 2; }
    shift; busctl --address="$DBUS_SYSTEM_BUS_ADDRESS" call -- org.freedesktop.Accounts /org/freedesktop/Accounts \
        org.freedesktop.Accounts AsRoot as "\$#" "\$@" || exit
    [ "\$1" = user-add ] && [ "\$4" != -- ] || exit 0
    [ -e "$state/no-groups" ] && { echo "The account is made, but was not put in the groups" >&2; exit 2; }
    shift 3; groups=""; while [ "\$1" != -- ]; do groups="\$groups \$1"; shift; done; exec regroup "\$name" 0 \$groups ;;
esac
case "\$*" in
*ssh-root-off) echo "PermitRootLogin no" > /etc/mgem/ssh; exit 0 ;;
*ssh-passwords-off) echo "PasswordAuthentication no" >> /etc/mgem/ssh; exit 0 ;;
esac
case "\$*" in *-on) echo active ;; *) echo inactive ;; esac > "$state/unit"
SH
cat > "$state/bin/nmcli" <<SH
#!/bin/sh
case "\$*" in
*--active*) echo '1-a:tun:tun0:tun0'; echo '2-b:802-11-wireless:wlan0:Caf\: 5' ;;
*) [ -e "$state/refuse" ] && { echo "Error: Insufficient privileges" >&2; exit 4; }; echo "nmcli \$*" >> "$state/told"; for zone; do :; done; [ -e "$state/stays" ] || echo "\$zone" > "$state/zone" ;;
esac
SH
# The groups of the container, as pkexec's stand-in changes them.
cp /etc/group "$state/group"
cat > "$state/bin/getent" <<SH
#!/bin/sh
[ "\$1" = group ] && exec cat "$state/group"
exec /usr/bin/getent "\$@"
SH
cat > "$state/bin/regroup" <<SH
#!/bin/sh
name="\$1"; shift 2
for group; do
    sed -i "/^\${group#-}:/{s/\\b\$name\\b,*//;s/,\$//}" "$state/group"
    case "\$group" in -*) ;; *) sed -i "/^\$group:/{/:\$/!s/\$/,/;s/\$/\$name/}" "$state/group" ;; esac
done
SH
chmod +x "$state"/bin/*
told registered > /dev/null; rm -f "$state/told"
all() { paste -sd, "$state/told" 2> /dev/null; }
program="$1"; case "$1" in leaving|names|shell|groups|password|face|silent) program=users ;; zone|intruder) program=firewall ;; esac
if [ "$1" = later ]; then
    program=without-window
    cp -r /mgem/qml "$state/qml"
    sed -i "s/^internal Firewall /Firewall 1.0 /" "$state/qml/Mgem/Firewall/qmldir"
    sed -i "s|/usr/libexec/mgem-change|$state/bin/helper|" "$state/qml/Mgem/System/Bus.qml"
    # While there is a file called ends, it ends too early when it is asked what holds after a restart.
    cat > "$state/bin/helper" <<SH
#!/bin/sh
case "\$MGEM_CALLS \$(cat "$state/ends" 2> /dev/null)" in
*getZoneByName*half) MGEM_WINDOW=\$\$ /usr/libexec/mgem-change | head -n 1; printf '{"result":[{"tar' ;;
*getZoneByName*silent) ;;
*) exec /usr/libexec/mgem-change ;;
esac
SH
    cat > "$state/bin/mgem-without-window" <<SH
#!/bin/sh
QML_IMPORT_PATH="$state/qml" LC_ALL=C.UTF-8 exec quickshell --path /mgem/tests/firewall.qml
SH
    chmod +x "$state"/bin/*
fi
PATH="$state/bin:$PATH" "mgem-$program" > "$state/window" 2>&1 &
sleep 2.3; picture "$1"
read -r x y height < <(hyprctl -j clients | jq -r '.[] | select(.class | startswith("mgem-")) | .at + [.size[1]] | join(" ")')
# Whether the words below the list are in red.
red() {
    grim -g "$((x + 18)),$((y + height - 192)) 460x150" -t ppm "$state/words.ppm"
    tail -c $((460 * 150 * 3)) "$state/words.ppm" | od -An -v -tu1 -w3 | awk '$1 > 150 && $2 < 100 {found = 1} END {print found + 0}'
}

case "$1" in
firewall)
    top=184
    size() { hyprctl -j clients | jq -r '.[] | select(.class == "mgem-firewall") | .size | join(" ")'; }
    pull() { # the sizer, by so much
        local width height
        read -r width height < <(size)
        drag $((x + width - 8)) $((y + height - 8)) $((x + width - 8 + $1)) $((y + height - 8 + $2))
    }
    read -r wide high < <(size)
    pull 60 30; read -r wider higher < <(size)
    check "the sizer makes the window larger" "$((wider > wide && higher > high))" 1
    pull 40 20; picture firewall-large
    check "also a second time" "$(($(size | cut -d ' ' -f 1) > wider))" 1
    pull -300 -200
    check "but not smaller than it was" "$(size)" "$wide $high"
    row 2; sleep 0.3; picture firewall-service; main
    soon "a service is allowed, for later and for now" "later addService http,addService home http 0" all
    rm "$state/told"; sleep 0.3; row 0; main
    soon "a port is closed" "later removePort 1025-65535 tcp,removePort home 1025-65535 tcp" all
    rm "$state/told"; touch "$state/refuse"; sleep 0.3; row 2; main; sleep 0.5
    picture firewall-refused
    check "without the password nothing changes" "$(all)" ""
    rm "$state/refuse"
    at 247 61; sleep 0.6; picture firewall-off
    check "switching it off asks first" "$(titles) $(all)" "Firewall,Firewall "
    type -k Return
    soon "and is done then" "/usr/libexec/mgem-service firewall-off" all ;;
zone)
    top=184
    main; sleep 0.6; picture zone-list
    # The first is airport, then home, public and trusted.
    row 2; sleep 0.4; picture zone-chosen; upper
    soon "this network gets a zone" "nmcli connection modify uuid 2-b connection.zone public" all
    sleep 1.2; picture zone-changed; rm "$state/told"
    main; sleep 0.4; row 3; sleep 0.4; upper; sleep 0.6; picture zone-open
    check "one that lets everything in is asked about first" "$(titles) $(all)" "Firewall,Firewall "
    type -k Escape; sleep 0.4
    check "and is not taken without an answer" "$(titles) $(all)" "Firewall "
    at 290 459; sleep 0.6
    check "so is another usual one" "$(titles) $(all)" "Firewall,Firewall "
    type -k Return
    soon "which is taken with an answer" "setDefaultZone trusted" all
    rm "$state/told"; sleep 1; touch "$state/refuse"
    main; sleep 0.4; row 2; sleep 0.4; upper; sleep 1.2; picture zone-refused
    check "without the password nothing changes" "$(cat "$state/zone") $(all)" "public "
    rm "$state/refuse"
    # NetworkManager can keep a zone for the next time.
    touch "$state/stays"; main; sleep 0.4; row 1; sleep 0.4; upper; sleep 0.4; type -k Return
    soon "a zone can be for later" "nmcli connection modify uuid 2-b connection.zone home" all
    sleep 2.8; picture zone-later
    type -k Escape; sleep 0.4
    check "Escape closes it" "$(titles)" "" ;;
intruder)
    top=184
    trusted='{"id": 99, "service": "org.fedoraproject.FirewallD1", "path": "/org/fedoraproject/FirewallD1",'
    trusted+=' "interface": "org.fedoraproject.FirewallD1", "method": "setDefaultZone", "signature": "s",'
    trusted+=' "arguments": ["trusted"], "limit": 20}'
    row 2; main
    soon "a service is allowed" "later addService http,addService home http 0" all
    check "with the password once for both" "$(passwords)" 1
    intrude "$trusted"; sleep 0.6
    check "another program changes nothing with it" "$(all)" "later addService http,addService home http 0"
    rm "$state/told"; touch "$state/wait"; row 0; main; sleep 0.6
    intrude "$trusted"; sleep 0.3
    check "nor while it is asked for" "$(all) $(at_change)" " 1"
    rm "$state/wait"
    soon "after which the change is made" "later removePort 1025-65535 tcp,removePort home 1025-65535 tcp" all
    check "for a password of its own, and nothing stays" "$(passwords) $(at_change)" "1 0"
    rm "$state/told"; sleep 0.4; touch "$state/refuse-now"; row 2; main; sleep 0.8; picture intruder-half
    check "a change that fails half way is told of" "$(all) $(red) $(passwords)" "later addService samba 1 1"
    rm "$state/told" "$state/refuse-now"; main
    soon "and the rest can be done after it" "addService home samba 0" all
    rm "$state/told"; sleep 0.6; passwords > /dev/null; touch "$state/wait"; row 0; main; sleep 0.6
    check "a password is asked for" "$(at_change)" 1
    type -k Escape; type -k Escape; sleep 0.6
    check "closing the window gives it up" "$(titles) $(at_change)" " 0"
    rm "$state/wait"; sleep 0.4
    check "with nothing changed" "$(all)" "" ;;
later)
    tell() { LC_ALL=C.UTF-8 quickshell ipc --path /mgem/tests/firewall.qml call firewall "$@" 2> /dev/null; }
    soon "what holds after a restart is not known at first" "home|false|" tell state
    tell later; soon "a password tells it" "home|true|" tell state
    passwords > /dev/null
    tell usual trusted
    soon "it stays when another zone is the usual one and the network has its own" "home|true|" tell state
    check "with one password for both" "$(passwords) $(all)" "1 setDefaultZone trusted"
    echo usual > "$state/zone"; tell read; soon "a network can have the usual zone" "trusted|false|" tell state
    tell later; soon "for which the password tells it too" "trusted|true|" tell state
    passwords > /dev/null; rm "$state/told"
    tell usual public
    soon "then what the new one has is read with the change" "public|true|Allowed after a restart" tell state
    check "also with one password" "$(passwords) $(all)" "1 setDefaultZone public"
    tell read; soon "reading again forgets it" "public|false|" tell state
    tell usual public; sleep 0.2; soon "and it is not read where it was not known" "public|false|" tell state
    check "nor asked for" "$(passwords)" 1
    tell later; soon "it is known once more" "public|true|Allowed after a restart" tell state
    touch "$state/refuse"; tell usual home; sleep 0.2; soon "a refusal leaves the zone" "public|false|" tell state
    check "and is told" "$(tell trouble)" "Without the password this cannot be done."
    tell clear; tell allow service:samba; sleep 0.2; soon "so is that of a service" "public|false|" tell state
    check "in the same words" "$(tell trouble)" "Without the password this cannot be done."
    rm "$state/refuse"; tell clear; tell later; soon "and can be followed by another try" "public|true|Allowed after a restart" tell state
    tell network home; sleep 0.8; soon "a zone for this network alone does not tell it" "home|false|" tell state

    rm -f "$state/told"; tell allow service:http
    soon "a change tells what holds after a restart" "home|true|Allowed" tell state
    rm "$state/told"; touch "$state/refuse-now"; tell allow service:samba; sleep 0.2
    soon "also one that is half done" "home|true|Allowed" tell state
    check "which is told" "$(tell trouble)" "It is changed for after a restart, but not for now. COMMAND_FAILED: no"
    rm "$state/refuse-now" "$state/told"; tell allow service:samba; sleep 0.2
    soon "what is so already is no failure" "home|true|Allowed |addService home samba 0" eval 'echo "$(tell state) $(tell trouble)|$(all)"'
    passwords > /dev/null; touch "$state/wait"; tell allow service:http; sleep 0.4; echo public > "$state/zone"; rm "$state/wait"
    sleep 0.2; soon "what holds for one zone is not taken for another" "public|false|" tell state

    for how in half silent; do
        tell clear; echo "$how" > "$state/ends"; tell later; sleep 0.4
        soon "a helper that ends too early is not waited for, $how" "public|false|" tell state
        check "and is told of" "$(tell trouble)" "The helper for this has ended. It is in the package mgem-helpers."
        rm "$state/ends"; tell clear; tell later
        soon "the next one is taken as it is" "public|true|Allowed after a restart" tell state
        tell read; sleep 0.2
    done ;;
ssh)
    top=145
    for name in one two; do ssh-keygen -q -t ed25519 -N "" -C "$name" -f "$state/$name"; done
    names() { cut -d ' ' -f 3 ~/.ssh/authorized_keys | paste -sd,; }
    row 1; picture ssh-shut; main; sleep 0.4
    check "keys only is not to be had without a key" "$(all)" ""
    row 0; main
    soon "root is refused" "/usr/libexec/mgem-service ssh-root-off" all; sleep 0.4
    main; sleep 0.4
    check "and not a second time" "$(all)" "/usr/libexec/mgem-service ssh-root-off"; rm "$state/told"
    row 2; type "$(cat "$state/one.pub")" -k Return
    soon "a key is added" one names
    sleep 0.4; row 3; type "$(cat "$state/two.pub")" -k Return
    soon "and another" one,two names
    sleep 0.4; type -M ctrl -k f -m ctrl "TWO"; sleep 0.3; picture ssh-search
    type -k Return -k Return; sleep 0.3; main; sleep 0.6
    check "the one that was searched for is chosen" "$(titles)" SSH,SSH
    type -k Escape; sleep 0.4; type -k Escape; sleep 0.4
    check "Escape ends the search and not the program" "$(titles)" SSH
    row 1; main
    soon "with a key, keys only is to be had" "/usr/libexec/mgem-service ssh-passwords-off" all
    sleep 0.4; picture ssh-rules; rm "$state/told"
    row 2; picture ssh-key; main; sleep 0.6
    check "removing asks first" "$(titles) $(names)" "SSH,SSH one,two"
    type -k Return
    soon "and is done then" two names
    at 247 61
    soon "it is switched off" "/usr/libexec/mgem-service ssh-off" all ;;
users)
    top=45
    # The list has dev, the one in use, and child, neither with a full name, and then "New account...".
    row 2; picture users-list; main; sleep 0.4; type "Anna Lind"; picture users-real; type -k Return; picture users-name
    # The first name is offered as the username.
    type "A"; type -k Return; picture users-wrong; type -k BackSpace -k Return
    type "long enough" -k Return; picture users-again
    type "long enoogh" -k Return
    type "long enough" -k Return; type "long enough" -k Return -k Return; picture users-kind
    upper; sleep 0.4; type "dial" -k Return; picture users-groups
    check "nothing is done before the last step" "$(all)" ""
    main
    soon "an account is made, by one question for all of it" "/usr/libexec/mgem-service user-add anna standard dialout -- Anna Lind" all
    soon "and put in the group" anna sed -n 's/^dialout:.*://p' "$state/group"
    check "its password goes to the input alone" "$(cat "$state/typed") $(cat "$state/window" "$state/told" | grep -c "long eno")" "long enough 0"
    rm "$state/told"; sleep 0.4; picture users-done
    # It is lit. Return opens its page, which begins with the full name.
    type -k Return; sleep 0.4; picture users-page; type -k Down -k Down -k Down -k Down -k Down; picture users-admin; type -k Return; sleep 0.6
    check "an administrator is made only after a question" "$(titles) $(all)" "Users,Users "
    type -k Return
    soon "and then" "/usr/libexec/mgem-service user-admin anna 1002" all
    rm "$state/told"; sleep 1.2; touch "$state/last"; type -k Return; sleep 0.6; type -k Return; sleep 1; picture users-last
    check "why somebody stays one is told" "$(all) $(red)" "/usr/libexec/mgem-service user-standard anna 1002 1"
    rm "$state/last" "$state/told"; type -k Return; sleep 0.6; type -k Return; sleep 0.3
    check "and with another one there is" "$(all) $(red)" "/usr/libexec/mgem-service user-standard anna 1002 0"
    rm "$state/told"; sleep 1.2; picture users-standard
    # What the page says follows, though the service for accounts notices it late.
    type -k Return; sleep 0.6; type -k Return
    soon "what the page offers is what holds then" "/usr/libexec/mgem-service user-admin anna 1002" all
    # Another one, whose groups are refused at the prompt.
    rm "$state/told"; sleep 1.2; touch "$state/no-groups"; type -k Escape; sleep 0.4; row 3; main; sleep 0.4
    type "Bo" -k Return; type -k Return; type "long enough" -k Return; type "long enough" -k Return
    upper; sleep 0.4; type "dial" -k Return; main; sleep 1; picture users-refused
    check "groups that were refused are asked for once" "$(wc -l < "$state/told")" 1
    check "and the window says so" "$(red)" 1
    rm "$state/told"; sleep 0.4; at 169 $((height - 31)); sleep 0.6; picture users-remove
    check "an account is removed after a question" "$(titles) $(all)" "Users,Users "
    type -k Return
    soon "and then" "/usr/libexec/mgem-service user-remove bo 1003" all
    sleep 1.2; picture users-removed ;;
groups)
    top=45
    sed -i 's/^audio:.*/&child,helper/; s/^video:.*/&child/; s/^wheel:.*/&child/' "$state/group"
    members() { sed -n "s/^$1:[^:]*:[^:]*://p" "$state/group"; }
    ask="/usr/libexec/mgem-service user-groups child 1001"
    row 1; type -k Return; type -k Down -k Down -k Down -k Down -k Down -k Down; sleep 0.8; picture groups-page
    type -k Return; sleep 0.5; picture groups-list
    # The first one that it is in is lit.
    type " "; type "dial" ; sleep 1.2; type " "; picture groups-marked; type -k Escape; sleep 0.4
    check "Escape leaves them as they are" "$(titles) $(all)" "Users "
    type -k Return; sleep 0.4; type -k Return; type "dial"; sleep 1.2; type " "
    # Somebody else changes them meanwhile.
    sed -i 's/^tape:.*/&child/; s/^audio:.*/&,bo/' "$state/group"
    type "input"; sleep 1.2; picture groups-strong; main
    soon "only what was marked or unmarked is asked for" "$ask dialout -audio" all
    sleep 1.2; picture groups-changed
    check "all others stay, shown or not" "$(members audio) $(members dialout) $(members video) $(members wheel) $(members tape)" \
        "helper,bo child child child child"
    rm "$state/told"; type -k Return; sleep 0.4; main; sleep 0.5
    check "without a change nothing is asked for" "$(titles) $(all)" "Users "
    # A click marks at once, and the thirteenth change is refused.
    type -k Return; sleep 0.4; for _ in {1..13}; do type -k Down -k space; done; picture groups-many
    at 369 $((height - 31)); sleep 0.6
    check "no more than twelve are changed at once" "$(all | wc -w)" 16 ;;
face)
    top=45
    their() { /usr/libexec/mgem-faces "$1" 2> /dev/null | jq -r ".$1 | if .other then \"other\" elif . then (if .drawing == \"\" then \"own\" else .drawing end) else \"none\" end"; }
    # The colours in a few places of a picture of one's own.
    colours() { /usr/libexec/mgem-faces "$1" | jq -r ".$1.picture" | cut -d, -f2 | base64 -d > /tmp/their.png; python3 -I -c 'import gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf
face = GdkPixbuf.Pixbuf.new_from_file("/tmp/their.png")
print(face.get_width(), *(face.get_pixels()[y * face.get_rowstride() + 60 * face.get_n_channels():][:3].hex() for y in (20, 170)))'; }
    # Four fields: red and green above, blue and yellow below, twice as wide as high.
    echo '<svg xmlns="http://www.w3.org/2000/svg" width="800" height="400"><rect width="400" height="200" fill="#f00"/><rect x="400" width="400" height="200" fill="#0f0"/><rect y="200" width="400" height="200" fill="#00f"/><rect x="400" y="200" width="400" height="200" fill="#ff0"/></svg>' > ~/fields.svg
    echo "no picture" > ~/broken.png
    row 0; type -k Return -k Down; picture face-letters; type -k Return; sleep 0.4; picture face-tiles
    type -k Right -k Right -k Right; picture face-fox; type -k Escape; sleep 0.4
    check "Escape leaves it as it is" "$(titles) $(all)" "Users "
    type -k Return; sleep 0.4; type -k Right -k Right -k Right -k Return
    soon "a drawing is one's picture, and known by its name" fox their dev
    sleep 0.6; picture face-changed
    check "with no administrator asked" "$(grep -vc SetIconFile "$state/told")" 0
    # Down three rows is the end, where a file can be chosen.
    type -k Return; sleep 0.4; type -k Down -k Down -k Down; sleep 0.3; picture face-file; type -k Return; sleep 1.2; picture face-picker
    type "fields"; sleep 1.2; type -k Return; sleep 2; picture face-cut
    type -k Left -k Left -k Left -k Left -k Left -k Left -k Left -k Left -k Left -k Left -k Left -k Left; sleep 0.3; picture face-moved; type -k Return
    soon "a square of a file is" own their dev
    sleep 0.6; picture face-own
    check "the one that was chosen, in its own colours" "$(colours dev)" "192 ff0000 0000ff"
    type -k Return; sleep 0.4; type -k Return; sleep 1.2; type "broken"; sleep 1.2; type -k Return; sleep 2; picture face-broken
    check "what is no picture is told" "$(red) $(colours dev)" "1 192 ff0000 0000ff"
    type -k Escape; sleep 0.4; type -k Up -k Up -k Up -k Left -k Left -k Left; sleep 0.3; picture face-back; type -k Return
    soon "and the letters are had again" none their dev
    rm "$state/told"; type -k Escape; sleep 0.4; row 1; type -k Return -k Down -k Return; sleep 0.4; type -k Right -k Return
    soon "another account gets one too" cat their child
    type -k Escape; sleep 0.5; picture face-list
    touch "$state/refuse"; type -k Return -k Down -k Return; sleep 0.4; type -k Right -k Return; sleep 1.5; picture face-refused
    check "without the password nothing changes" "$(their child) $(red)" "cat 1"
    # Another program writes to the file while the password is asked for.
    rm "$state/refuse" "$state/told"; touch "$state/swap"; type -k Return; sleep 0.4; type -k Right -k Right -k Return
    soon "what another account gets goes through mgem-service" "/usr/libexec/mgem-service user-picture child 1001" all
    soon "and is there, whatever the file has by then" fox their child
    # Another program gives the account a picture that MGEM does not show.
    keep-face ~/broken.png child; sleep 1.2; type -k Escape; sleep 0.4; type -k Escape; sleep 0.8
    PATH="$state/bin:$PATH" mgem-users > /dev/null 2>&1 & sleep 3
    row 1; type -k Return -k Down; sleep 0.4; picture face-other; type -k Return; sleep 0.4; picture face-other-tiles
    check "a picture that is not shown is there" "$(their child)" other
    type -k Return
    soon "and choosing the letters takes it away" none their child ;;
silent)
    top=45
    row 1; type -k Return; for _ in {1..6}; do type -k Down; done; sleep 0.4
    kill -STOP "$services"; type -k Return; sleep 5; picture silent-waits
    check "it is waited for a while" "$(red)" 0
    sleep 7; picture silent
    check "and then the window says so" "$(titles) $(red)" "Users 1"
    kill -CONT "$services"; type -k Return; sleep 1; picture silent-again
    check "after which it goes on" "$(titles)" "Users: groups of child" ;;
password)
    top=45
    opens() { su dev -c 'echo opens' <<< "$1" 2> /dev/null; }
    at_work() { cat /proc/[0-9]*/comm 2> /dev/null | grep -Ecx "passwd|mgem-password"; }
    # Asks for one's own password to be changed, from its page.
    change() { type -k Return; soon "$1" 2 at_work; sleep 0.5; }
    row 0; type -k Return; for _ in {1..8}; do type -k Down; done; picture password-page
    change "passwd is asked"
    picture password-present; type "not it" -k Return; sleep 0.6; picture password-looking
    sleep 3; picture password-wrong
    check "a wrong present one is told" "$(red)" 1
    type "open sesame" -k Return; sleep 1; picture password-new
    type "open sesame" -k Return; sleep 3.5; picture password-same
    check "why a new one is refused is told" "$(red) $(opens "open sesame")" "1 opens"
    type "wholly fresh 47 lamps" -k Return; sleep 1; picture password-again
    type "wholly fresh 47 lamp" -k Return; sleep 4; picture password-differ
    check "so is that the two differ" "$(red)" 1
    type "wholly fresh 47 lamps" -k Return; sleep 1; type -k Escape
    soon "given up before the last step, nobody is left at it" 0 at_work
    check "the password stays, and the page" "$(opens "open sesame") $(titles)" "opens Users"
    change "it can be begun again"; type "open sesame" -k Return; sleep 1; type "wholly fresh 47 lamps" -k Return; sleep 1
    type "wholly fresh 47 lamps" -k Return; sleep 1.5; picture password-changed
    check "then it is changed" "$(opens "wholly fresh 47 lamps")$(opens "open sesame")" opens
    check "no administrator was asked, and no log has it" "$(all)$(grep -c "open sesame\|wholly\|not it" "$state/window")" 0
    # Closed in the middle.
    change "once more"; type "wholly fresh 47 lamps" -k Return; sleep 1; type "other words 58 trees" -k Return; sleep 1
    at 13 14
    soon "closing the window ends it" 0 at_work
    check "with the password as it was" "$(titles) $(opens "wholly fresh 47 lamps")" " opens" ;;
shell)
    top=45
    down() { local all=(); for _ in $(seq "$1"); do all+=(-k Down); done; type "${all[@]}"; }
    ask="/usr/libexec/mgem-service"
    row 1; type -k Return; down 7; picture shell-page; type -k Return; sleep 0.4; picture shell-list
    check "the shell in use is lit first, and is no change" "$(type -k Return; sleep 0.5; titles) $(all)" "Users "
    type -k Return; sleep 0.4; down 1; picture shell-other; type -k Escape; sleep 0.4
    check "Escape leaves it" "$(titles) $(all)" "Users "
    type -k Return; sleep 0.4; type -k Up; type -k Return
    soon "another one is asked for" "$ask user-shell child 1001 /usr/bin/sh" all
    sleep 1.2; picture shell-changed; rm "$state/told"
    type -k Return; sleep 0.4; type -k Return; sleep 0.5
    check "and is the one in use then" "$(all)" ""
    down 3; picture shell-lock; type -k Return; sleep 0.6; picture shell-question
    check "locking asks first" "$(titles) $(all)" "Users,Users "
    type -k Escape; sleep 0.4
    check "and does nothing without an answer" "$(titles) $(all)" "Users "
    type -k Return; sleep 0.6; type -k Return
    soon "with one it is locked" "$ask user-lock child 1001" all
    sleep 1.2; picture shell-locked; rm "$state/told"
    type -k Return
    soon "and unlocked again" "$ask user-unlock child 1001" all
    sleep 1.2; rm "$state/told"
    type -k Escape; sleep 0.4; row 0; type -k Return; down 10; picture shell-own; type -k Return; sleep 0.6
    check "one's own account cannot be locked" "$(titles) $(all)" "Users "
    type -k Escape; sleep 0.4; type -k Escape; sleep 0.8
    mkdir -p ~/.config/mgem; echo '{"fontSize": 20}' > ~/.config/mgem/settings.json; sleep 1
    mgem-users > /dev/null 2>&1 & sleep 3; picture shell-large
    check "with the largest letters it is no higher than the screen" \
        "$(hyprctl -j clients | jq '.[] | select(.title == "Users") | .at[1] > 0 and .at[1] + .size[1] < 720')" true ;;
names)
    top=45
    # Opens the page of an account, whose first fact is the full name, and that for a change.
    rename() { row "$1"; type -k Return -k Return; sleep 0.4; type -M ctrl -k a -m ctrl; }
    to_list() { type -k Escape; sleep 0.4; }
    picture names-none
    rename 0; type "Kim: Berg"; sleep 0.3; picture names-colon; type -k Return; sleep 0.4
    check "a colon is not sent" "$(all)" ""
    type -M ctrl -k a -m ctrl "Kim Berg"; type -k Return
    soon "a full name is changed" "SetRealName Kim Berg" all
    sleep 0.6; picture names-changed
    rm "$state/told"; to_list; rename 0; type -k Return; sleep 0.4
    check "the same name is not sent again" "$(all)" ""
    LC_ALL=C.UTF-8 type "<b>Ки́м</b> 日本" -k Return
    soon "markup and other scripts are taken as they are" "SetRealName <b>Ки́м</b> 日本" all
    sleep 0.6; picture names-markup
    rm "$state/told"; touch "$state/refuse"; to_list; rename 0; type "Bo" -k Return; sleep 0.8; picture names-refused
    check "without the password the name stays" "$(all) $(red)" " 1"
    rm "$state/refuse"; touch "$state/in-use"; to_list; rename 0; type "Bo" -k Return; sleep 0.8; picture names-in-use
    check "what the service refuses is told" "$(all) $(red)" " 1"
    asked='[{"service": "org.freedesktop.Accounts", "path": "/org/freedesktop/Accounts/User1000", "limit": 20,
        "interface": "org.freedesktop.Accounts.User", "method": "SetRealName", "signature": "s", "arguments": ["Bo"]}]'
    check "in its own words, without the bus's" "$(MGEM_CALLS="$asked" sh -c 'MGEM_WINDOW=$$ /usr/libexec/mgem-change; true' | jq -r .error.message)" \
        "running 'usermod' failed: the account is in use"
    rm "$state/in-use"; to_list; rename 0; type -k BackSpace -k Return
    soon "a name can be taken away" "SetRealName " all
    rm "$state/told"; sleep 0.4; to_list; rename 1; picture names-other; type "Lo Berg" -k Return
    soon "also of another account" "/usr/libexec/mgem-service user-name child 1001 Lo Berg" all
    sleep 0.6; picture names-other-changed
    rm "$state/told"; type -k Return -M ctrl -k a -m ctrl "No"; type -k Escape; sleep 0.4
    check "Escape leaves a name as it is, and the page open" "$(titles) $(all)" "Users "
    to_list; type -k Return; type -k Down -k Down; type -k Return; sleep 0.4; picture names-fixed
    check "a username is not to be changed" "$(titles) $(all)" "Users "
    type -k Escape; sleep 0.4; type -k Escape; sleep 0.4
    check "Escape closes it from the list" "$(titles)" "" ;;
leaving)
    top=45
    touch "$state/slow" "$state/no-groups"; row 2; type -k Return
    type "Cy" -k Return; type -k Return; type "long enough" -k Return; type "long enough" -k Return
    upper; sleep 0.4; type "dial" -k Return; main; sleep 0.4; type -k Escape
    check "closed meanwhile, it is gone" "$(titles)" ""
    soon "and comes back when something went wrong" Users titles
    type -k Escape; sleep 0.5
    check "after which it closes" "$(titles) $(grep -c 'apps/[u]sers.qml' /proc/[0-9]*/cmdline 2> /dev/null | grep -vc ':0$')" " 0" ;;
esac
cat "$state/window" "$state/services" > /mgem/.project/tools/check/tmp-window-$1.log
exit "$failed"
