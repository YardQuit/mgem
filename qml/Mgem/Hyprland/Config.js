// SPDX-License-Identifier: GPL-3.0-or-later
// Writes what Hyprland needs to know, in the form its config has.
.pragma library
.import Mgem.Programs as Programs
.import Mgem.Settings as Settings
.import Mgem.Toolkit as Toolkit

/** Returns a text as Lua has it, on one line. */
function quoted(text) {
    const coded = letter => "\\" + String(letter.charCodeAt(0)).padStart(3, "0");
    return `"${text.replace(/[\\"]/g, "\\$&").replace(/[\x00-\x1f\x7f]/g, coded)}"`;
}

/**
 * Returns a Lua file with the look, for hyprland/mgem.lua. Takes what Settings.qml has, and
 * the keyboard of the computer as Keyboard.computer returns it.
 */
function look(values, colours, computer) {
    const keyboard = Settings.Keyboard.inUse(values, computer), layouts = Settings.Keyboard.split(keyboard.layouts);
    const colour = value => `"${value.slice(1)}"`;
    const pointers = values.pointers.map(own => `{ name = ${quoted(own.name)}, speed = ${own.pointerSpeed}, `
        + `acceleration = ${own.pointerAcceleration}, left_handed = ${own.leftHanded}, natural = ${own.natural} }`);
    const screens = values.stripScreens.map(own => `[${quoted(own.name)}] = ${own.windows}`);
    // Hyprland is told only the widths and the heights. A name without a layout stands for none.
    const layoutsUsed = values.stripUses.map(use => [use.name, Settings.StripLayouts.named(values, use.layout)])
        .filter(([, layout]) => layout);
    const widthsUsed = layoutsUsed.map(([workspace, layout]) => `["${workspace}"] = { ${layout.widths.join(", ")} }`);
    const rowsUsed = layoutsUsed.filter(([, layout]) => Settings.StripLayouts.heightsOf(layout).length > 0)
        .map(([workspace, layout]) => `["${workspace}"] = ${rowsOf(layout)}`);
    // The strengths for all modes, and those that hold in each.
    const depths = [""].concat(Settings.Depth.modes).map(mode => {
        const { shadow, others, behind, gap } = Settings.Depth.valuesIn(values.depth, values.dark, mode);
        return `${mode || "all"} = { ${shadow}, ${others}, ${behind}, ${gap} }`;
    });
    const frame = Settings.Look.colourOf("frameColour", values.frameColour, colours);
    const title = style => `"${Toolkit.Titles.described(style, Object.assign({}, colours, { frame: frame }))}"`;
    // A colour of one's own for parts of a stack's title, and what is read on it. The theme's look is clear.
    const fill = (name, setting) => {
        const own = values[setting] === "theme" ? null : Settings.Look.colourOf(setting, values[setting], colours);
        const given = value => own ? `"${value.slice(1)}ff"` : `"00000000"`;
        return [[name, given(own)], [`${name}_ink`, given(own && Toolkit.Contrast.readableOn(own, colours))]];
    };
    const rows = [
        ["paper", colour(colours.paper)], ["ink", colour(colours.ink)], ["desk", colour(colours.desk)], ["dim", colour(colours.dim)],
        ["frame", colour(frame)],
        ...fill("stack_active", "stackActive"), ...fill("stack_other", "stackOther"),
        ["other_frames", colour(Settings.Look.colourOf("otherFrames", values.otherFrames, colours))],
        ["font", `"${values.font}"`], ["font_size", values.fontSize],
        ["corners", values.corners], ["gap", values.gap], ["depth", `{ ${depths.join(", ")} }`],
        ["strip_titles", values.stripTitles], ["grid_titles", values.gridTitles],
        ["strip_windows", values.stripWindows], ["strip_screens", `{ ${screens.join(", ")} }`],
        ["strip_layouts", `{ ${widthsUsed.join(", ")} }`], ["strip_rows", `{ ${rowsUsed.join(", ")} }`],
        ["title_style", title(values.titleStyle)], ["tiled_title_style", title(values.tiledTitleStyle)],
        ["active_frame", values.activeFrame], ["frame_width", values.frameWidth],
        ["stacks_stay", values.stacksStay], ["click_focus", values.clickFocus],
        ["pointer_speed", values.pointerSpeed], ["pointer_acceleration", values.pointerAcceleration],
        ["left_handed", values.leftHanded], ["hide_pointer", values.hidePointer],
        ["hide_pointer_typing", values.hidePointerTyping], ["mouse_natural", values.mouseNatural],
        ["pointers", `{ ${pointers.join(", ")} }`],
        ["pad_natural", values.padNatural], ["pad_tap", values.padTap], ["pad_drag", values.padDrag],
        ["pad_drag_lock", values.padDragLock], ["pad_off_typing", values.padOffTyping],
        ["repeat_delay", values.repeatDelay], ["repeat_rate", values.repeatRate],
        ["layouts", `"${layouts.names}"`], ["variants", `"${layouts.variants}"`],
        ["key_options", `"${keyboard.options.join(",")}"`]
    ];
    return "-- Made by MGEM from its settings. Changes made here are lost.\nreturn {\n"
        + rows.map(([name, value]) => `    ${name} = ${value},\n`).join("") + "}\n";
}

// Returns the heights of the windows in those places of a layout that have several, as strip.lua has them.
function rowsOf(layout) {
    return `{ ${Settings.StripLayouts.heightsOf(layout)
        .map(one => `[${one.place + 1}] = { ${one.heights.join(", ")} }`).join(", ")} }`;
}

/** Returns the Lua that readies a workspace for the programs of a layout, as StripWidths.ready has them. */
function filled(workspace, layout, programs) {
    const started = one => `{ key = ${quoted(one.key)}, classes = { ${one.classes.map(quoted).join(", ")} } }`;
    const places = [], stacks = [];
    programs.forEach((one, place) => {
        if (one?.programs) {
            // Without the one for the front none is waited for there.
            const known = one.programs.filter(program => program), front = known.indexOf(one.programs[one.front]) + 1;
            const parts = (front > 0 ? [`front = ${front}`] : []).concat(known.map(started));
            stacks.push(`[${place + 1}] = { ${parts.join(", ")} }`);
        } else if (one) {
            places.push(`[${place + 1}] = ${started(one)}`);
        }
    });
    return `return mgem.fill(${quoted(workspace)}, { `
        + `widths = { ${layout.widths.join(", ")} }, rows = ${rowsOf(layout)}, programs = { ${places.join(", ")} }, `
        + `stacks = { ${stacks.join(", ")} } })`;
}
