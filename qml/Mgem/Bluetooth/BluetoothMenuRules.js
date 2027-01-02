// SPDX-License-Identifier: GPL-3.0-or-later
// What the menu bar shows of Bluetooth: its icon, and the lines of the menu that hangs from it. The names of devices
// are chosen by whoever made or holds them; they are only ever shown.
.pragma library
.import Mgem.Files as Files

/** Returns "off", "on" or "connected" for an adapter that is `on`, with the devices of `list`, as Pairs has them. */
function sign(on, list) {
    return !on ? "off" : list.some(device => device.paired && device.connected) ? "connected" : "on";
}

/** Returns what a screen reader says of the sign. */
function spoken(sign) {
    return { off: qsTr("Bluetooth is off"), on: qsTr("Bluetooth is on"),
        connected: qsTr("Bluetooth: a device is connected") }[sign] ?? "";
}

/** Returns the drawing that stands for a device, by the name of the icon that BlueZ gives it. */
function picture(icon) {
    // The name is from the device: only these of them are known, and it is never part of the drawing's.
    const device = kind => "mgem-device-" + kind + "-symbolic";
    switch (icon) {
    case "audio-headphones": return device("headphones");
    case "audio-headset": return device("headset");
    case "audio-card": return device("speaker");
    case "input-keyboard": return device("keyboard");
    case "input-mouse": return device("mouse");
    case "input-gaming": return device("gaming");
    case "phone": return device("phone");
    case "computer": return device("computer");
    default: return "mgem-bluetooth-on-symbolic";
    }
}

// What each device of the held lines is called, by its key. Two alike have the end of their address. The names are cut
// shorter than a network's: the picture and the battery take room, and what tells two apart must stay.
function names(held) {
    const devices = held.map(one => ({ key: one.key, shown: one.device.name, address: one.device.address }));
    const cut = name => Files.Listing.cut(name, 44, 28);
    return Files.Listing.toldApart(devices, device => device.address.slice(-5), cut);
}

// A line for each paired device that the menu has.
function devices(held) {
    const called = names(held);
    return held.map(one => {
        const device = one.device, there = !one.gone;
        const battery = there && device.connected && device.battery >= 0 ? Math.round(device.battery * 100) + "%" : "";
        return { tag: "device " + one.key, text: called[one.key], checked: there && device.connected, off: one.gone,
            keys: one.gone ? qsTr("Gone") : device.changing ? qsTr("Working...") : battery,
            picture: picture(device.icon), keepsEnd: true,
            does: { what: device.connected || device.changing ? "disconnect" : "connect", key: one.key,
                name: called[one.key] } };
    });
}

/**
 * Returns the lines of the menu, as MenuLine takes them, each with what it `does` and a `tag` that says which it is;
 * that of a device has its `picture` too, and `keepsEnd`. `facts` has `on`, `blocked`, and the paired devices that the menu has,
 * `held`, as LineRules.hold returns them with each as its `device`.
 */
function lines(facts) {
    const heading = { heading: true, text: qsTr("Bluetooth") }, line = { line: true };
    const window = { tag: "window", text: qsTr("Bluetooth..."), does: { what: "window" } };
    if (facts.blocked)
        return [heading, { text: qsTr("Off by a switch of the computer"), off: true }, line, window];
    const found = !facts.on ? [] : facts.held.length > 0 ? devices(facts.held)
        : [{ text: qsTr("No paired devices"), off: true }];
    // The line keeps the switch from being taken for a device, where there is anything above it.
    const radio = { tag: "radio", text: facts.on ? qsTr("Turn Bluetooth off") : qsTr("Turn Bluetooth on"),
        does: { what: "radio", on: !facts.on } };
    return [heading].concat(found, found.length > 0 ? line : [], radio, window);
}
