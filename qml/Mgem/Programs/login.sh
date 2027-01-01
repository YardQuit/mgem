#!/usr/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Gives AccountsService the colours for MGEM's login screen, for LoginLook.qml:
#   login.sh [NUMBER]...    the colours of whoever runs this, as LoginColours.js has them, or none to take them away
# AccountsService sees for itself whose account it is, and lets nobody change that of another. Nobody is asked for a
# password.
accounts() { # an object and what is called there
    busctl --system --timeout=10 --allow-interactive-authorization=no call org.freedesktop.Accounts "$@"
}
own=$(id -u)
# Also finds an account that AccountsService does not list, such as one from a server. Once something is set for it,
# it is listed.
found=$(accounts /org/freedesktop/Accounts org.freedesktop.Accounts FindUserById x "$own") || exit
found=${found#*\"}
found=${found%\"}
none="0 0 0 0 0 0 0 0"
if [ $# = 0 ]; then
    kept=$(accounts "$found" org.freedesktop.DBus.Properties Get ss org.mgem.LoginScreen Colours) || exit
    [ "$kept" != "v (uuuuuuuu) $none" ] || exit 0
    set -- $none
else
    set -- "$own" "$@"
fi
accounts "$found" org.freedesktop.DBus.Properties Set ssv org.mgem.LoginScreen Colours "(uuuuuuuu)" "$@"
