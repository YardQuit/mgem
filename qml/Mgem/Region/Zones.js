// SPDX-License-Identifier: GPL-3.0-or-later
// The time zones of the system, from the lists zone.tab and iso3166.tab of tzdata.
.pragma library

// The columns of a list, without its comments.
const rows = text => text.split("\n").filter(line => line !== "" && line[0] !== "#").map(line => line.split("\t"));

/**
 * Returns the zones as a list to choose from, by city. `zones` is the text of zone.tab, which has the
 * cities of each country, and `countries` that of iso3166.tab.
 */
function known(zones, countries) {
    const country = new Map(rows(countries));
    const found = rows(zones).filter(row => row.length > 2).map(([code, , zone, note]) => ({
        name: zone.split("/").pop().replace(/_/g, " "),
        value: zone,
        detail: country.get(code) ?? code,
        words: zone.replace(/_/g, " ") + " " + (note ?? "")
    }));
    // Two countries can share a name of a city, but no zone.
    return found.concat({ name: "UTC", value: "Etc/UTC", detail: "", words: "GMT universal" })
        .sort((a, b) => a.name.localeCompare(b.name) || (a.detail < b.detail ? -1 : 1));
}

/** Returns what a zone is called, "Stockholm, Sweden", or the zone itself when it is not one of the `known`. */
function nameOf(zone, known) {
    const item = known.find(item => item.value === zone || (zone === "UTC" && item.value === "Etc/UTC"));
    return item ? [item.name, item.detail].filter(part => part).join(", ") : zone;
}

/** Returns a date and time as it is typed: "2026-12-28 15:04". */
function written(date) {
    const two = number => String(number).padStart(2, "0");
    return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())} ${two(date.getHours())}:${two(date.getMinutes())}`;
}

/** Returns the milliseconds since 1970 of a date and time that was typed, or NaN when there is no such time. */
function read(text) {
    const parts = /^(\d{4})-(\d\d?)-(\d\d?) +(\d\d?)[:.](\d\d)$/.exec(text.trim())?.slice(1).map(Number);
    if (!parts)
        return NaN;
    const [year, month, day, hour, minute] = parts, date = new Date(year, month - 1, day, hour, minute);
    // The 31st of February would be a day in March.
    return date.getMonth() === month - 1 && date.getDate() === day && date.getHours() === hour && date.getMinutes() === minute
        ? date.getTime() : NaN;
}
