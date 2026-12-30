#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks colours of one's own, for the desk and the active frame, in a real MGEM session. Runs
# inside a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives
# it "point", "click" and "type".
set -uo pipefail
failed=0

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
colour() { grim -t ppm -g "$1,$2 1x1" - | tail -c 3 | od -An -tu1 | xargs; }
setting() { jq -r ".$1" ~/.config/mgem/settings.json; }
# Types a code into the chooser: from its sliders, Tab goes on to the box.
code() { type -k Tab -k Tab -k Tab; type -M ctrl a -m ctrl; type "$1"; sleep 0.6; }

mgem-control > /tmp/control.log 2>&1 & sleep 2
read -r x y < <(hyprctl -j clients | jq -r '.[0].at | "\(.[0]) \(.[1])"')
grim /mgem/.project/tools/check/tmp-look.png 2> /dev/null
# The line for the desk colour is the third under the themes; its button comes after one dot.
point $((x + 423)) $((y + 240)); click; sleep 0.5
grim /mgem/.project/tools/check/tmp-colour.png 2> /dev/null
code 336699
check "the desk changes at once" "$(colour 1200 600) $(setting deskColour)" "51 102 153 #336699"
grim /mgem/.project/tools/check/tmp-colour-typed.png 2> /dev/null
type -k Escape; sleep 0.4
check "Escape goes back to the pages" "$(hyprctl -j clients | jq -r '.[0].title')" "Control Panel"
grim /mgem/.project/tools/check/tmp-look-own.png 2> /dev/null
type -k Escape; sleep 0.8
check "Cancel gives the theme's back" "$(colour 1200 600)" "79 195 107"

echo '{ "deskColour": "#336699", "theme": "clay", "dark": true }' > ~/.config/mgem/settings.json; sleep 1
check "it stays with another theme" "$(colour 1200 600)" "51 102 153"
echo '{ "deskColour": "red" }' > ~/.config/mgem/settings.json; sleep 1
check "what is no colour is the theme's" "$(colour 1200 600)" "79 195 107"
echo '{ "theme": "gone", "dark": true }' > ~/.config/mgem/settings.json; sleep 1
check "a theme that is gone has the usual colours, dark ones too" "$(colour 1200 600)" "31 74 44"
echo '{}' > ~/.config/mgem/settings.json; sleep 0.5

# What the other programs are given: the frame, GTK and Qt, kitty and the icons.
given() {
    local look=~/.local/state/mgem theme icons
    theme="$(gsettings get org.gnome.desktop.interface gtk-theme | tr -d "'")"
    icons="$(gsettings get org.gnome.desktop.interface icon-theme | tr -d "'")"
    echo "$(grep -c "fff3a0 000000 ink: line 0 0, line 12 0" "$look/hyprland-look.lua")" \
        "$(grep -c "accent_bg_color #fff3a0" ~/.local/share/themes/"$theme"/gtk-3.0/gtk.css)" \
        "$([ "$(grep "^url_color " "$look/kitty/kitty.conf")" != "$usual" ] && echo yes)" \
        "$(grep -l "#fff3a0" ~/.local/share/icons/"$icons"/*/* | head -1 | wc -l)"
}
usual="$(grep "^url_color " ~/.local/state/mgem/kitty/kitty.conf)"
echo '{ "accentColour": "#fff3a0", "tiledTitleStyle": "accent" }' > ~/.config/mgem/settings.json; sleep 4
check "an accent of one's own reaches the other programs" "$(given)" "1 1 yes 1"
grim /mgem/.project/tools/check/tmp-look-accent.png 2> /dev/null
echo '{}' > ~/.config/mgem/settings.json; sleep 0.5

mgem-control > /tmp/control2.log 2>&1 & sleep 1.8
point $((x + 423)) $((y + 300)); outer pointer scroll 900; sleep 0.8
grim /mgem/.project/tools/check/tmp-windows.png 2> /dev/null
exit "$failed"
