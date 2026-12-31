#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Tests that the text login of the first console comes when the service of the login screen cannot start. Only this
# shows it: systemd runs, and greetd and the text login are made-up. Run by "dev network", as the root of a container
# that is thrown away.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi; }

units=/etc/systemd/system
mkdir -p /usr/share/mgem
cp -r /mgem/greeter /usr/share/mgem/greeter
cp /mgem/greeter/mgem-greeter.service "$units/"
# The container has no console.
printf '[Unit]\n%s\n[Service]\nType=idle\nExecStart=/usr/bin/sleep infinity\nRestart=always\n' "$(grep StartLimit \
    /usr/lib/systemd/system/getty@.service)" > "$units/getty@tty1.service"
systemctl daemon-reload
greetd() { printf '#!/usr/bin/sh\n%s\n' "$1" > /usr/bin/greetd; chmod +x /usr/bin/greetd; }
# Starts the login screen as the computer does, waits until it is given up, and prints what there is then.
start() {
    systemctl stop getty@tty1 mgem-greeter; systemctl reset-failed
    systemctl start getty@tty1
    systemctl start --no-block mgem-greeter
    timeout 40 bash -c 'until [ "$(systemctl is-failed mgem-greeter)" = failed ]; do sleep 0.2; done'
    sleep 3
    echo "$(systemctl is-active mgem-greeter) $(systemctl is-active getty@tty1)"
}

greetd 'exec sleep infinity'
userdel greetd 2> /dev/null
check "without the account greetd" "$(start 2> /dev/null)" "failed active"
useradd -r greetd
rm /usr/bin/greetd
check "without greetd" "$(start 2> /dev/null)" "failed active"
greetd 'exit 1'
check "greetd does not take its settings" "$(start 2> /dev/null)" "failed active"
greetd 'sleep 0.5; exit 1'
check "greetd ends a little later" "$(start 2> /dev/null)" "failed active"
greetd 'exec sleep infinity'
systemctl reset-failed; systemctl start mgem-greeter; sleep 1
check "in place, and no text login beside it" "$(systemctl is-active mgem-greeter getty@tty1 | paste -sd ' ')" "active inactive"
exit "$failed"
