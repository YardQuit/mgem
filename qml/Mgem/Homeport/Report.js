// SPDX-License-Identifier: GPL-3.0-or-later
// Turns what "homeport list --json" says into the lines of the Drives window. The names
// in it come from the drives themselves, so nothing passes on unchecked.
.pragma library
.import Mgem.Files as Files

const list = value => Array.isArray(value) ? value : [];
const text = value => typeof value === "string" ? Files.Listing.shown(value) : "";
const size = value => Files.Listing.sizeText(typeof value === "number" && value >= 0 ? value : 0);

function contentOf(volume) {
    const content = text(volume.content);
    if (volume.encryption === "locked")
        return "encrypted";
    if (volume.encryption === "unlocked")
        return content ? content + ", encrypted" : "encrypted";
    return content || "nothing known";
}

function stateOf(volume) {
    const places = list(volume.mounted_at).map(text);
    if (volume.system === true)
        return "This system";
    if (places.length > 0)
        return "On " + places.join(", ");
    return volume.encryption === "locked" ? "Locked" : "Not mounted";
}

/**
 * Returns the lines to show, or null when the report cannot be read or has a form that
 * this version does not know. A line has a \c kind, "drive", "volume", "heading" or
 * "place", a \c name, and for most a \c detail, a \c state or an \c icon.
 */
function lines(report) {
    let found;
    try {
        found = JSON.parse(report);
    } catch (error) {
        return null;
    }
    if (found?.format !== 0 || !Array.isArray(found.drives))
        return null;
    const lines = [];
    for (const drive of found.drives) {
        const detail = [size(drive?.size)];
        if (drive?.spinning === true)
            detail.push("hard disk");
        if (drive?.removable === true)
            detail.push("removable");
        lines.push({ kind: "drive", name: text(drive?.name) || "Without a name", detail: detail.join(", "),
            icon: drive?.removable === true ? "drive-removable-media" : "drive-harddisk" });
        for (const volume of list(drive?.volumes).map(volume => volume ?? {})) {
            const label = text(volume.label), device = text(volume.device);
            lines.push({ kind: "volume", name: label || device,
                detail: (label ? [device] : []).concat(size(volume.size), contentOf(volume)).join(", "),
                state: stateOf(volume) });
        }
    }
    const places = list(found.mount_points);
    if (places.length > 0)
        lines.push({ kind: "heading", name: "Mount points" });
    for (const place of places)
        lines.push({ kind: "place", name: text(place?.path),
            state: { mounted: "In use", unused: "Not in use", missing: "Its drive is missing" }[place?.state] ?? "" });
    return lines;
}
