// SPDX-License-Identifier: GPL-3.0-or-later
// What Hyprland tells of mistakes in its settings, as "hyprctl configerrors" prints it. Much of it is the words of
// whoever wrote the file, so it is made plain here.
.pragma library

// A file of Lua, whose name can have what looks like a line in it, and any other.
const placed = [/^(\/[^]*?\.lua):(\d+): (.*)$/, /^(\/.*?):(\d+): (.*)$/];
const notThere = /cannot open (\/[^:]*): /;

function place(line) {
    return line.match(placed[0]) ?? line.match(placed[1]);
}

// Returns the lines, with a name of a file that has a line break in it put together again.
function joined(lines) {
    const found = [];
    for (const line of lines) {
        const last = found[found.length - 1];
        if (last !== undefined && last.startsWith("/") && !last.includes(".lua") && /^[^\/]*\.lua:\d+: /.test(line))
            found[found.length - 1] = last + "\n" + line;
        else
            found.push(line);
    }
    return found;
}

// Returns a text as one line with nothing in it that moves, colours or turns the letters around.
function plain(text) {
    return text.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "")
        .replace(/[\x00-\x20\x7f-\x9f\u2028\u2029\u200e\u200f\u202a-\u202e\u2066-\u2069]+/g, " ").trim();
}

/**
 * Returns null where there is no mistake. Else the `file`, `line` and `message` of the first, and how many `more` there
 * are. Where Hyprland names no place, `file` is empty and `line` 0. `missing` has the files that it says it cannot
 * open.
 */
function found(text) {
    let lines = text.slice(0, 100000).split("\n").filter(line => line.trim() !== "");
    if (lines.length === 0)
        return null;
    // What follows is the way through the files to the last one, not more mistakes.
    const trace = lines.indexOf("stack traceback:");
    lines = joined(trace < 0 ? lines : lines.slice(0, trace));
    const missing = lines.map(line => line.match(notThere)?.[1]).filter(file => file !== undefined);
    const starts = lines.map((line, at) => place(line) ? at : -1).filter(at => at >= 0);
    if (starts.length === 0)
        return { file: "", line: 0, message: plain(lines.join(" ")), more: 0, missing: missing };
    const [, file, line, message] = place(lines[starts[0]]);
    // A message can go on for several lines.
    const rest = lines.slice(starts[0] + 1, starts[1] ?? lines.length);
    const whole = plain([message].concat(rest).join(" "));
    return { file: file, line: Number(line), message: whole, more: starts.length - 1, missing: missing };
}
