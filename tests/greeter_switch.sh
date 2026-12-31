#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Tests "mgem-greeter on" and "off" on the links of systemd, with made-up login screens. Nothing is started. Run by
# "dev root", as the root of a container that is thrown away.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi; }
link=/etc/systemd/system/display-manager.service
in_use() { local to; to="$(readlink "$link")" && echo "${to##*/}"; }
switch() { said="$(/mgem/bin/mgem-greeter "$@" 2>&1)"; code=$?; }

units=/usr/lib/systemd/system
for one in gdm sddm greetd; do
    [ -e "$units/$one.service" ] || printf '[Service]\nExecStart=/usr/bin/true\n[Install]\nAlias=display-manager.service\n' > "$units/$one.service"
done
rm -f "$link"
switch
check "none at first" "$said" "There is no login screen, only the text login."
switch on
check "a part is missing, and on changes nothing" "$code $(in_use) $(ls /etc/mgem 2> /dev/null)" "1  "
mkdir -p /usr/share/mgem
cp -r /mgem/greeter /usr/share/mgem/greeter
cp /mgem/greeter/mgem-greeter.service "$units/"
cp /mgem/greeter/mgem-greeter.pam /usr/lib/pam.d/mgem-greeter
mkdir -p /usr/share/wayland-sessions && touch /usr/share/wayland-sessions/mgem.desktop
cp /mgem/dist/helpers/mgem-greeter-login /usr/libexec/
for file in /usr/bin/greetd /usr/bin/agreety; do [ -e "$file" ] || touch "$file"; done
getent passwd greetd > /dev/null || useradd -r greetd

systemctl --quiet enable gdm.service
sed -i 's/^hl.config(/hl.confg(/' /usr/share/mgem/greeter/greeter.lua
switch on
check "Hyprland does not take the settings, and on changes nothing" "$code $(in_use)" "1 gdm.service"
cp /mgem/greeter/greeter.lua /usr/share/mgem/greeter/
switch on
check "the check leaves nothing in /" "$(ls -A / | grep -c -e socket -e hyprland.log)" 0
check "on" "$code $(in_use) $(cat /etc/mgem/login-screen-before)" "0 mgem-greeter.service gdm.service"
switch on
check "a second time it keeps what was before" "$code $(cat /etc/mgem/login-screen-before)" "0 gdm.service"
useradd -s /opt/fish erik; useradd -s /usr/sbin/nologin shut
switch off; switch on
check "on names who cannot log in for the shell, and goes on" "$code $(in_use) $(grep "cannot log in" <<< "$said")" \
    "0 mgem-greeter.service erik cannot log in at MGEM's login screen until /etc/shells has this line: /opt/fish"
echo /opt/fish >> /etc/shells
switch on
check "and nobody when the line is there" "$code $said" "0 MGEM's own login screen is in use already."
switch off
check "off goes back" "$code $(in_use) $(ls /etc/mgem)" "0 gdm.service "
switch off
check "off changes nothing when it is not in use" "$code $(in_use)" "0 gdm.service"

switch on; ln -s /dev/null /etc/systemd/system/gdm.service; switch off
check "the one before cannot be switched on, and another comes" "$code $(in_use) $(grep -v systemd <<< "$said" | tail -n 2 | paste -sd ' ')" \
    "0 sddm.service The login screen of gdm cannot be switched on. The login screen of sddm comes at the next start."
rm /etc/systemd/system/gdm.service; systemctl --quiet enable --force gdm.service
switch on; for one in gdm sddm; do ln -s /dev/null "/etc/systemd/system/$one.service"; done; switch off
check "none can be switched on, and the text login comes" "$code [$(in_use)] $(tail -n 1 <<< "$said")" \
    "0 [] The text login comes at the next start, as there is no other login screen."
rm /etc/systemd/system/{gdm,sddm}.service; systemctl --quiet enable --force gdm.service
switch on; mv "$units/mgem-greeter.service" /tmp/; switch off
check "its own unit is gone, and off goes back all the same" "$code $(in_use)" "0 gdm.service"
mv /tmp/mgem-greeter.service "$units/"

switch on; rm "$units/gdm.service"; switch off
check "the one before is gone, and another is there" "$code $(in_use)" "0 sddm.service"
switch on; echo '../../tmp/x.service --now' > /etc/mgem/login-screen-before; switch off
check "a damaged note" "$code $(in_use)" "0 sddm.service"
rm -f "$link"; switch on; switch off
check "there was only the text login" "$code [$(in_use)]" "0 []"
switch on; rm /etc/mgem/login-screen-before "$units"/{sddm,greetd}.service; switch off
check "nothing to go back to" "$code [$(in_use)]" "0 []"
said="$(setpriv --reuid=1000 --clear-groups /mgem/bin/mgem-greeter on 2>&1)"
check "only an administrator can" "$? $(in_use)" "1 "
exit "$failed"
