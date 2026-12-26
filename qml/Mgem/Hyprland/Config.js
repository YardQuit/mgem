// SPDX-License-Identifier: GPL-3.0-or-later
// Writes what Hyprland needs to know, in the form its config has.
.pragma library
.import Mgem.Settings as Settings

/** Returns a Lua file with the look, for hyprland/mgem.lua. Takes what Settings.qml has. */
function look(values, colours) {
    const colour = value => `"${value.slice(1)}"`;
    const rows = [
        ["ink", colour(colours.ink)], ["desk", colour(colours.desk)], ["dim", colour(colours.dim)],
        ["frame", colour(Settings.Look.frameColourOf(values.frameColour, colours))],
        ["corners", values.corners], ["gap", values.gap], ["shadow", values.shadow],
        ["strip_titles", values.stripTitles], ["grid_titles", values.gridTitles],
        ["active_frame", values.activeFrame], ["frame_width", values.frameWidth]
    ];
    return "-- Made by MGEM from its settings. Changes made here are lost.\nreturn {\n"
        + rows.map(([name, value]) => `    ${name} = ${value},\n`).join("") + "}\n";
}
