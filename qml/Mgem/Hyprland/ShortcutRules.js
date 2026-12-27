// SPDX-License-Identifier: GPL-3.0-or-later
// The shortcuts: what is in shortcuts.json, what Hyprland tells of its own, and how keys are written.
// Keys have the form that Hyprland takes, "SUPER + SHIFT + E", with the modifiers in one order.
.pragma library

const modifiers = [["SUPER", 64, "Super"], ["CTRL", 4, "Ctrl"], ["ALT", 8, "Alt"], ["SHIFT", 1, "Shift"]];
const sides = { left: "left", right: "right", up: "up", down: "down",
    left_too: "H", right_too: "L", up_too: "K", down_too: "J" };
const numbers = [1, 2, 3, 4, 5, 6, 7, 8, 9].reduce((all, one) => Object.assign(all, { [one]: one }), {});

/** The usual keys, by the name of what they do, in the order of the list. hyprland/keys.lua has the same. */
const usual = Object.assign({
    terminal: "SUPER + Return", launch: "SUPER + Space", programs: "SUPER + A", files: "SUPER + F",
    control: "SUPER + C", demo: "SUPER + D",
    close: "SUPER + Q", mode: "SUPER + M", titles: "SUPER + B",
    lock: "SUPER + Escape", leave: "SUPER + SHIFT + E",
    louder: "XF86AudioRaiseVolume", quieter: "XF86AudioLowerVolume", mute: "XF86AudioMute",
    microphone: "XF86AudioMicMute", brighter: "XF86MonBrightnessUp", darker: "XF86MonBrightnessDown"
}, family("focus", "SUPER", sides), family("move", "SUPER + SHIFT", sides), family("size", "SUPER + CTRL", sides),
    family("go", "SUPER", numbers), family("send", "SUPER + SHIFT", numbers));

// Shortcuts of one kind: `last` has the key for the end of each name. Those in "too" are a second way to the same.
function family(name, held, last) {
    return Object.keys(last).reduce((all, end) => Object.assign(all, { [`${name}_${end}`]: `${held} + ${last[end]}` }), {});
}

/** Returns keys in their one form, an empty text for none, or null for what cannot be keys. */
function canonical(text) {
    if (typeof text !== "string")
        return null;
    if (text.trim() === "")
        return "";
    const parts = text.split("+").map(part => part.trim()), key = parts.pop(), held = parts.map(part => part.toUpperCase());
    if (!/^([A-Za-z0-9_]{1,40}|code:[0-9]{1,3})$/.test(key) || held.some(one => !modifiers.some(([name]) => name === one)))
        return null;
    return modifiers.map(([name]) => name).filter(name => held.includes(name)).concat(key.length === 1 ? key.toUpperCase() : key).join(" + ");
}

// The digits are told by their place when Shift is held.
function comparable(keys) {
    return keys.toLowerCase().replace(/code:1([0-9])$/, (_, digit) => (Number(digit) + 1) % 10);
}

/** Whether two shortcuts are the same keys. */
function same(one, other) {
    return one !== "" && comparable(one) === comparable(other);
}

const plainNames = {
    return: "Return", space: "Space", escape: "Escape", left: "Left", right: "Right", up: "Up", down: "Down",
    prior: "Page Up", next: "Page Down", backspace: "Backspace", kp_enter: "Keypad Enter", print: "Print",
    comma: ",", period: ".", minus: "-", equal: "=", plus: "+", slash: "/", backslash: "\\", semicolon: ";",
    apostrophe: "'", grave: "`", bracketleft: "[", bracketright: "]", less: "<", numbersign: "#",
    xf86audioraisevolume: "Volume up", xf86audiolowervolume: "Volume down", xf86audiomute: "Mute",
    xf86audiomicmute: "Microphone", xf86monbrightnessup: "Brightness up", xf86monbrightnessdown: "Brightness down",
    xf86poweroff: "Power", "mouse:272": "left button", "mouse:273": "right button", "mouse:274": "middle button"
};

function has(object, name) {
    return Object.prototype.hasOwnProperty.call(object, name);
}

/** Returns keys as they are shown to people: "Super+Shift+E". */
function spoken(keys) {
    if (keys === "")
        return "";
    const parts = keys.split(" + "), key = comparable(parts.pop());
    const name = has(plainNames, key) ? plainNames[key] : key.replace(/^xf86/, "").replace(/^code:/, "Key ");
    return parts.map(part => modifiers.find(([held]) => held === part)?.[2] ?? part)
        .concat(name.charAt(0).toUpperCase() + name.slice(1)).join("+");
}

