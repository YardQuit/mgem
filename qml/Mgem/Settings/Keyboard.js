// SPDX-License-Identifier: GPL-3.0-or-later
// The keyboard's layouts and special keys: what the computer has, what the settings
// say, and what there is to choose from. A layout is written as "se", or with its
// variant as "us(altgr-intl)".
.pragma library

const layout = /^[A-Za-z0-9_-]+(\([A-Za-z0-9_-]+\))?$/;
const option = /^[A-Za-z0-9_]+:[A-Za-z0-9_-]+$/;
/** The keyboard can have no more layouts than this at a time. */
const most = 4;

// The options that settle the same thing.
const families = {
    layoutSwitch: /^grp:/,
    capsLock: /^(caps:|ctrl:(nocaps|swapcaps))/,
    composeKey: /^compose:/
};

/**
 * Returns the `layouts` and `options` set for the whole computer. Takes the text of
 * /etc/X11/xorg.conf.d/00-keyboard.conf and of /etc/vconsole.conf, which systemd writes;
 * the first counts when it names a layout.
 */
function computer(xorg, console) {
    const inXorg = key => new RegExp(`^\\s*Option\\s+"Xkb${key}"\\s+"([^"]*)"`, "m").exec(xorg)?.[1] ?? "";
    const inConsole = key => new RegExp(`^XKB${key.toUpperCase()}="?([^"\\n]*)`, "m").exec(console)?.[1] ?? "";
    const from = inXorg("Layout") ? inXorg : inConsole;
    const variants = from("Variant").split(",");
    const layouts = from("Layout").split(",").map((name, index) => {
        const variant = (variants[index] ?? "").trim();
        return name.trim() + (variant ? `(${variant})` : "");
    }).filter(name => layout.test(name)).slice(0, most);
    return {
        layouts: layouts.length > 0 ? layouts : ["us"],
        options: from("Options").split(",").map(name => name.trim()).filter(name => option.test(name))
    };
}

// Layouts that have no Latin letters by themselves, variants of them that do, and variants of the others that do not.
const otherLetters = /^(af|am|ara|bd|bg|brai|bt|by|eg|et|ge|gn|gr|il|in|iq|ir|kg|kh|kz|la|lk|ma|mk|mm|mn|mv|my|np|pk|rs|ru|sy|th|tj|ua)\b/;
const latinVariant = /\((latin.*|eng|french|us|us-.*|ku|ku_alt|ku_f)\)$/;
const otherVariant = /\((rus?|ru_.*|rus_.*|cyrillic.*|modern-cyr|ar|geo|chr|kana|tib|tib_.*|melayu.*|pegon.*)\)$/;

/**
 * Whether a password with Latin letters can be typed with a layout. The one of the login screen is not chosen here,
 * and the password was made with that.
 */
function hasLatin(name) {
    return otherLetters.test(name) ? latinVariant.test(name) : !otherVariant.test(name);
}

/**
 * Returns the `layouts` and `options` in use, from the settings and what `computer`
 * returned. A setting that is empty leaves the computer's; "none" takes it away. When no
 * layout has Latin letters, one that does is added, for the lock screen. Several layouts
 * always have keys to switch with: Alt and Shift when nothing else is said.
 */
function inUse(values, computer) {
    let layouts = values.layouts === "" ? computer.layouts : values.layouts.split(",");
    if (!layouts.some(hasLatin))
        layouts = layouts.slice(0, most - 1).concat(computer.layouts.find(hasLatin) ?? "us");
    let options = computer.options;
    for (const [setting, family] of Object.entries(families)) {
        if (values[setting] === "")
            continue;
        options = options.filter(name => !family.test(name));
        if (values[setting] !== "none")
            options = options.concat(values[setting]);
    }
    if (layouts.length > 1 && !options.some(name => families.layoutSwitch.test(name)))
        options = options.concat("grp:alt_shift_toggle");
    return { layouts: layouts, options: options };
}

/** Returns the option in use for one of the settings layoutSwitch, capsLock and composeKey, or "none". */
function chosen(setting, options) {
    return options.find(name => families[setting].test(name)) ?? "none";
}

/** Returns the layouts in two lists as Hyprland takes them: the names, and their variants in the same order. */
function split(layouts) {
    const parts = layouts.map(name => /^([^(]*)(?:\((.*)\))?$/.exec(name));
    return { names: parts.map(part => part[1]).join(","), variants: parts.map(part => part[2] ?? "").join(",") };
}

/**
 * Returns the layouts there are, each with its `value` and `name`, sorted by name.
 * Takes the text of evdev.lst, the list of the keyboard rules.
 */
function known(text) {
    const found = [];
    let section = "";
    for (const line of text.split("\n")) {
        if (line.startsWith("!")) {
            section = line.slice(1).trim();
            continue;
        }
        const row = /^\s+(\S+)\s+(.+)$/.exec(line);
        const variant = section === "variant" && row ? /^([^:\s]+):\s*(.+)$/.exec(row[2]) : null;
        if (row && section === "layout")
            found.push({ value: row[1], name: row[2] });
        else if (variant)
            found.push({ value: `${variant[1]}(${row[1]})`, name: variant[2] });
    }
    return found.filter(item => layout.test(item.value) && item.value !== "custom")
        .sort((a, b) => a.name.localeCompare(b.name) || (a.value < b.value ? -1 : 1));
}
