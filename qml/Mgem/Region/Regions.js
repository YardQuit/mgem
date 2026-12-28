// SPDX-License-Identifier: GPL-3.0-or-later
// The regions that the system has, from what "locale -av" prints.
.pragma library

/**
 * Returns the regions as a list to choose from, by country. Those in another script than a country's usual
 * one are left out, since Qt has no names for them.
 */
function known(text) {
    const found = text.split(/^locale: /m).map(part => {
        const field = name => new RegExp(`^ *${name} \\| *(.+)$`, "m").exec(part)?.[1] ?? "";
        const value = /^([a-z]{2,3}_[A-Z]{2})\.utf8\s/.exec(part)?.[1];
        return value && { name: field("territory") || value, value: value, detail: field("language"), words: value };
    }).filter(region => region);
    return found.sort((a, b) => a.name.localeCompare(b.name) || a.detail.localeCompare(b.detail));
}

/** Returns the region of a locale's name, such as "sv_SE" of "sv_SE.UTF-8", or "" for none, C or POSIX. */
function keyOf(locale) {
    const key = locale.replace(/\.[^@]*/, "");
    return key === "C" || key === "POSIX" ? "" : key;
}

/** Returns the region for dates, numbers and money that these lines, each as "LANG=sv_SE.UTF-8", set. */
function of(lines) {
    const value = part => lines.find(line => line.startsWith(part + "="))?.slice(part.length + 1);
    return keyOf(value("LC_TIME") || value("LANG") || "");
}

// What a region is for, beside the language. bin/mgem-session sets the same for an account.
const parts = ["LC_TIME", "LC_NUMERIC", "LC_MONETARY", "LC_MEASUREMENT", "LC_PAPER"];

/** Returns these lines with another region, or with none for "". All that is not of a region stays as it is. */
function replaced(lines, region) {
    const rest = lines.filter(line => !parts.includes(line.split("=")[0]));
    return region === "" ? rest : rest.concat(parts.map(part => `${part}=${region}.UTF-8`));
}

/** Returns the choices for an account: the computer's region, "" for none, and then these. */
function forAccount(regions, computer) {
    const name = computer === "" ? qsTr("none set") : regions.find(one => one.value === computer)?.name ?? computer;
    return [{ name: qsTr("As the computer: %1").arg(name), value: "", detail: "" }].concat(regions);
}

/** Returns the choices for the computer: none, and then these. */
function forComputer(regions) {
    return [{ name: qsTr("None set"), value: "", detail: "" }].concat(regions);
}
