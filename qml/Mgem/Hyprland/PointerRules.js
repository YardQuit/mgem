// SPDX-License-Identifier: GPL-3.0-or-later
// Which mice, touchpads and other pointing devices there are, from what Hyprland and the kernel say.
// Their names come from the hardware and can hold anything.
.pragma library
.import Mgem.Files as Files
.import Mgem.Settings as Settings

// Returns the kernel's name of a device as Hyprland writes it. Letters outside ASCII stay as they are.
const written = name => name.replace(/[ \n,]/g, "-").replace(/[A-Z]/g, letter => letter.toLowerCase());

// Returns the device's name without the number that Hyprland adds to one that another device has too.
const bare = name => name.replace(/-\d+$/, "");

// Returns the pointing devices in the text of /proc/bus/input/devices: the `name` of each, whether it
// is a touchpad, `pad`, and whether a program made it up, `made`.
function known(text) {
    return text.split("\n\n").map(part => {
        const lines = part.split("\n");
        const after = start => lines.find(line => line.startsWith(start))?.slice(start.length) ?? "";
        const bits = name => parseInt(after(`B: ${name}=`).split(" ").pop() || "0", 16);
        return {
            name: after('N: Name="').slice(0, -1),
            mouse: /(^| )mouse\d/.test(after("H: Handlers=")),
            // A touchpad has absolute places and moves a pointer, and is not the stick between the keys.
            pad: (bits("EV") & 8) !== 0 && (bits("PROP") & 33) === 1,
            // What is connected by Bluetooth is virtual too, but in another folder.
            made: after("S: Sysfs=").startsWith("/devices/virtual/input/")
        };
    }).filter(device => device.mouse && device.name !== "");
}

/** Returns the names of the pointing devices in the answer to "hyprctl devices -j", or null when it is none. */
function namesIn(answer) {
    try {
        const mice = JSON.parse(answer).mice;
        return Array.isArray(mice) ? mice.map(mouse => mouse?.name)
            .filter(name => typeof name === "string" && Settings.Look.isDeviceName(name)) : null;
    } catch (error) {
        return null;
    }
}

/**
 * Returns the pointing devices, sorted by what they are called. Each has the \c name that Hyprland gives
 * it, the \c title to show, and whether it is a touchpad, \c pad, and \c connected, which is false only
 * where Hyprland has said so. Takes the answer to "hyprctl devices -j", the text of
 * /proc/bus/input/devices, and the names of the devices that have settings, which are there also while
 * they are not connected. What programs make up is left out.
 */
function all(answer, kernel, kept) {
    const devices = known(kernel), names = namesIn(answer);
    const found = [...new Set((names ?? []).concat(kept))].map(name => {
        const called = wanted => devices.filter(device => written(device.name) === wanted);
        const exact = called(name), same = exact.length > 0 ? exact : called(bare(name));
        const words = name.replace(/[-_ ]+/g, " ").trim();
        const title = same[0]?.name ?? (words.charAt(0).toUpperCase() + words.slice(1) || name);
        return {
            name: name, connected: names === null || names.includes(name),
            title: Files.Listing.shown(title).replace(/\s+/g, " ").trim() || "?",
            pad: same.length > 0 ? same.some(device => device.pad) : /touchpad|trackpad/.test(name),
            real: same.some(device => !device.made)
        };
    }).filter(device => device.real || kept.includes(device.name));
    found.sort((one, other) => one.title.localeCompare(other.title) || one.name.localeCompare(other.name));
    // Those that are shown alike have a number, which no other has in its name.
    const taken = new Set(found.map(device => device.title)), seen = new Set();
    return found.map(device => {
        let title = device.title;
        for (let number = 2; seen.has(device.title) && taken.has(title); number++)
            title = `${device.title} (${number})`;
        seen.add(device.title);
        taken.add(title);
        return { name: device.name, title: title, pad: device.pad, connected: device.connected };
    });
}
