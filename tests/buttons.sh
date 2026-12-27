#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks what other programs are told of the look and of the buttons in their own title bars, in "dev session".
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This changes settings, so it runs only in the container." >&2; exit 2; }
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
told() { gsettings get "org.gnome.desktop.$1" "$2" | tr -d "'"; }
# Waits until something is told, for at most six seconds.
wait_for() { local i; for i in $(seq 30); do [ "$(told "$1" "$2")" = "$3" ] && break; sleep 0.2; done; }

gsettings set org.gnome.desktop.wm.preferences button-layout "appmenu:minimize,maximize,close"
echo '{ "dark": true }' > ~/.config/mgem/settings.json
wait_for interface color-scheme prefer-dark
wait_for wm.preferences button-layout appmenu:close
check "programs are told of dark mode" "$(told interface color-scheme)" prefer-dark
check "and have MGEM's theme" "$(told interface gtk-theme | grep -c '^MGEM-')" 1
check "their own title bars only close" "$(told wm.preferences button-layout)" appmenu:close
echo '{ "ownClose": false }' > ~/.config/mgem/settings.json
wait_for wm.preferences button-layout :
check "or have no buttons" "$(told wm.preferences button-layout)" :
exit "$failed"
