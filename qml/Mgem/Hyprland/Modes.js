// SPDX-License-Identifier: GPL-3.0-or-later
// What the modes of the workspaces mean for a window.
.pragma library

const names = ["desktop", "strip", "grid"];

/** Whether there is a mode with this name. */
function isMode(name) {
    return names.includes(name);
}

/**
 * Returns the mode of each workspace, by its name, from the text of the file that
 * hyprland/modes.lua keeps. What is no mode is left out.
 */
function read(text) {
    const modes = {};
    try {
        for (const [workspace, mode] of Object.entries(JSON.parse(text) ?? {})) {
            if (isMode(mode))
                modes[workspace] = mode;
        }
    } catch (error) {
        return {};
    }
    return modes;
}

/**
 * Whether the same file says that the windows of a strip can be given "widths" one by one, or be put above each other,
 * in "rows". It does not where mgem-frame, which does that, is missing or older than hyprland/modes.lua. Without the
 * file nothing is known.
 */
function sets(text, what) {
    try {
        return JSON.parse(text)?.[what] !== false;
    } catch (error) {
        return true;
    }
}

/** Returns the setting that says whether windows have title bars in a mode, or "" on a desktop. */
function titleSetting(mode) {
    return { strip: "stripTitles", grid: "gridTitles" }[mode] ?? "";
}

/** Whether windows in this mode are without title bars. `values` are the settings. */
function isClean(mode, values) {
    const setting = titleSetting(mode);
    return setting !== "" && !values[setting];
}

/** Whether the person floats a window where others are laid out. `window` is what Hyprland tells of it, or undefined. */
function isFloated(window) {
    return (window?.tags ?? []).includes("mgem-floated");
}

/**
 * Whether a window, as Hyprland tells of it, leaves its workspace free for the programs of a layout, as is_free in
 * hyprland/modes.lua has it: a dialog, one of MGEM's small programs, or one that is on every workspace.
 */
function isAside(window) {
    return (window?.pinned ?? false) || (window?.tags ?? []).some(tag => /^mgem-(small\*?$|size_)/.test(tag));
}

/**
 * Returns how a window, as Hyprland tells of it, has the full screen: "whole", "within" for one whose program is in
 * full screen inside its frame, or an empty text.
 */
function fullScreen(window) {
    return window?.fullscreen === 2 ? "whole" : window?.fullscreenClient === 2 ? "within" : "";
}

/** Returns the radius of a window's corners. Windows that meet have square ones. */
function corner(mode, values) {
    return mode !== "desktop" && values.gap === 0 ? 0 : values.corners;
}
