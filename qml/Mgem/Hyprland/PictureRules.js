// SPDX-License-Identifier: GPL-3.0-or-later
// What Hyprland says of the screen before a picture of it is used.
.pragma library

/** What is asked: whether the session is locked, on one line, and what hyprland/pictures.lua tells, on the next. */
const command = ["sh", "-c", "hyprctl -j locked | tr -d '\\n'; echo; hyprctl repl 'return mgem.pictures.seen()'"];

const isNumbers = list => Array.isArray(list) && list.length === 4 && list.every(value => typeof value === "number");
const isWindow = one => typeof one?.screen === "string" && isNumbers(one.place) && isNumbers(one.around);

/**
 * Returns the `screen` in use and the `windows` in the answer to the command, as pictures.seen has them, or null
 * unless it says that the session is open and that no password is asked for.
 */
function read(answer) {
    const [lock, seen] = answer.split("\n").map(line => {
        try {
            return JSON.parse(line);
        } catch (error) {
            return null;
        }
    });
    if (lock?.locked !== false || seen?.closed !== false || !Array.isArray(seen.windows))
        return null;
    return { screen: String(seen.screen ?? ""), windows: seen.windows.filter(isWindow) };
}
