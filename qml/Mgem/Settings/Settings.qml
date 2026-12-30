// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Region
import Mgem.Toolkit
import "Look.js" as Look

/*!
    The settings file, ~/.config/mgem/settings.json, and the theme it names. A
    program has one of these. It dresses the toolkit and
    sets the region as the file says, and follows the file while the program runs. What cannot be read changes nothing.
*/
Scope {
    id: settings

    /*! The settings, as Look.settings returns them. */
    property var values: Look.settings("{}").values
    /*! The name and colours of the theme, as Look.dressed returns them. */
    property var colours: Look.theme("{}", false).values

    /*!
        Changes some settings, by name, and saves them. What depends on the settings themselves, such as one more in a
        list, is a function that returns the \a changes from the values it is given: another program can have saved
        some a moment ago. Returns why it cannot, or an empty text.
    */
    function save(changes: var): string {
        file.reload();
        const text = Look.changed(file.text(), typeof changes !== "function" ? changes
            : changes(Look.settings(file.text() || "{}").values));
        if (text === null)
            return file.path + " has a mistake in it and is left as it is.";
        file.setText(text);
        read();
        return "";
    }

    /*!
        Returns the colours of a theme by day, or with \a dark by night, as \l colours has them: of the theme in use
        with what the settings put in their place, or with an \a id those of that theme as it is.
    */
    function themeColours(dark: bool, id: string): var {
        return Look.dressed(themes.read(id || values.theme, dark).values, id ? Look.settings("{}").values : values);
    }

    /*! Returns the settings file as it is, to put back later. */
    function snapshot(): string {
        return file.text();
    }

    /*!
        Puts the settings with these \a names back to what they were when \l snapshot returned the \a text. What
        another program has changed since stays.
    */
    function restore(text: string, names: var) {
        file.reload();
        const back = Look.restored(file.text(), text, names);
        if (back === null || back === file.text())
            return;
        file.setText(back || "{}\n");
        read();
    }

    function read() {
        const found = Look.settings(file.text() || "{}");
        if (found.broken) {
            console.warn(file.path + " is not valid JSON and is not used.");
            return;
        }
        for (const problem of found.problems)
            console.warn(file.path + ": " + problem + ".");
        readTheme(found.values);
        values = found.values;
        dress();
    }

    function readTheme(values: var) {
        const id = values.theme, found = themes.read(id, values.dark);
        if (found.broken) {
            console.warn(`The theme "${id}" is not valid JSON.`);
            return;
        }
        for (const problem of found.problems)
            console.warn(`Theme "${id}": ${problem}.`);
        colours = Look.dressed(found.values, values);
    }

    function dress() {
        for (const colour of ["paper", "ink", "accent", "accentInk", "accentFaint", "dim"])
            Theme[colour] = colours[colour];
        Theme.frame = Look.colourOf("frameColour", values.frameColour, colours);
        const palette = Palette.palette(colours);
        Theme.error = palette.red;
        Theme.warning = palette.orange;
        Theme.titleStyle = values.titleStyle;
        Theme.tiledTitleStyle = values.tiledTitleStyle;
        Theme.fontFamily = values.font;
        Theme.fontSize = values.fontSize;
        Theme.barFontFamily = values.barFont || values.font;
        Theme.barFontSize = values.barFontSize || values.fontSize;
        Theme.corner = values.corners;
        Theme.shadow = values.shadow / 100;
        Theme.iconSheets = values.sheets;
        Theme.iconSize = values.iconSize;
        // What mgem-session gave to the programs may be a region that was chosen before.
        Format.region = values.region || Quickshell.env("MGEM_SYSTEM_REGION") || "";
        Format.hours = values.clockHours;
        Format.weekStart = values.weekStart;
    }

    // Read before the first window is drawn, so that it opens in the right colours.
    Component.onCompleted: read()

    // A program that ends right after a change has still saved it.
    WatchedFile {
        id: file
        place: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/mgem/settings.json"
        onChanged: settings.read()
    }

    ThemeFile { id: themes }
}