/**
 * Returns what a shortcuts.json says: `keys`, those that are not the usual ones, by name, `own`, a list with
 * `keys` and `command`, and `broken`, whether it cannot be read. What is wrong in it does nothing, but stays in
 * the file: `odd` has it. Usual keys that the file gives to something else are not those of the usual shortcut.
 */
function read(text) {
    let found = {};
    try {
        found = text.trim() === "" ? {} : JSON.parse(text);
    } catch (error) {
        found = null;
    }
    const broken = !found || typeof found !== "object" || Array.isArray(found), keys = {};
    for (const name of Object.keys(usual)) {
        const wanted = canonical(found?.keys?.[name]);
        if (wanted !== null && wanted !== usual[name])
            keys[name] = wanted;
    }
    const fits = one => canonical(one?.keys) !== null && isCommand(one.command);
    const given = Array.isArray(found?.own) ? found.own : [], oddKeys = {};
    // Keys that were given to something before MGEM had a use for them stay with that.
    const taken = Object.values(keys).concat(given.filter(fits).map(one => canonical(one.keys)));
    for (const name of Object.keys(usual))
        if (canonical(found?.keys?.[name]) === null && taken.some(one => same(one, usual[name])))
            keys[name] = "";
    for (const name of Object.keys(found?.keys ?? {}))
        if (!has(usual, name) || canonical(found.keys[name]) === null)
            oddKeys[name] = found.keys[name];
    return { keys: keys, own: given.filter(fits).map(one => ({ keys: canonical(one.keys), command: one.command })),
        odd: { file: broken ? {} : found, keys: oddKeys, own: given.filter(one => !fits(one)) }, broken: broken };
}

/** Whether this can be the command of a shortcut: one line of text. */
function isCommand(text) {
    return typeof text === "string" && /^[^\x00-\x1f\x7f]{1,2000}$/.test(text) && text.trim() !== "";
}

/** Returns the text of a shortcuts.json with this in it, as `read` returns it. */
function written(saved) {
    return JSON.stringify(Object.assign({}, saved.odd.file, { keys: Object.assign({}, saved.odd.keys, saved.keys),
        own: saved.own.concat(saved.odd.own) }), null, 4) + "\n";
}

/** Returns a Lua file for hyprland/keys.lua. Takes what `read` returns. */
function lua(saved) {
    const quoted = text => `"${text.replace(/[\\"]/g, "\\$&")}"`;
    const keys = Object.keys(usual).map(name => `        ${name} = ${quoted(saved.keys[name] ?? usual[name])},\n`);
    const own = saved.own.map(one => `        { keys = ${quoted(one.keys)}, command = ${quoted(one.command)} },\n`);
    return "-- Made by MGEM from ~/.config/mgem/shortcuts.json. Changes made here are lost.\nreturn {\n"
        + `    keys = {\n${keys.join("")}    },\n    own = {\n${own.join("")}    },\n}\n`;
}

/**
 * Returns all shortcuts, from what `read` returned and from what `hyprctl -j binds` printed. Each has a `value` to
 * tell it by, its `keys`, and its `kind`: "mgem", with a `name`, and `changed` when it has not its usual keys;
 * "own", with its `command`; "fixed", with a `name`; or "file" for one that a config file of one's own has, with
 * what is `said` there about it.
 */
function all(saved, binds) {
    let told = [];
    try {
        told = JSON.parse(binds);
    } catch (error) {
        // Outside a session there are none.
    }
    const list = Object.keys(usual).map(name => ({ value: name, kind: "mgem", name: name, keys: saved.keys[name] ?? usual[name],
        changed: name in saved.keys }));
    saved.own.forEach((one, place) => list.push({ value: "own:" + place, kind: "own", keys: one.keys, command: one.command }));
    told.forEach((bind, place) => {
        const name = /^mgem: (.*)$/.exec(bind.description)?.[1];
        // Those of a submap work only in it.
        if (has(usual, name) || name === "own" || bind.submap)
            return;
        const key = bind.key || (bind.keycode ? "code:" + bind.keycode : "");
        const keys = modifiers.filter(([, bit]) => bind.modmask & bit).map(([held]) => held).concat(key).join(" + ");
        list.push(name ? { value: "fixed:" + name, kind: "fixed", name: name, keys: keys }
            : { value: "file:" + place, kind: "file", keys: keys, said: bind.description });
    });
    return list;
}

/**
 * Returns the one of `list`, as `all` returns it, that has these keys, or null. That with the value `except` does
 * not count. One that cannot be changed comes before the others.
 */
function holder(list, keys, except) {
    const found = list.filter(one => one.value !== except && same(one.keys, keys));
    return found.find(one => one.kind === "fixed" || one.kind === "file") ?? found[0] ?? null;
}

