// SPDX-License-Identifier: GPL-3.0-or-later
// The shortcuts: what is in shortcuts.json, what Hyprland tells of its own, and how keys are written.
// Keys have the form that Hyprland takes, "SUPER + SHIFT + E", with the modifiers in one order. One tap of Super alone
// is "SUPER", which hyprland/tap.lua sees to.
.pragma library
.import "Config.js" as Config

const modifiers = [["SUPER", 64, "Super"], ["CTRL", 4, "Ctrl"], ["ALT", 8, "Alt"], ["SHIFT", 1, "Shift"]];
// Each side has its arrow and the letter that vi has for it.
const sides = { left: ["left", "H"], right: ["right", "L"], up: ["up", "K"], down: ["down", "J"] };
const numbers = [1, 2, 3, 4, 5, 6, 7, 8, 9].reduce((all, one) => Object.assign(all, { [one]: [one] }), {});
// The names that had their second key under a name of its own, ending in "_too", in files of before.
const older = /^(focus|move|size)_(left|right|up|down)$/;
// Those that hyprland/keys.lua binds besides, whose keys stay as they are.
const fixedNames = ["power", "drag", "stretch", "usual"];

/** One tap of Super alone, among the keys of a shortcut. */
const tap = "SUPER";
/** How long Super can be held for that, in milliseconds. hyprland/tap.lua has the same. */
const tapTime = 400;

/** How many keys one shortcut can be given. */
const limit = 6;

/**
 * The usual keys, a list for the name of each thing to do, in the order of the list. hyprland/keys.lua has the
 * same.
 */
const usual = Object.assign(single({
    terminal: "SUPER + Return", launch: "SUPER + Space", programs: "SUPER + A", files: "SUPER + F",
    control: "SUPER + C", notices: "",
    menus: "SUPER + X",
    close: "SUPER + Q", mode: "SUPER + M", titles: "SUPER + B", share: "SUPER + W",
    dark: "SUPER + D", float: "SUPER + G", window_size: "",
    whole_screen: ["SUPER + Z", "SUPER + F11"], in_window: ["SUPER + SHIFT + Z", "SUPER + SHIFT + F11"],
    window_next: "SUPER + Tab", window_previous: "SUPER + SHIFT + Tab",
    window_hide: "SUPER + N", window_show_hidden: "SUPER + SHIFT + N",
    page_down: "SUPER + V", page_up: "SUPER + SHIFT + V",
    stack: "SUPER + S", stack_previous: "ALT + H", stack_next: "ALT + L",
    picture_part: "Print", picture_window: "SHIFT + Print", picture_screen: "SUPER + Print", pick_colour: "",
    record_part: "", record_window: "", record_screen: "",
    lock: "SUPER + Escape", leave: "SUPER + SHIFT + E", suspend: "", restart: "", shut_down: "",
    louder: "XF86AudioRaiseVolume", quieter: "XF86AudioLowerVolume", mute: "XF86AudioMute",
    microphone: "XF86AudioMicMute", brighter: "XF86MonBrightnessUp", darker: "XF86MonBrightnessDown"
}), family("record", "SUPER + SHIFT", { part: ["Print", "P"] }), family("focus", "SUPER", sides),
    family("move", "SUPER + SHIFT", sides), family("stack", "SUPER + ALT", sides),
    family("size", "SUPER + CTRL", sides), family("go", "SUPER", numbers),
    family("send", "SUPER + SHIFT", numbers));

function single(keys) {
    return Object.keys(keys).reduce((all, name) =>
        Object.assign(all, { [name]: keys[name] === "" ? [] : [].concat(keys[name]) }), {});
}

// Shortcuts of one kind: `last` has the keys for the end of each name.
function family(name, held, last) {
    return Object.keys(last).reduce((all, end) =>
        Object.assign(all, { [`${name}_${end}`]: last[end].map(key => `${held} + ${key}`) }), {});
}

