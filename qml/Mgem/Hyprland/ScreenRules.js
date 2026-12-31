// SPDX-License-Identifier: GPL-3.0-or-later
// The screens: what is connected, what is wanted of each, and the lines that tell
// Hyprland. What is wanted of a screen is `on`, its `mode`, such as "1920x1080@60.00" or
// "preferred", its `scale`, how far it is `turn`ed, in quarters, and its place, `x` and `y`,
// or null where Hyprland is to choose. `main` is there and true for the one that has the desktop icons. `vrr` is
// there for a variable refresh rate, "full" for full screen or "always". `battery` is there for the computer's own
// panel where it has a lower rate on battery, in Hz; `mode` is then what it has on mains.
.pragma library

const nameForm = /^[A-Za-z0-9_.-]{1,64}$/;
const modeForm = /^(preferred|\d{2,5}x\d{2,5}(@\d{1,3}(\.\d{1,3})?)?)$/;
// What Hyprland calls the two kinds of variable refresh rate.
const varying = { always: 1, full: 2 };
// The connectors of the panel that is built into a computer.
const builtIn = /^(eDP|LVDS|DSI)-/;

function isBetween(value, from, to) {
    return typeof value === "number" && value >= from && value <= to;
}

/** Returns the connected screens in the answer to "hyprctl monitors all -j", with what is wanted of them now. */
function connected(answer, saved) {
    let found;
    try {
        found = JSON.parse(answer);
    } catch (error) {
        return [];
    }
    if (!Array.isArray(found))
        return [];
    return found.filter(screen => nameForm.test(screen?.name ?? "") && screen.name !== "FALLBACK").map(screen => ({
        name: screen.name,
        title: [screen.make, screen.model].filter(part => part).join(" ") || screen.name,
        width: screen.width, height: screen.height,
        modes: [...new Set((screen.availableModes ?? []).map(mode => String(mode).replace(/Hz$/, "")))]
            .filter(mode => modeForm.test(mode)),
        canVary: screen.hardwareDetails?.vrrCapable === true,
        internal: builtIn.test(screen.name),
        wanted: {
            on: !screen.disabled, mode: saved?.[screen.name]?.mode ?? "preferred",
            scale: screen.scale > 0 ? screen.scale : 1, turn: (screen.transform ?? 0) % 4,
            x: screen.disabled ? null : screen.x, y: screen.disabled ? null : screen.y,
            main: saved?.[screen.name]?.main === true,
            vrr: saved?.[screen.name]?.vrr ?? "off", battery: saved?.[screen.name]?.battery ?? 0
        }
    }));
}

/**
 * Returns what is wanted of each screen, by its name, from the text of the file with it.
 * Returns null when something in it is wrong; nothing is guessed at for a screen.
 */
function checked(text) {
    let found;
    try {
        found = JSON.parse(text || "{}");
    } catch (error) {
        return null;
    }
    if (typeof found !== "object" || found === null || Array.isArray(found))
        return null;
    const values = {};
    for (const [name, screen] of Object.entries(found)) {
        const isPlace = value => value === null || (Number.isInteger(value) && isBetween(value, -100000, 100000));
        if (!nameForm.test(name) || typeof screen?.on !== "boolean" || !modeForm.test(screen.mode)
                || !isBetween(screen.scale, 0.5, 4) || ![0, 1, 2, 3].includes(screen.turn)
                || !isPlace(screen.x) || !isPlace(screen.y) || !["boolean", "undefined"].includes(typeof screen.main)
                || ![undefined, "off", "full", "always"].includes(screen.vrr)
                || !(screen.battery === undefined || isBetween(screen.battery, 0, 1000)))
            return null;
        values[name] = {
            on: screen.on, mode: screen.mode, scale: screen.scale, turn: screen.turn, x: screen.x, y: screen.y
        };
        if (screen.main)
            values[name].main = true;
        if (screen.vrr in varying)
            values[name].vrr = screen.vrr;
        if (screen.battery > 0)
            values[name].battery = screen.battery;
    }
    return values;
}

/** Returns what is wanted of the screens after `changes`. A main screen in them is the only one from then on. */
function merged(saved, changes) {
    const all = {}, isChosen = Object.values(changes).some(screen => screen.main);
    for (const [name, screen] of Object.entries(Object.assign({}, saved, changes))) {
        all[name] = Object.assign({}, screen);
        if (isChosen && !changes[name]?.main)
            delete all[name].main;
    }
    return all;
}

/**
 * Returns the name of the main screen among those in use, `names`, or "" when there is none. Without the
 * one that was chosen it is the first.
 */
function mainOf(names, values) {
    return names.find(name => values?.[name]?.main) ?? names[0] ?? "";
}

/** Whether at least one of the connected screens, given by name, stays on. */
function leavesOne(values, names) {
    return names.some(name => values[name]?.on !== false);
}

