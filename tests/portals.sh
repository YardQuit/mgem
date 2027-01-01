#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks what the desktop portal offers programs in an MGEM session, by session/mgem-portals.conf, and that with MGEM's
# part of it a program that was refused leave to run without a window is ended only when it has none. What programs get
# that ask for a picture is for portal_pictures.sh, for files portal_files.sh, what they are asked for
# portal_access.sh, and sharing the screen portal_share.sh. The portal is the system's own; hyprctl and the Flatpaks are
# made up, and the other desktop parts are only named. Runs only in a container that is thrown away, with the image of
# the session, after "helpers/build.sh dist/helpers": "dev root /mgem/tests/portals.sh".
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
[ "$(id -u)" = 0 ] || { echo "This is for the root of a container." >&2; exit 2; }
project="$(cd "$(dirname "$0")/.." && pwd)"
parts="$project/helpers/cmd"
for name in mgem-access-portal mgem-background-portal mgem-files-portal mgem-screenshot-portal mgem-share-portal; do
    [ -x "$project/dist/helpers/$name" ] || { echo "FAIL there is no dist/helpers/$name"; exit 1; }
done
WORK="$(mktemp -d)"
apps=()
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK" XDG_RUNTIME_DIR="$WORK" XDG_DATA_HOME="$WORK/data" XDG_CONFIG_HOME="$WORK/config"
export XDG_CURRENT_DESKTOP=MGEM:Hyprland XDG_DESKTOP_PORTAL_DIR="$WORK/portals" PATH="$WORK/bin:$PATH"
unset HYPRLAND_INSTANCE_SIGNATURE
mkdir -p "$XDG_DESKTOP_PORTAL_DIR" "$XDG_DATA_HOME/dbus-1/services" "$WORK/bin" "$WORK/.flatpak"
cp "$project/session/mgem-portals.conf" "$parts"/*-portal/*.portal "$XDG_DESKTOP_PORTAL_DIR/"
for service in "$parts"/*-portal/*.service; do
    sed "s|^Exec=/usr/libexec/|Exec=$project/dist/helpers/|" "$service" > "$XDG_DATA_HOME/dbus-1/services/${service##*/}"
done
printf '[portal]\nDBusName=org.mgem.MadeUp.gtk\nInterfaces=%s\n' \
    'org.freedesktop.impl.portal.Print;' > "$XDG_DESKTOP_PORTAL_DIR/gtk.portal"

failed=0
check() { # what, command...
    local what="$1"; shift
    if "$@"; then echo "PASS $what"; else echo "FAIL $what"; failed=1; fi
}
# Without the line the portal takes any part that offers it, with a warning.
for wanted in Access Background FileChooser ScreenCast Screenshot; do
    named="$(sed -n "s/^org\.freedesktop\.impl\.portal\.$wanted=//p" "$project/session/mgem-portals.conf")"
    check "mgem-portals.conf names MGEM's part for $wanted" \
        grep -qs "^Interfaces=org\.freedesktop\.impl\.portal\.$wanted;$" "$XDG_DESKTOP_PORTAL_DIR/$named.portal"
done

# A process in a sandbox of a kind, with the ID in its .flatpak-info, and what Flatpak says of it.
running() { # id
    local root="$WORK/$1" file
    mkdir -p "$root" "$WORK/.flatpak/$1"
    for file in /usr/bin/sleep $(ldd /usr/bin/sleep | grep -o '/[^ )]*'); do cp --parents "$file" "$root/"; done
    printf '[Application]\nname=%s\n' "$1" > "$root/.flatpak-info"
    chroot "$root" /usr/bin/sleep 200 &
    apps+=($!)
    printf '[Application]\nname=%s\n\n[Instance]\ninstance-id=%s\n' "$1" "$1" > "$WORK/.flatpak/$1/info"
    echo $! > "$WORK/.flatpak/$1/pid"
    printf '{"child-pid": %s}' $! > "$WORK/.flatpak/$1/bwrapinfo.json"
    # Flatpak says that an instance runs by a lock of this kind, which the shell has no way to take.
    python3 -I -c 'import fcntl, sys, time; f = open(sys.argv[1], "a+"); fcntl.lockf(f, fcntl.LOCK_SH); time.sleep(200)' \
        "$WORK/.flatpak/$1/.ref" > /dev/null 2>&1 &
    lockers+=($!)
}
alive() { grep -q '^State:[[:space:]]*[^Z[:space:]]' "/proc/$1/status" 2>/dev/null; }
export -f running alive
export WORK

# Says what the portal says of itself, then starts two programs that were refused and says which are left. The one
# with a window has a class for it that is not its ID, as Discord has.
result="$(timeout 60 dbus-run-session -- bash -c '
    /usr/libexec/xdg-desktop-portal > "$WORK/portal.log" 2>&1 & portal=$!
    gdbus wait --session --timeout 10 org.freedesktop.portal.Desktop
    gdbus introspect --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop
    apps=() lockers=()
    for id in org.mgem.MadeUp.Windowed org.mgem.MadeUp.Windowless; do
        gdbus call --session --dest org.freedesktop.impl.portal.PermissionStore \
            --object-path /org/freedesktop/impl/portal/PermissionStore \
            --method org.freedesktop.impl.portal.PermissionStore.SetPermission background true background "$id" \
            "['\''no'\'']" > /dev/null
    done
    running org.mgem.MadeUp.Windowed
    windowed="${apps[0]}"
    printf "#!/bin/sh\necho '\''[{\"class\": \"madeup\", \"pid\": %s}]'\''\n" "$windowed" > "$WORK/bin/hyprctl"
    chmod +x "$WORK/bin/hyprctl"
    running org.mgem.MadeUp.Windowless
    windowless="${apps[1]}"
    # The portal looks five and ten seconds after a program has come.
    for _ in $(seq 25); do alive "$windowless" || break; sleep 1; done
    sleep 6
    alive "$windowed" && echo "left: windowed"
    alive "$windowless" && echo "left: windowless"
    kill "${apps[@]}" "${lockers[@]}" "$portal" 2> /dev/null')"

# The background and the camera are offered only where there is a part that asks the person, which is MGEM's alone here.
for wanted in FileChooser Background Screenshot Camera; do
    # Without Background a program such as Pika Backup cannot be started at login, and schedules nothing.
    check "$wanted is offered" grep -q "interface org.freedesktop.portal.$wanted " <<< "$result"
done
# From version 2 on the portal asks the person about pictures that they do not choose.
version="$(sed -n '/interface org.freedesktop.portal.Screenshot /,/^  };/s/.* version = //p' <<< "$result")"
check "the portal knows the version of MGEM's part for pictures" test "$version" = "3;"
check "a refused program without a window is ended" test -z "$(grep -x 'left: windowless' <<< "$result")"
check "a refused program with a window goes on, whatever its class" grep -qx 'left: windowed' <<< "$result"
[ "$failed" = 0 ] || cat "$WORK/portal.log"
exit "$failed"
