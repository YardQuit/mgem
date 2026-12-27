// SPDX-License-Identifier: GPL-3.0-or-later
// Turns what UDisks, the system's disk service, answers into the drives on the
// desktop, and says which calls open and release one.
.pragma library
.import Mgem.Files as Files

const service = "org.freedesktop.UDisks2", start = "/org/freedesktop/UDisks2";
const call = ["busctl", "--system", "--json=short", "--timeout=120", "call", service];
// Unmounting writes what is left, which takes long on a slow stick.
const slowCall = call.map(part => part.startsWith("--timeout") ? "--timeout=7200" : part);
// So many icons one drive may have. A made-up partition table can hold hundreds.
const most = 8;
const nothing = "/";

/** The command that asks for everything UDisks knows. It moves no drive. */
var listCommand = [...call, start, "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"];
/** The command that prints a line for each change UDisks tells of. */
var watchCommand = ["gdbus", "monitor", "--system", "--dest", service];

const icons = {
    floppy: "media-floppy", disc: "media-optical", card: "media-flash", stick: "drive-removable-media",
    disk: "drive-harddisk"
};
const names = { floppy: "Floppy", disc: "Disc", card: "Card", stick: "Stick", disk: "Disk" };

// Returns the properties of one interface of an object, or null.
function propertiesOf(object, name) {
    const found = object?.[service + "." + name];
    if (!found)
        return null;
    const values = {};
    for (const [key, value] of Object.entries(found))
        values[key] = value?.data;
    return values;
}

