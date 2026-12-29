#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# In a virtual machine, keeps the screens as large as the window that the machine is shown in.
# The window then offers the screen a new size, and Hyprland takes no notice of a screen that is
# there already. This writes the sizes for hyprland/mgem.lua and tells Hyprland to use them.
# With SPICE, as in virt-manager and Boxes, the window offers a size only while spice-vdagent runs
# in the session. It is started here. It also lets that window share the clipboard and send files.
# Another folder than the kernel's and another channel can be given, for the tests.
set -uo pipefail
systemd-detect-virt --quiet --vm || exit 0
file="$XDG_RUNTIME_DIR/mgem-guest.lua"
screens="${1:-/sys/class/drm}"
channel="${2:-/dev/virtio-ports/com.redhat.spice.0}"
before="$(cat "$file" 2> /dev/null)"

# Has Hyprland take the sizes that are offered now, when they are other ones than before.
fit() {
    local folder name mode text=""
    for folder in "$screens"/card*-*; do
        [ "$(cat "$folder/status" 2> /dev/null)" = connected ] && read -r mode < "$folder/modes" || continue
        name="${folder##*/}" name="${name#card*-}"
        # The first is the one that is offered.
        [[ "$name" =~ ^[A-Za-z0-9-]+$ && "$mode" =~ ^[0-9]{3,5}x[0-9]{3,5}$ ]] &&
            text+="{ output = \"$name\", mode = \"$mode\" }, "
    done
    text="return { $text}"
    [ "$text" != "$before" ] || return 0
    before="$text"
    echo "$text" > "$file.new" && mv "$file.new" "$file" && hyprctl eval 'mgem.fit()' > /dev/null
}

listener="" agent=""
# mgem-shell stops only this script when it ends.
trap 'kill $listener $agent 2> /dev/null' EXIT
trap exit TERM INT HUP
# It says a few words once it listens, so that nothing is missed before.
exec 3< <(exec stdbuf -oL udevadm monitor --udev --subsystem-match=drm)
listener=$!
if [ -e "$channel" ] && command -v spice-vdagent > /dev/null; then
    # At each login it would also set the volume and the microphone to what the window has, in place of
    # what was chosen here. It does so by ALSA, for which it finds no card this way.
    ALSA_CONFIG_PATH=/dev/null spice-vdagent -x > /dev/null 2>&1 3<&- &
    agent=$!
fi
fit
while read -r -u 3 _; do
    # Several come at once while a window is dragged larger, and the last one counts.
    while read -r -t 0.3 -u 3 _; do :; done
    fit
done
