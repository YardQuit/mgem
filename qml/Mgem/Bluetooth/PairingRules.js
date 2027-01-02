// SPDX-License-Identifier: GPL-3.0-or-later
// What the Bluetooth window shows of a device, and what may be typed as its code.
.pragma library
.import "../Files/Listing.js" as Listing

/** What a device is, by the name of the icon that BlueZ gives it. */
function kindOf(icon) {
    return { "input-keyboard": "Keyboard", "input-mouse": "Mouse", "input-tablet": "Tablet", "input-gaming": "Game controller",
        "audio-headphones": "Headphones", "audio-headset": "Headset", "audio-card": "Loudspeaker", "phone": "Phone",
        "computer": "Computer", "printer": "Printer", "camera-photo": "Camera" }[icon] ?? "";
}

/**
 * Returns the devices in the order they are shown: the paired ones, those in use first, then the
 * others by name. Where two have the same name each gets a \c twin mark.
 */
function sorted(devices) {
    const rank = device => (device.paired ? 2 : 0) + (device.connected || device.changing ? 1 : 0);
    // Without a name of its own a device has its address for one, which tells a person nothing.
    const isNamed = device => device.name.trim() !== "" && !/^([0-9A-F]{2}[-:]){5}[0-9A-F]{2}$/i.test(device.name);
    const plain = device => device.name.trim().toLowerCase();
    // Counted once: anyone near by can fill the list with thousands.
    const named = new Map();
    for (const device of devices)
        named.set(plain(device), (named.get(plain(device)) ?? 0) + 1);
    return devices.filter(device => device.paired || isNamed(device))
        .map(device => Object.assign({}, device, { twin: named.get(plain(device)) > 1 }))
        .sort((a, b) => rank(b) - rank(a) || (plain(a) < plain(b) ? -1 : 1));
}

/** Returns what is written beside a device. */
function detail(device) {
    return [device.changing ? "Working..." : device.connected ? (device.paired ? "Connected" : "Connected, not paired")
            : device.paired ? "Paired" : "", device.twin ? device.address : "", device.battery >= 0 ? `Battery ${Math.round(device.battery * 100)}%` : "",
        kindOf(device.icon)].filter(part => part).join(", ");
}

/** Returns what is to be known before a new device is paired. */
function warning(device) {
    return /^input-/.test(device.icon) ? "This one can type or click on this computer. Pair it only when it is yours."
        : "Pair it only when it is yours and in pairing mode.";
}

/** Returns a line of mgem-pair as a question with its \c id, \c kind and \c code, or null when there is none. */
function question(line) {
    try {
        const said = JSON.parse(line);
        return ["confirm", "show", "pin", "passkey"].includes(said.kind)
            ? { id: said.id, kind: said.kind, code: Listing.shown(String(said.code ?? "")) } : null;
    } catch (error) {
        return null;
    }
}

/** Returns a line that mgem-pair or BlueZ wrote about what went wrong, as it goes into the log. */
function logged(line) {
    return "Pairing: " + Listing.shown(line);
}

/** Returns what to say when pairing failed, where \a started is whether mgem-pair could be run at all. */
function failure(started) {
    return started ? qsTr("It could not be paired. Is it still in pairing mode?")
        : qsTr("Pairing needs mgem-pair, of the package mgem-helpers.");
}

/** Whether \a text can be the answer to a question of this \a kind. */
function fits(kind, text) {
    return kind === "confirm" ? text === "yes" || text === "no"
        : kind === "pin" ? /^[\x20-\x7e]{1,16}$/.test(text) : /^[0-9]{1,6}$/.test(text);
}