/** Returns a Lua file with what is wanted, for hyprland/mgem.lua. */
function lua(values) {
    const rows = Object.entries(values).map(([name, screen]) =>
        `    { output = "${name}", mode = "${screen.mode}", scale = ${screen.scale}, transform = ${screen.turn}, `
            + `position = "${screen.x === null || screen.y === null ? "auto" : screen.x + "x" + screen.y}", `
            + `disabled = ${!screen.on}` + (screen.vrr in varying ? `, vrr = ${varying[screen.vrr]}` : "") + " },\n");
    return "-- Made by MGEM from screens.json. Changes made here are lost.\nreturn {\n" + rows.join("") + "}\n";
}

/** Returns a mode as it is shown, such as "1920 x 1080, 60 Hz". */
function modeName(mode) {
    const part = /^(\d+)x(\d+)(?:@([\d.]+))?$/.exec(mode);
    return part ? `${part[1]} x ${part[2]}` + (part[3] ? `, ${Math.round(Number(part[3]) * 100) / 100} Hz` : "") : "";
}

function pixelsOf(screen, wanted) {
    const part = /^(\d+)x(\d+)/.exec(wanted.mode);
    return part ? { width: Number(part[1]), height: Number(part[2]) } : { width: screen.width, height: screen.height };
}

function rateOf(mode) {
    return Number(/@([\d.]+)$/.exec(mode)?.[1] ?? NaN);
}

// The modes of the screen at the resolution that is wanted of it.
function modesAt(screen, wanted) {
    const { width, height } = pixelsOf(screen, wanted);
    return screen.modes.filter(mode => mode.startsWith(`${width}x${height}@`));
}

/**
 * Returns the refresh rates that the computer's own panel can go down to on battery, highest first: those it has
 * at the wanted resolution that are at least 1 Hz below the wanted one, or below its highest where none is
 * wanted. Other screens have none.
 */
function batteryRates(screen, wanted) {
    if (!screen.internal)
        return [];
    const rates = modesAt(screen, wanted).map(rateOf);
    const mains = rateOf(wanted.mode) || Math.max(...rates);
    return [...new Set(rates)].filter(rate => rate <= mains - 1).sort((a, b) => b - a);
}

/**
 * Returns what the screens are to be set to now. On battery the computer's own panel has its lower rate, when
 * one is wanted and it has that one at its resolution; all else stays as it is wanted. `screens` are the
 * connected ones.
 */
function onPower(values, screens, unplugged) {
    const all = Object.assign({}, values);
    for (const screen of unplugged ? screens : []) {
        const wanted = values[screen.name];
        if (wanted?.on && batteryRates(screen, wanted).includes(wanted.battery))
            all[screen.name] = Object.assign({}, wanted,
                { mode: modesAt(screen, wanted).find(mode => rateOf(mode) === wanted.battery) });
    }
    return all;
}

/**
 * Returns the scales to choose from, close to 100, 125, 150, 175 and 200 percent. At each
 * of them the screen is a whole number of units wide and high, as Hyprland asks.
 */
function scalesFor(screen, wanted) {
    const { width, height } = pixelsOf(screen, wanted), found = [];
    const fits = part => width * 120 % part === 0 && height * 120 % part === 0;
    for (const target of [120, 150, 180, 210, 240]) {
        if (height * 120 / target < 480 && target > 120)
            continue;
        for (let away = 0; away <= 12; away++) {
            const part = [target - away, target + away].find(fits);
            if (part !== undefined) {
                if (!found.includes(part / 120))
                    found.push(part / 120);
                break;
            }
        }
    }
    return found;
}

/** Returns the size of a screen on the desktop, after its scale and turn. */
function sizeOf(screen, wanted) {
    const { width, height } = pixelsOf(screen, wanted), isTurned = wanted.turn % 2 === 1;
    return {
        width: Math.round((isTurned ? height : width) / wanted.scale),
        height: Math.round((isTurned ? width : height) / wanted.scale)
    };
}

/**
 * Returns the screens with the one at `index` moved to `x` and `y`, or to an edge of
 * another screen that is closer than `reach`. The top left of them all is then 0, 0.
 */
function placed(screens, index, x, y, reach) {
    const sizes = screens.map(screen => sizeOf(screen, screen.wanted)), own = sizes[index];
    let best = { x: x, y: y }, away = { x: reach, y: reach };
    const consider = (axis, value, wish) => {
        if (Math.abs(value - wish) < away[axis]) {
            away[axis] = Math.abs(value - wish);
            best[axis] = value;
        }
    };
    screens.forEach((other, at) => {
        if (at === index || !other.wanted.on || other.wanted.x === null)
            return;
        const { x: left, y: top } = other.wanted, { width, height } = sizes[at];
        for (const value of [left + width, left - own.width, left, left + width - own.width])
            consider("x", value, x);
        for (const value of [top, top + height, top - own.height, top + height - own.height])
            consider("y", value, y);
    });
    const moved = screens.map((screen, at) => Object.assign({}, screen, { wanted: Object.assign({}, screen.wanted,
        at === index ? { x: Math.round(best.x), y: Math.round(best.y) } : {}) }));
    const on = moved.filter(screen => screen.wanted.on && screen.wanted.x !== null).map(screen => screen.wanted);
    const left = Math.min(...on.map(wanted => wanted.x)), top = Math.min(...on.map(wanted => wanted.y));
    for (const wanted of on) {
        wanted.x -= left;
        wanted.y -= top;
    }
    return moved;
}
