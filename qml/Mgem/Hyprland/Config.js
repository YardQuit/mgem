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
        ["active_frame", values.activeFrame], ["frame_width", values.frameWidth],
        ["click_focus", values.clickFocus], ["dim_others", values.dimOthers],
        ["pointer_speed", values.pointerSpeed], ["pointer_acceleration", values.pointerAcceleration],
        ["left_handed", values.leftHanded], ["hide_pointer", values.hidePointer],
        ["hide_pointer_typing", values.hidePointerTyping], ["mouse_natural", values.mouseNatural],
        ["pad_natural", values.padNatural], ["pad_tap", values.padTap], ["pad_drag", values.padDrag],
        ["pad_drag_lock", values.padDragLock], ["pad_off_typing", values.padOffTyping],
        ["repeat_delay", values.repeatDelay], ["repeat_rate", values.repeatRate]
    ];
    return "-- Made by MGEM from its settings. Changes made here are lost.\nreturn {\n"
        + rows.map(([name, value]) => `    ${name} = ${value},\n`).join("") + "}\n";
}
