#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# In a virtual machine, keeps the screens as large as the window that the machine is shown in.
# The window then offers the screen a new size, and Hyprland takes no notice of a screen that is
# there already. This writes the sizes for hyprland/mgem.lua and tells Hyprland to use them.
# Another folder than the kernel's can be given, for the tests.
set -uo pipefail
systemd-detect-virt --quiet --vm || exit 0
file="$XDG_RUNTIME_DIR/mgem-guest.lua"
screens="${1:-/sys/class/drm}"
before="$(cat "$file" 2> /dev/null)"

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

fit
# Several come at once while a window is dragged larger, and the last one counts.
stdbuf -oL udevadm monitor --udev --subsystem-match=drm | while read -r _; do
    while read -r -t 0.3 _; do :; done
    fit
done
