# SPDX-License-Identifier: GPL-3.0-or-later
# A UPower that is made up, on a bus of its own, for a test to pull the plug. To be sourced. upower_start gives
# $upower_bus, which mgem-shell is to get as DBUS_SYSTEM_BUS_ADDRESS. It ends with upower_end.

[ -e /run/.containerenv ] || { echo "This runs only in a container." >&2; exit 2; }
upower_start() {
    upower_dir=$(mktemp -d)
    upower_bus="unix:path=$upower_dir/bus"
    dbus-daemon --session --fork --address="$upower_bus" --print-pid > "$upower_dir/pid"
    DBUS_SYSTEM_BUS_ADDRESS="$upower_bus" timeout 150 python3 -m dbusmock --system --template upower \
        > "$upower_dir/log" 2>&1 &
    upower_mock=$!
    for _ in $(seq 50); do plugged true 2> /dev/null && return; sleep 0.2; done
}

# Puts the plug in, with "true", or pulls it out, with "false".
plugged() {
    local out=true
    [ "$1" = false ] || out=false
    busctl --address="$upower_bus" call org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.DBus.Mock \
        UpdateProperties 'sa{sv}' org.freedesktop.UPower 1 OnBattery b "$out" > /dev/null
}

upower_end() {
    kill "$upower_mock" "$(cat "$upower_dir/pid")"
    rm -r "$upower_dir"
}
