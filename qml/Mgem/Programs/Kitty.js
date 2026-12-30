// SPDX-License-Identifier: GPL-3.0-or-later
// Settings for the terminal, kitty.
.pragma library
.import Mgem.Toolkit as Toolkit

/**
 * Returns a kitty.conf with the look. Takes the settings and the theme's colours, as
 * Settings.qml has them, and the path of the person's own kitty.conf, which is read
 * last and so has the last word.
 */
function config(values, colours, own) {
    const rows = [
        ["font_family", `family="${values.terminalFont || values.font}"`],
        // kitty counts in points, of which there are 72 to 96 pixels.
        ["font_size", (values.terminalFontSize || values.fontSize) * 0.75],
        ["window_padding_width", 6],
        // How long kitty waits after a change of this file, which is written at once.
        ["auto_reload_config", 0.01],
        ["foreground", colours.ink], ["background", colours.paper],
        ["cursor", colours.ink], ["cursor_text_color", colours.paper],
        ["selection_foreground", colours.paper], ["selection_background", colours.ink],
        ["url_color", Toolkit.Contrast.readable(colours.accent, colours, 4.5)],
        ["active_border_color", colours.ink], ["inactive_border_color", colours.dim],
        ["active_tab_foreground", colours.paper], ["active_tab_background", colours.ink],
        ["inactive_tab_foreground", colours.ink], ["inactive_tab_background", colours.paper],
        ["tab_bar_background", colours.paper],
        ...Toolkit.Palette.terminal(colours).map((colour, i) => ["color" + i, colour])
    ];
    return "# Made by MGEM from its settings. Changes made here are lost; yours go in\n"
        + `# ${own}, which is read after this.\n`
        + rows.map(row => row.join(" ") + "\n").join("") + `include ${own}\n`;
}
