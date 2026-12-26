// SPDX-License-Identifier: GPL-3.0-or-later
// Answers as UDisks gives them, for drives that do not exist.
.pragma library

const service = "org.freedesktop.UDisks2.";
var base = "/org/freedesktop/UDisks2/";

function typed(values) {
    const found = {};
    for (const [key, value] of Object.entries(values))
        found[key] = { type: "?", data: value };
    return found;
}

function bytes(path) {
    return [...unescape(encodeURIComponent(path)), "\0"].map(letter => letter.charCodeAt(0));
}

/** Returns a drive object by its path. */
function drive(name, values) {
    return { [base + "drives/" + name]: { [service + "Drive"]: typed(Object.assign({ Media: "", MediaCompatibility: [],
        MediaRemovable: false, MediaAvailable: true, MediaChangeDetected: true, Size: 0, Removable: false, Ejectable: false,
        ConnectionBus: "", CanPowerOff: false, SiblingId: "" }, values)) } };
}

/** Returns a block object. `mounts` is a list of paths, or null for one without a file system. */
function block(name, driveName, values, mounts, more) {
    const object = { [service + "Block"]: typed(Object.assign({ Drive: driveName ? base + "drives/" + driveName : "/",
        HintSystem: false, HintIgnore: false, IdUsage: mounts ? "filesystem" : "", IdLabel: "", Size: 0,
        CryptoBackingDevice: "/" }, values)) };
    if (mounts)
        object[service + "Filesystem"] = typed({ MountPoints: mounts.map(bytes) });
    for (const [key, its] of Object.entries(more ?? {}))
        object[service + key] = typed(its);
    return { [base + "block_devices/" + name]: object };
}

/** Returns the text of an answer with these objects in it. */
function answer(objects) {
    return JSON.stringify({ type: "a{oa{sa{sv}}}", data: [Object.assign({}, ...objects)] });
}

var part = { Partition: { Number: 1 } };

/** The system's own disk, with a second system on it. */
function systemDisk(mounts) {
    return [drive("nvme", { Size: 1e12 }), block("nvme0n1", "nvme", { HintSystem: true }, null),
        block("nvme0n1p1", "nvme", { HintSystem: true, HintIgnore: true }, ["/boot/efi"], part),
        block("nvme0n1p2", "nvme", { HintSystem: true }, ["/", "/home"], part),
        block("nvme0n1p3", "nvme", { HintSystem: true, IdLabel: "Other" }, mounts ?? [], part)];
}

function stick(mounts, values) {
    return [drive("stick", Object.assign({ MediaRemovable: true, Removable: true, Ejectable: true, ConnectionBus: "usb",
        CanPowerOff: true, SiblingId: "" }, values)), block("sdb", "stick", { Size: 8e9 }, null),
        block("sdb1", "stick", { IdLabel: "STICK", Size: 8e9 }, mounts ?? [], part)];
}

/** The Mitsumi USB floppy drive, 03ee:6901, as it was read with a disk in it and without. */
function floppy(mounts) {
    return [drive("mitsumi", { Media: mounts ? "floppy" : "", MediaCompatibility: ["floppy"], MediaRemovable: true,
        Removable: true, MediaAvailable: !!mounts, MediaChangeDetected: false, Size: mounts ? 1474560 : 0,
        ConnectionBus: "usb", CanPowerOff: true }), block("sdc", "mitsumi", { Size: mounts ? 1474560 : 0 }, mounts)];
}

function disc(there) {
    return [drive("burner", { MediaCompatibility: ["optical_cd", "optical_dvd"], Media: there ? "optical_cd" : "",
        MediaRemovable: true, Removable: true, Ejectable: true, MediaAvailable: there, ConnectionBus: "usb",
        CanPowerOff: true }), block("sr0", "burner", { IdLabel: there ? "ALBUM" : "" }, there ? [] : null)];
}