/** Returns keys in their one form, an empty text for none, or null for what cannot be keys. */
function canonical(text) {
    if (typeof text !== "string")
        return null;
    if (text.trim() === "")
        return "";
    const parts = text.split("+").map(part => part.trim()), key = parts.pop(), held = parts.map(part => part.toUpperCase());
    // Either side, also as Hyprland's own config has it: "SUPER + Super_L".
    if (/^super(_[lr])?$/i.test(key) && held.every(one => one === "SUPER"))
        return tap;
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
    super: "Super alone",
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

// Qt's engine has no flat or flatMap.
function joined(lists) {
    return [].concat.apply([], lists);
}

// The keys, without those that are none or are there already.
function unique(keys) {
    return keys.filter((one, place) => one !== "" && keys.findIndex(other => same(one, other)) === place);
}

function differs(one, other) {
    return one.length !== other.length || one.some((keys, place) => !same(keys, other[place]));
}

// What a file has as the keys of one thing, a list or, from before there were lists, a text for one. Returns
// null when nothing in it can be used.
function listed(value) {
    const found = (Array.isArray(value) ? value : [value]).map(canonical).filter(keys => keys !== null);
    return found.length > 0 || Array.isArray(value) && value.length === 0 ? unique(found) : null;
}

// What is wrong in a list, to be written back.
function unread(value) {
    return Array.isArray(value) ? value.filter(one => canonical(one) === null) : [];
}

/**
 * Returns what a shortcuts.json says: `keys`, a list for each name whose keys are not the usual ones, `own`, a
 * list with `keys`, a list, and `command`, and `broken`, whether it cannot be read. What is wrong in it does
 * nothing, but stays in the file: `odd` has it, and each of `own` its own. Usual keys that the file gives to
 * something else are not those of the usual shortcut.
 */
function read(text) {
    let found = {};
    try {
        found = text.trim() === "" ? {} : JSON.parse(text);
    } catch (error) {
        found = null;
    }
    const broken = !found || typeof found !== "object" || Array.isArray(found), file = found?.keys ?? {};
    const given = Array.isArray(found?.own) ? found.own : [];
    const fits = one => isCommand(one?.command) && listed(one.keys) !== null;
    const own = given.filter(fits).map(one => Object.assign({ keys: listed(one.keys), command: one.command },
        unread(one.keys).length > 0 ? { odd: unread(one.keys) } : {}));
    const keys = {}, oddKeys = {}, oddItems = {}, parts = {};
    // The second name of a shortcut that had one is a text.
    const second = name => typeof file[name + "_too"] === "string" ? listed(file[name + "_too"]) : null;
    // For each name what the file says, or null, each with the usual keys that it then has.
    for (const name of Object.keys(usual)) {
        const first = listed(file[name]), other = older.test(name) ? second(name) : null;
        parts[name] = [[first, usual[name]]];
        // A list is all that a line has, unless a second name is beside it.
        if (older.test(name) && (!Array.isArray(file[name]) || first === null || other !== null))
            parts[name] = [[first, usual[name].slice(0, 1)], [other, usual[name].slice(1)]];
        if (first !== null && unread(file[name]).length > 0)
            oddItems[name] = unread(file[name]);
    }
    // Keys that were given to something before MGEM had a use for them stay with that.
    const taken = joined(joined(Object.values(parts)).map(([said]) => said ?? []).concat(own.map(one => one.keys)));
    for (const name of Object.keys(usual)) {
        const all = unique(joined(parts[name].map(([said, otherwise]) =>
            said ?? otherwise.filter(one => !taken.some(other => same(one, other))))));
        if (differs(all, usual[name]))
            keys[name] = all;
    }
    for (const entry of Object.keys(file)) {
        const name = entry.replace(/_too$/, "");
        const read = name !== entry && older.test(name) ? second(name) : has(usual, entry) ? listed(file[entry]) : null;
        if (read === null)
            oddKeys[entry] = file[entry];
    }
    const odd = { file: broken ? {} : found, keys: oddKeys, items: oddItems, own: given.filter(one => !fits(one)) };
    return { keys: keys, own: own, odd: odd, broken: broken };
}

/** Whether this can be the command of a shortcut: one line of text. */
function isCommand(text) {
    return typeof text === "string" && /^[^\x00-\x1f\x7f]{1,2000}$/.test(text) && text.trim() !== "";
}

// The list for the file, with what was wrong in it. An empty text says that there are no keys.
function filed(keys, odd) {
    return odd?.length ? (keys.length > 0 ? keys : [""]).concat(odd) : keys;
}

/** Returns the text of a shortcuts.json with this in it, as `read` returns it. */
function written(saved) {
    const keys = Object.assign({}, saved.odd.keys);
    for (const name of Object.keys(usual))
        if (name in saved.keys || name in saved.odd.items)
            keys[name] = filed(saved.keys[name] ?? usual[name], saved.odd.items[name]);
    const own = saved.own.map(one => ({ keys: filed(one.keys, one.odd), command: one.command }));
    const file = Object.assign({}, saved.odd.file, { keys: keys, own: own.concat(saved.odd.own) });
    return JSON.stringify(file, null, 4) + "\n";
}

/**
 * Returns a Lua file for hyprland/keys.lua. Takes what `read` returns. `lists` has all keys of each name. A
 * keys.lua from before there were lists, which a session can still have, reads `keys`: a text for each name,
 * and one ending in "_too" for the second key of some.
 */
function lua(saved) {
    const names = Object.keys(usual), of = name => saved.keys[name] ?? usual[name];
    const line = (name, one) => `        ${name} = ${Config.quoted(one ?? "")},\n`;
    const second = name => older.test(name) ? line(name + "_too", of(name)[1]) : "";
    const keys = names.map(name => line(name, of(name)[0]) + second(name));
    const lists = names.map(name => `        ${name} = { ${of(name).map(one => Config.quoted(one)).join(", ")} },\n`);
    const own = joined(saved.own.map(one => one.keys.map(bound =>
        `        { keys = ${Config.quoted(bound)}, command = ${Config.quoted(one.command)} },\n`)));
    return "-- Made by MGEM from ~/.config/mgem/shortcuts.json. Changes made here are lost.\nreturn {\n"
        + `    keys = {\n${keys.join("")}    },\n    lists = {\n${lists.join("")}    },\n`
        + `    own = {\n${own.join("")}    },\n}\n`;
}

/**
 * Returns all shortcuts, from what `read` returned and from what `hyprctl -j binds` printed. Each has a `value` to
 * tell it by, its `keys`, a list, and its `kind`: "mgem", with a `name`, and `changed` when it has not its usual
 * keys; "own", with its `command`; "fixed", with a `name`; or "file" for one that a config file of one's own has,
 * with what is `said` there about it.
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
        // Those of a submap work only in it. Others of ours are listed already, or MGEM had them before and a
        // session still has them.
        if (name !== undefined && !fixedNames.includes(name) || bind.submap)
            return;
        const key = bind.key || (bind.keycode ? "code:" + bind.keycode : "");
        const said = modifiers.filter(([, bit]) => bind.modmask & bit).map(([held]) => held).concat(key).join(" + ");
        const keys = [canonical(said) === tap ? tap : said];
        list.push(name ? { value: "fixed:" + name, kind: "fixed", name: name, keys: keys }
            : { value: "file:" + place, kind: "file", keys: keys, said: bind.description });
    });
    return list;
}

/** Whether a shortcut of `all` is one whose keys cannot be changed. */
function isFixed(one) {
    return one.kind === "fixed" || one.kind === "file";
}

/**
 * Returns the one of `list`, as `all` returns it, that has these keys among its own, or null. That with the value
 * `except` does not count. One that cannot be changed comes before the others.
 */
function holder(list, keys, except) {
    const found = list.filter(one => one.value !== except && one.keys.some(other => same(other, keys)));
    return found.find(isFixed) ?? found[0] ?? null;
}

/**
 * Returns what `read` returned with the list `keys` for the shortcut `value`. Keys that it did not have before go
 * from those of MGEM and one's own that had them; their other keys stay.
 */
function assigned(saved, value, keys) {
    const current = all(saved, "[]"), before = current.find(one => one.value === value)?.keys ?? [];
    const wanted = unique(keys), fresh = wanted.filter(one => !before.some(other => same(one, other)));
    const next = Object.assign({}, saved,
        { keys: Object.assign({}, saved.keys), own: saved.own.map(one => Object.assign({}, one)) });
    for (const one of current) {
        const left = one.value === value ? wanted : one.keys.filter(had => !fresh.some(other => same(had, other)));
        if (one.kind === "own")
            next.own[Number(one.value.slice(4))].keys = left;
        else if (differs(left, usual[one.name]))
            next.keys[one.name] = left;
        else
            delete next.keys[one.name];
    }
    return next;
}

/**
 * Returns what becomes of the shortcuts when those of MGEM with the `names` get their usual keys again: `saved`,
 * in the form that `read` returns; `lost`, the `keys` that go from a shortcut that is not among the names, with
 * that shortcut as `from`; and `kept`, the usual keys that stay with one that cannot be changed, in the same
 * form. `list` is what `all` returns.
 */
function restored(saved, list, names) {
    const lost = [], kept = [];
    let next = saved;
    for (const name of names) {
        const free = usual[name].filter(keys => {
            const other = holder(list, keys, name), stays = other !== null && isFixed(other);
            if (stays)
                kept.push({ keys: keys, from: other });
            else
                list.filter(one => !names.includes(one.value) && one.keys.some(had => same(had, keys)))
                    .forEach(one => lost.push({ keys: keys, from: one }));
            return !stays;
        });
        next = assigned(next, name, free);
    }
    return { saved: next, lost: lost, kept: kept };
}

/** Returns what `read` returned with a shortcut for a `command`, which gets the `keys`. */
function added(saved, command, keys) {
    const next = Object.assign({}, saved, { own: saved.own.concat({ keys: [], command: command }) });
    return assigned(next, "own:" + saved.own.length, [keys]);
}

/** Returns what `read` returned without one of one's own. */
function removed(saved, value) {
    return Object.assign({}, saved, { own: saved.own.filter((_, place) => "own:" + place !== value) });
}

/** Returns the keys of the shortcuts of one's own for a `command`. */
function keysOf(saved, command) {
    return joined(saved.own.filter(one => one.command === command).map(one => one.keys));
}

/**
 * Returns what `read` returned with the shortcuts for one command doing another, or without them when that is empty.
 * Returns null when there are none.
 */
function recommanded(saved, command, next) {
    if (!saved.own.some(one => one.command === command))
        return null;
    const own = saved.own.filter(one => next !== "" || one.command !== command);
    return Object.assign({}, saved, {
        own: own.map(one => one.command === command ? Object.assign({}, one, { command: next }) : one)
    });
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

/** Whether Qt's `key`, pressed with the `held` modifiers, is Super with no other modifier: a tap can begin with it. */
function isSuperAlone(key, held) {
    return (key === 0x01000053 || key === 0x01000054 || key === 0x01000022) && (held & 0x0e000000) === 0;
}

/** Whether these keys are needed for typing and for moving about, so that no shortcut can have them. */
function isTyping(keys) {
    return keys !== tap && !/^(SUPER|CTRL|ALT) /.test(keys)
        && !/^(SHIFT \+ )?(F[0-9]+|XF86.*|Print|Pause|Menu)$/.test(keys);
}

/** Whether these keys are among those that programs have for themselves. */
function isOfPrograms(keys) {
    return keys !== tap && !/^SUPER /.test(keys) && !/XF86|Print|Pause/.test(keys);
}
