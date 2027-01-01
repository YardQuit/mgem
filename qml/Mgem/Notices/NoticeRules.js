// SPDX-License-Identifier: GPL-3.0-or-later
// The notices of programs: what mgem-keep-notices tells of them and has in its file, which of them are on the screen,
// and how the window lists them. What they say comes from any program, so it is checked here too.
.pragma library

/** How many are on the screen at once, of all programs and of one. */
const mostShown = 4, mostOfOne = 2;
/** What the window can ask for through mgem-shell. */
const wishes = ["act", "read", "readAll", "delete"];
/** The action that a click on the notice stands for. */
const defaultKey = "default";

const iconName = /^[A-Za-z0-9][A-Za-z0-9._+@ -]{0,199}$/;
const pictureName = /^[0-9a-f]{64}-[0-9]{1,6}x[0-9]{1,6}\.png$/;

function objectIn(text) {
    try {
        const found = JSON.parse(text);
        return found && typeof found === "object" && !Array.isArray(found) ? found : null;
    } catch (error) {
        return null;
    }
}

function text(value, most) {
    return typeof value === "string" ? value.slice(0, most) : "";
}

function matching(value, form) {
    return typeof value === "string" && form.test(value) ? value : "";
}

function isNumber(value) {
    return Number.isInteger(value) && value >= 0 && value <= 0xffffffff;
}

/**
 * Returns a notice with nothing in it but what is right, or null. It has its `id` and `rev`, which tell it from
 * another and from what the program puts in its place, its `time`, a Date, the `app` in whose sandbox the program
 * runs or an empty text, the `name` that the program gives itself, `title`, `text`, whether it is `critical` and
 * `unread`, for how many seconds it is on the screen as `wait`, 0 for as long as it takes, its `icon` by name, its
 * `picture`, whether that is only the one of the icon as `themed`, and its `actions`, each with `key` and `text`.
 */
function notice(given) {
    if (!given || typeof given !== "object" || !isNumber(given.id) || given.id === 0 || !isNumber(given.rev)
        || !Number.isFinite(given.time) || Math.abs(given.time) > 8e15)
        return null;
    return {
        id: given.id, rev: given.rev, time: new Date(given.time),
        app: text(given.app, 100), name: text(given.name, 100),
        title: text(given.title, 400), text: text(given.text, 8000),
        critical: given.critical === true, unread: given.unread === true,
        wait: Number.isFinite(given.wait) ? Math.max(0, Math.min(30, given.wait)) : 7,
        icon: matching(given.icon, iconName), picture: matching(given.picture, pictureName),
        themed: given.themed === true,
        actions: list(given.actions, 4).filter(one => typeof one?.key === "string" && typeof one.text === "string")
            .map(one => ({ key: one.key, text: text(one.text, 100) }))
    };
}

function list(value, most) {
    return Array.isArray(value) ? value.slice(0, most) : [];
}

function notices(value, most) {
    return list(value, most).map(notice).filter(one => one !== null);
}

/** Returns what a line from the helper says, as mgem-keep-notices has it, or an empty object. */
function told(line) {
    const found = objectIn(line) ?? {};
    if (typeof found.serving === "boolean")
        return { serving: found.serving };
    if (isNumber(found.unread))
        return { unread: found.unread, latest: notices(found.latest, 5) };
    if (Array.isArray(found.gone))
        return { gone: found.gone.filter(isNumber) };
    const shown = notice(found.show);
    return shown ? { show: shown, comes: found.comes === true, passing: found.passing === true } : {};
}

/** Returns the command by which MGEM itself sends a notice, which leaves the keyboard with the programs. */
function sending(title, text, icon) {
    return ["busctl", "--user", "call", "--", "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications", "Notify", "susssasa{sv}i", "MGEM", "0", icon, title, text, "0", "0", "-1"];
}

/** Returns the notices in the file of the helper, the newest first. */
function kept(text) {
    return notices(objectIn(text)?.notices, 500);
}

/** Returns what the window asks for, from the text it sends, or null for what it may not or cannot ask for. */
function wish(text) {
    const found = objectIn(text);
    if (!found || !wishes.includes(found.do))
        return null;
    if (found.do === "readAll")
        return { do: found.do };
    if (!isNumber(found.id) || !isNumber(found.rev) || found.do === "act" && !isNumber(found.action))
        return null;
    return wishFor(found.do, found, found.do === "act" ? found.action : 0);
}

/** Returns what a choice for the program is kept under, or an empty text for one that is not known. */
function programOf(notice) {
    return notice.app || notice.name;
}

/** Returns the place of the action that a click stands for, or -1. */
function defaultOf(notice) {
    return notice.actions.findIndex(action => action.key === defaultKey);
}

/**
 * Returns `entries`, each with its `notice`, the newest first, with one more or another in the place of one with the
 * same id. Where there are too many the oldest go, critical ones last. The shell's own, with the id 0, is not counted
 * and does not go.
 */
function placed(entries, entry) {
    const place = entries.findIndex(one => one.notice.id === entry.notice.id);
    if (place >= 0)
        return entries.map((one, at) => at === place ? entry : one);
    const program = programOf(entry.notice);
    const counted = one => one.notice.id !== 0;
    const few = within([entry].concat(entries), one => counted(one) && programOf(one.notice) === program, mostOfOne);
    return within(few, counted, mostShown);
}

function within(entries, counts, most) {
    const left = entries.slice();
    while (left.filter(counts).length > most) {
        const usual = one => counts(one) && !one.notice.critical, goes = left.some(usual) ? usual : counts;
        left.splice(left.length - 1 - left.slice().reverse().findIndex(goes), 1);
    }
    return left;
}

/** Returns a wish as mgem-keep-notices takes it: `what`, for a `notice` as it was seen, or null, and an `action`. */
function wishFor(what, notice, action) {
    return Object.assign({ do: what }, notice ? { id: notice.id, rev: notice.rev, action: action } : {});
}

/** Returns how many days lie between a date and `now`: 0 for today, 1 for yesterday. */
function daysAgo(date, now) {
    const midnight = one => new Date(one.getFullYear(), one.getMonth(), one.getDate()).getTime();
    // Not all days are equally long.
    return Math.max(0, Math.round((midnight(now) - midnight(date)) / 86400000));
}

/** Returns the lines of a list of `notices`: each is a `notice`, or the `day` of those below it. */
function lines(notices, now) {
    const found = [];
    let before = -1;
    for (const one of notices) {
        const ago = daysAgo(one.time, now);
        if (ago !== before)
            found.push({ day: one.time, ago: ago });
        before = ago;
        found.push({ notice: one });
    }
    return found;
}

/** Returns what a notice says on one line: its title, or its text where it has none. */
function headline(notice) {
    return (notice.title || notice.text).replace(/\n/g, " ");
}

/** Returns a text with at most `most` letters, cut at its end, or at its start with `fromStart`. */
function cut(text, most, fromStart) {
    // Qt's engine parts the two halves of a letter such as an emoji in Array.from.
    const letters = text.match(/[\ud800-\udbff][\udc00-\udfff]|[^]/g) ?? [];
    if (letters.length <= most)
        return text;
    return fromStart ? "…" + letters.slice(1 - most).join("").replace(/^\s+/, "")
        : letters.slice(0, most - 1).join("").replace(/\s+$/, "") + "…";
}
