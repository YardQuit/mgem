// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import "Look.js" as Look

/*! Finds and reads themes. A person's own comes before one that MGEM ships. */
Scope {
    id: themes

    readonly property string ownFolder:
        (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/mgem/themes"
    readonly property string shippedFolder: "/usr/share/mgem/themes"

    /*!
        Returns the theme with this id in its light or dark colours, as Look.theme returns it. One that is gone has
        the usual colours.
    */
    function read(id: string, dark: bool): var {
        const text = textIn(ownFolder, id) || textIn(shippedFolder, id);
        if (text === "")
            console.warn(`There is no theme "${id}".`);
        return Look.theme(text || '{ "light": {}, "dark": {} }', dark);
    }

    function textIn(folder: string, id: string): string {
        const path = `${folder}/${id}.json`;
        if (file.path === path)
            file.reload();
        else
            file.path = path;
        return file.text();
    }

    FileView { id: file; blockAllReads: true; printErrors: false }
}