/**
 * Returns what `read` returned with other keys for the shortcut `value`. Those of MGEM and one's own that had these
 * keys have none then.
 */
function assigned(saved, value, keys) {
    const current = all(saved, "[]"), next = Object.assign({}, saved,
        { keys: Object.assign({}, saved.keys), own: saved.own.map(one => Object.assign({}, one)) });
    for (const one of current) {
        const wanted = one.value === value ? keys : same(one.keys, keys) ? "" : one.keys;
        if (one.kind === "own")
            next.own[Number(one.value.slice(4))].keys = wanted;
        else if (wanted === usual[one.name])
            delete next.keys[one.name];
        else
            next.keys[one.name] = wanted;
    }
    return next;
}

/** Returns what `read` returned with a shortcut for a `command`, which gets the `keys`. */
function added(saved, command, keys) {
    const next = Object.assign({}, saved, { own: saved.own.concat({ keys: "", command: command }) });
    return assigned(next, "own:" + saved.own.length, keys);
}

/** Returns what `read` returned without one of one's own. */
function removed(saved, value) {
    return Object.assign({}, saved, { own: saved.own.filter((_, place) => "own:" + place !== value) });
}

// Names for the keys that Qt tells by a number of its own.
const named = {
    0x01000000: "Escape", 0x01000001: "Tab", 0x01000002: "Tab", 0x01000003: "BackSpace", 0x01000004: "Return",
    0x01000005: "KP_Enter", 0x01000006: "Insert", 0x01000007: "Delete", 0x01000008: "Pause", 0x01000009: "Print",
    0x01000010: "Home", 0x01000011: "End", 0x01000012: "left", 0x01000013: "up", 0x01000014: "right", 0x01000015: "down",
    0x01000016: "Prior", 0x01000017: "Next", 0x01000055: "Menu", 0x20: "Space",
    0x01000070: "XF86AudioLowerVolume", 0x01000071: "XF86AudioMute", 0x01000072: "XF86AudioRaiseVolume",
    0x01000080: "XF86AudioPlay", 0x01000081: "XF86AudioStop", 0x01000082: "XF86AudioPrev", 0x01000083: "XF86AudioNext",
    0x01000113: "XF86AudioMicMute", 0x010000b2: "XF86MonBrightnessUp", 0x010000b3: "XF86MonBrightnessDown",
    0x010000b7: "XF86PowerOff"
};
const signs = { ",": "comma", ".": "period", "-": "minus", "=": "equal", "+": "plus", "/": "slash", "\\": "backslash",
    ";": "semicolon", "'": "apostrophe", "`": "grave", "[": "bracketleft", "]": "bracketright", "<": "less", "#": "numbersign" };

/**
 * Returns the keys that were pressed, from Qt's `key` and `held` modifiers and the `place` of the key on the
 * keyboard. It is an empty text as long as only modifiers are down, and null for a key that has no name.
 */
function pressed(key, held, place) {
    // Shift, Ctrl, Meta, Alt, the locks, AltGr and Super.
    if (key >= 0x01000020 && key <= 0x01000026 || key === 0x01000053 || key === 0x01000054 || key === 0x01001103)
        return "";
    const shift = (held & 0x02000000) !== 0, keypad = (held & 0x20000000) !== 0, letter = key > 0x20 && key < 0x7f ? String.fromCharCode(key) : "";
    // Without Num Lock the keypad has other names for its arrows, so its keys are told by their place.
    let name = keypad && key !== 0x01000005 ? undefined : named[key];
    if (key >= 0x01000030 && key <= 0x01000052)
        name = "F" + (key - 0x01000030 + 1);
    else if (/[A-Z]/.test(letter) || /[0-9]/.test(letter) && !shift && !keypad)
        name = letter;
    else if (!name && !shift && !keypad)
        name = signs[letter];
    // With Shift the sign is another one, and other alphabets have no names here.
    if (!name && place > 8 && place < 1000)
        name = "code:" + place;
    if (!name)
        return null;
    const down = [[0x10000000, "SUPER"], [0x04000000, "CTRL"], [0x08000000, "ALT"], [0x02000000, "SHIFT"]];
    return down.filter(([bit]) => held & bit).map(([, modifier]) => modifier).concat(name).join(" + ");
}

/** Whether these keys are needed for typing and for moving about, so that no shortcut can have them. */
function isTyping(keys) {
    return !/^(SUPER|CTRL|ALT) /.test(keys) && !/^(SHIFT \+ )?(F[0-9]+|XF86.*|Print|Pause|Menu)$/.test(keys);
}

/** Whether these keys are among those that programs have for themselves. */
function isOfPrograms(keys) {
    return !/^SUPER /.test(keys) && !/XF86|Print|Pause/.test(keys);
}
