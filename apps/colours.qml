// SPDX-License-Identifier: GPL-3.0-or-later
// Prints the colours of a theme, for "mgem colours": of the one in use, or of the one that MGEM_THEME names.
import QtQuick
import Quickshell
import Mgem.Settings
import Mgem.Toolkit

ShellRoot {
    Settings { id: settings }

    // Once the settings have been read.
    Component.onCompleted: Qt.callLater(printColours)

    function printColours() {
        const id = Quickshell.env("MGEM_THEME") ?? "";
        const names = ["paper", "ink", "desk", "accent", "accentInk", "dim"];
        for (const night of [false, true]) {
            const colours = settings.themeColours(night, id), palette = Palette.palette(colours);
            const choice = id ? "theme" : settings.values.frameColour;
            const rows = names.map(name => [name, colours[name]])
                .concat([["frame", Look.colourOf("frameColour", choice, colours)]])
                .concat(Palette.keys().map(name => [name, palette[name]]));
            for (const [name, colour] of rows)
                console.info(`colour ${night ? "dark" : "light"} ${name} ${colour}`);
        }
        Qt.quit();
    }
}