// Returns the URI of a path that is given as bytes with a zero at the end, spelled as GIO spells it.
function uriOfBytes(bytes) {
    return "file://" + bytes.filter(byte => byte !== 0).map(byte => {
        const letter = String.fromCharCode(byte);
        return /[A-Za-z0-9\-_.!~*'()\/$&+,:=@]/.test(letter) ? letter
            : "%" + byte.toString(16).toUpperCase().padStart(2, "0");
    }).join("");
}

/** Returns what a drive is: "floppy", "disc", "card", "stick" or "disk". `drive` has UDisks' properties. */
function kindOf(drive) {
    const media = [drive.Media ?? "", ...(drive.MediaCompatibility ?? [])];
    const is = start => media.some(name => name.startsWith(start));
    // Some floppy drives do not say so, but no other disk has these sizes.
    if (is("floppy") || (drive.MediaRemovable && [1474560, 737280].includes(Number(drive.Size))))
        return "floppy";
    if (is("optical"))
        return "disc";
    if (is("flash") || drive.ConnectionBus === "sdio")
        return "card";
    return drive.ConnectionBus === "usb" || drive.Removable ? "stick" : "disk";
}

// Whether a mounted disk is one that a person mounted, and no part of the system.
function isOwnPlace(uri) {
    return /^file:\/\/\/(run\/media|media|mnt)\/./.test(uri);
}

// Returns the drives, by path, and the blocks in the answer to `listCommand`, or null when it cannot be read.
function read(text) {
    let objects;
    try {
        objects = JSON.parse(text).data[0];
    } catch (error) {
        return null;
    }
    if (!objects)
        return null;
    const drives = new Map(), blocks = [];
    for (const [path, object] of Object.entries(objects)) {
        // The paths become arguments of commands.
        if (!/^\/org\/freedesktop\/UDisks2\/[\w\/]+$/.test(path))
            continue;
        const drive = propertiesOf(object, "Drive"), block = propertiesOf(object, "Block");
        if (drive)
            drives.set(path, drive);
        if (block)
            blocks.push({ path, block, mounts: propertiesOf(object, "Filesystem")?.MountPoints,
                clear: propertiesOf(object, "Encrypted")?.CleartextDevice,
                partition: !!propertiesOf(object, "Partition") });
    }
    // What is in an unlocked disk is a block of its own, that names the locked one.
    const backing = found => blocks.find(other => other.path === found.block.CryptoBackingDevice) ?? found;
    return { drives, blocks, backing, driveOf: found => backing(found).block.Drive };
}

/**
 * Whether nothing on the drive at `path` is in use, by the answer to `listCommand`. False when
 * the answer cannot be read. UDisks does not tell which volumes lie on a drive that is part of a
 * volume group, so such a drive is never said to be free.
 */
function isFree(text, path) {
    const known = read(text);
    return !!known && !known.blocks.some(found => known.driveOf(found) === path
        && (found.mounts?.length || found.block.IdUsage === "raid"));
}

/**
 * Returns the drives in the answer to `listCommand`, in the form of
 * Listing.parse, with `drive` for what the calls need. Returns null when the
 * answer cannot be read.
 *
 * What can be taken out is shown, by file system. An internal disk is shown while it
 * is mounted in one of the places for disks. A drive that does not tell when a disk is
 * put in is always shown.
 */
function parse(text) {
    const known = read(text);
    if (!known)
        return null;
    const { drives, blocks, backing, driveOf } = known;

    const items = [];
    for (const [path, drive] of drives) {
        const hasSibling = !!drive.SiblingId
            && [...drives].some(([other, its]) => other !== path && its.SiblingId === drive.SiblingId);
        const kind = kindOf(drive), own = blocks.filter(found => driveOf(found) === path);
        const whole = own.find(found => !found.partition && found === backing(found));
        if (!whole)
            continue;
        // The system may also run from a stick, which UDisks takes for any other.
        const placed = found => (found.mounts ?? []).every(mount => isOwnPlace(uriOfBytes(mount)));
        const internal = whole.block.HintSystem || !own.every(placed);
        // Such a drive is never switched off or taken out, only unmounted.
        const stays = internal || kind === "disk";
        const mountOf = found => found.mounts?.length ? uriOfBytes(found.mounts[0]) : "";
        let shown = own.filter(found => !backing(found).block.HintIgnore
            && (found.block.IdUsage === "filesystem"
                || (found.block.IdUsage === "crypto" && (found.clear ?? nothing) === nothing))
            && (!internal || (mountOf(found) !== "" && placed(found))));
        if (shown.length === 0 && !internal && !whole.block.HintIgnore
                && (drive.MediaAvailable || !drive.MediaChangeDetected))
            shown = [whole];
        for (const found of shown.slice(0, most)) {
            const mount = mountOf(found), locked = found.block.IdUsage === "crypto";
            const size = Number(found.block.Size ?? 0);
            // The others on such a drive may belong to the system and are left alone.
            const concerned = stays ? [...new Set([found, backing(found)])] : own;
            items.push({
                uri: "udisks:" + found.path, icon: icons[kind], folder: true, type: "inode/directory",
                link: false, readable: true, executable: true, size: 0, modified: 0, emblem: locked ? "lock" : "",
                name: Files.Listing.driveName(found.block.IdLabel ?? "") || (["stick", "disk"].includes(kind) && size > 0
                    ? `${names[kind]} ${Files.Listing.sizeText(size)}` : names[kind]),
                drive: {
                    kind, stays, mount, mounts: (found.mounts ?? []).map(uriOfBytes), locked, block: found.path, whole: whole.path, path,
                    uuid: found.block.IdUUID ?? "",
                    usable: found.block.IdUsage === "filesystem",
                    looks: !drive.MediaChangeDetected,
                    ejects: !stays && !!drive.Ejectable,
                    // Others in the same case, such as a second slot for cards, would go off too.
                    powersOff: !stays && kind === "stick" && !!drive.CanPowerOff && !hasSibling,
                    mounted: [].concat(...concerned.map(other => (other.mounts ?? []).map(() => other.path))),
                    unlocked: concerned.filter(other => (other.clear ?? nothing) !== nothing).map(other => other.path)
                }
            });
        }
    }
    return items.sort((a, b) => a.uri < b.uri ? -1 : 1);
}

/**
 * Whether `now` is the drive that `item` was, both from `parse`, with the same disk in it. A drive
 * that had none, or one that cannot be read, may have got one since.
 */
function isSame(item, now) {
    return item.uri === now.uri && item.drive.path === now.drive.path
        && (!item.drive.usable || (item.drive.uuid === now.drive.uuid && item.name === now.name));
}

/** Returns the command that has a drive look whether there is a disk in it. */
function lookCommand(drive) {
    return [...call, drive.whole, service + ".Block", "Rescan", "a{sv}", "0"];
}

/** Returns the command that mounts a drive's file system. */
function mountCommand(drive) {
    return [...call, drive.block, service + ".Filesystem", "Mount", "a{sv}", "0"];
}

/** Returns the URI in the answer to `mountCommand`, or "". */
function mountedAt(text) {
    try {
        const path = JSON.parse(text).data[0];
        return typeof path === "string" && path.startsWith("/") ? Files.Listing.uriOf(path) : "";
    } catch (error) {
        return "";
    }
}

/**
 * Returns the commands, in order, after which a drive can be taken out. All its
 * file systems are unmounted, which writes what is left. The next is only for when
 * the one before has worked.
 */
function ejectCommands(drive) {
    const commands = [
        ...drive.mounted.map(path => [...slowCall, path, service + ".Filesystem", "Unmount", "a{sv}", "0"]),
        ...drive.unlocked.map(path => [...slowCall, path, service + ".Encrypted", "Lock", "a{sv}", "0"])
    ];
    if (drive.powersOff)
        commands.push([...slowCall, drive.path, service + ".Drive", "PowerOff", "a{sv}", "0"]);
    else if (drive.ejects)
        commands.push([...slowCall, drive.path, service + ".Drive", "Eject", "a{sv}", "0"]);
    return commands;
}

/** Returns what letting a drive go is called in a menu, or "" when there is nothing to let go. */
function ejectName(drive) {
    // It is a part of the computer and cannot be taken out.
    if (drive.stays)
        return drive.mounted.length > 0 ? "Unmount" : "";
    return drive.powersOff || (drive.ejects && drive.kind !== "floppy") || drive.mounted.length > 0 ? "Eject" : "";
}

/**
 * Returns the drives that can be taken out now, each once, as { name, item }. A stick with several file systems has
 * the names of all of them, and `item` is one of them: ejecting takes the whole drive.
 */
function ejectable(items) {
    const drives = new Map();
    for (const item of items.filter(item => ejectName(item.drive) === "Eject"))
        drives.set(item.drive.path, [...(drives.get(item.drive.path) ?? []), item]);
    return [...drives.values()].map(all => {
        const name = all.map(item => item.name).join(", ");
        return { name: name.length > 40 ? name.slice(0, 39) + "\u2026" : name, item: all[0] };
    });
}

/** Returns the one of `items` that the file or folder `uri` is on, or null. A drive can be mounted inside another. */
function holding(items, uri) {
    let best = null, longest = 0;
    for (const item of items)
        for (const mount of item.drive.mounts)
            if (mount.length > longest && Files.Listing.within(uri, mount)) {
                best = item;
                longest = mount.length;
            }
    return best;
}

/** Returns what to say when a drive has been let go, or "" when it shows by itself. */
function ejectedText(item) {
    if (item.drive.kind === "floppy" && !item.drive.stays && !item.drive.ejects)
        return `"${item.name}" is unmounted and can be taken out with the button on the drive. The icon is the drive's and stays.`;
    if (item.drive.stays || (item.drive.ejects && !item.drive.powersOff))
        return "";
    return `"${item.name}" is unmounted and can be taken out.`;
}

/** Returns a sentence for why a call failed for the drive `name`, from what busctl printed. */
function reasonFor(message, name) {
    const text = message.trim().replace(/^Call failed: /, "");
    // A path has the label in it, which could hold any of the words below. The reason comes last.
    const reason = /\/(media|mnt)\//.test(text) ? text.slice(text.lastIndexOf(": ") + 1).trim() : text;
    if (/timed out/i.test(reason))
        return `"${name}" is still being written to. Do not take it out yet.`;
    if (/busy|in use/i.test(reason))
        return `A program still uses "${name}". Close what is open from it and try again.`;
    if (/not authorized|dismissed|authentication/i.test(reason))
        return `"${name}" needs a permission that you do not have.`;
    const said = Files.Listing.shown(reason.split("\n")[0]).slice(0, 200).replace(/\.$/, "");
    return `The disk service could not do it for "${name}"` + (said ? ": " + said : "") + ".";
}
