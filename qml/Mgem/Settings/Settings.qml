// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Toolkit
import "Look.js" as Look

/*!
    The settings file, ~/.config/mgem/settings.json, and the theme it names. A
    program has one of these. It dresses the toolkit as the file says and
    follows the file while the program runs. What cannot be read changes nothing.
*/
Scope {
    id: settings

    /*! The settings, as Look.settings returns them. */
    property var values: Look.settings("{}").values
    /*! The name and colours of the theme, as Look.theme returns them. */
    property var colours: Look.theme("{}").values

    readonly property string home: Quickshell.env("HOME")
    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || home + "/.config"
    readonly property string dataHome: Quickshell.env("XDG_DATA_HOME") || home + "/.local/share"

    /*! Changes some settings, by name, and saves them. Returns why it cannot, or an empty text. */
    function save(changes: var): string {
        const text = Look.changed(file.text(), changes);
        if (text === null)
            return file.path + " has a mistake in it and is left as it is.";
        file.setText(text);
        read();
        return "";
    }

    function read() {
        const found = Look.settings(file.text() || "{}");
        if (found.broken) {
            console.warn(file.path + " is not valid JSON and is not used.");
            return;
        }
        for (const problem of found.problems)
            console.warn(file.path + ": " + problem + ".");
        readTheme(found.values.theme);
        values = found.values;
        dress();
    }

    function readTheme(id: string) {
        own.path = `${dataHome}/mgem/themes/${id}.json`;
        shipped.path = `/usr/share/mgem/themes/${id}.json`;
        own.reload();
        shipped.reload();
        const found = Look.theme(own.text() || shipped.text());
        if (found.broken) {
            console.warn(`The theme "${id}" is missing or not valid JSON.`);
            return;
        }
        for (const problem of found.problems)
            console.warn(`Theme "${id}": ${problem}.`);
        colours = found.values;
    }

    function dress() {
        for (const colour of ["paper", "ink", "accent", "accentInk", "dim"])
            Theme[colour] = colours[colour];
        Theme.fontFamily = values.font;
        Theme.fontSize = values.fontSize;
        Theme.corner = values.corners;
        Theme.shadow = values.shadow / 100;
        Theme.iconSheets = values.sheets;
    }

    // Read before the first window is drawn, so that it opens in the right colours.
    Component.onCompleted: read()

    FileView {
        id: file
        path: settings.configHome + "/mgem/settings.json"
        blockAllReads: true
        printErrors: false
        watchChanges: true
        onFileChanged: {
            reload();
            settings.read();
        }
    }

    FileView { id: own; blockAllReads: true; printErrors: false }
    FileView { id: shipped; blockAllReads: true; printErrors: false }
}
