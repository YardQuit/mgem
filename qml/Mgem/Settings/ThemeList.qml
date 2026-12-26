// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import "Look.js" as Look

/*! The themes that can be chosen, a person's own and those MGEM ships. */
Scope {
    id: themes

    /*! Whether the dark colours are wanted. */
    property bool dark: false
    /*! For each theme its id and what Look.theme returns, by name. */
    property var items: []

    function read() {
        const found = new Map();
        for (const folder of [shipped, own])
            for (let i = 0; i < folder.count; i++) {
                const id = folder.get(i, "fileBaseName");
                if (folder.status === FolderListModel.Ready && Look.isThemeId(id))
                    found.set(id, file.read(id, dark));
            }
        items = [...found].filter(([id, theme]) => !theme.broken)
            .map(([id, theme]) => Object.assign({ id: id }, theme.values))
            .sort((a, b) => a.name.localeCompare(b.name));
    }

    function urlOf(path: string): string {
        return "file://" + path.split("/").map(encodeURIComponent).join("/");
    }

    onDarkChanged: read()

    ThemeFile { id: file }

    component Folder: FolderListModel {
        nameFilters: ["*.json"]
        showDirs: false
        onStatusChanged: Qt.callLater(themes.read)
        onCountChanged: Qt.callLater(themes.read)
    }
    Folder { id: own; folder: themes.urlOf(file.ownFolder) }
    Folder { id: shipped; folder: themes.urlOf(file.shippedFolder) }
}
