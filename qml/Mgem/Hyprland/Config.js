// SPDX-License-Identifier: GPL-3.0-or-later
// Writes what Hyprland needs to know, in the form its config has.
.pragma library

/** Returns a Lua file with the look, for hyprland/mgem.lua. Takes what Settings.qml has. */
function look(values, colours) {
    const rows = [
        ["ink", `"${colours.ink.slice(1)}"`], ["desk", `"${colours.desk.slice(1)}"`],
        ["corners", values.corners], ["gap", values.gap], ["shadow", values.shadow]
    ];
    return "-- Made by MGEM from its settings. Changes made here are lost.\nreturn {\n"
        + rows.map(([name, value]) => `    ${name} = ${value},\n`).join("") + "}\n";
}
