// SPDX-License-Identifier: GPL-3.0-or-later
// What Hyprland says of the screen before a picture of it is used.
.pragma library

/** What is asked: whether the session is locked, on one line, and what hyprland/pictures.lua tells, on the next. */
const command = ["sh", "-c", "hyprctl -j locked | tr -d '\\n'; echo; hyprctl repl 'return mgem.pictures.seen()'"];

const isNumbers = list => Array.isArray(list) && list.length === 4 && list.every(value => typeof value === "number");
const isWindow = one => typeof one?.screen === "string" && isNumbers(one.place) && isNumbers(one.around);

/**
 * Returns the `screen` in use and the `windows` in the answer to the command, as pictures.seen has them, and why there
 * may be no picture, `closed`: "locked", "password" or "dim", or "silent" when that is not to be told from the answer.
 * It is empty when there may be one.
 */
function read(answer) {
    const [lock, seen] = answer.split("\n").map(line => {
        try {
            return JSON.parse(line);
        } catch (error) {
            return null;
        }
    });
    const known = typeof lock?.locked === "boolean" && ["", "password", "dim"].includes(seen?.closed)
        && Array.isArray(seen.windows);
    return {
        closed: lock?.locked === true ? "locked" : known ? seen.closed : "silent",
        screen: String(seen?.screen ?? ""),
        windows: known ? seen.windows.filter(isWindow) : []
    };
}
