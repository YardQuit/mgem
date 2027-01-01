// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Drives
import Mgem.Files

/*! The places to choose files in: the folders with a purpose and the drives, which are mounted when they are chosen. */
Scope {
    id: list

    /*! The folder that is shown, as a URI. */
    property string folder
    /*! Whether the window is shown. Nobody asks for the drives until then. */
    property bool active: false

    /*! The folders with a purpose. */
    readonly property Places known: Places {}
    readonly property var drives: loader.item?.items ?? []
    /*! The places, each with its \c name, its \c icon, its \c value for \l choose, and \c here, whether it is the one
        that is shown. */
    readonly property var items: {
        const own = [{ name: qsTr("Home"), value: known.home, icon: "user-home" },
            { name: qsTr("Desktop"), value: known.desktop, icon: "folder" },
            ...known.folders.map(one => ({ name: one.name, value: one.uri, icon: known.icons[one.uri] }))];
        const mounted = drives.map(item => ({ name: item.name, value: item.uri, icon: item.icon,
            at: item.drive.mount || "-", drive: item }));
        const all = [...own, ...mounted, { name: qsTr("System"), value: known.system, icon: "drive-harddisk" }]
            .filter((one, index, every) => every.findIndex(other => other.value === one.value) === index);
        // The narrowest that the folder is in.
        const length = one => Listing.within(folder, one.at ?? one.value) ? (one.at ?? one.value).length : -1;
        const nearest = all.reduce((best, one) => length(one) > length(best) ? one : best, all[0]);
        return all.map(one => Object.assign(one, { here: one === nearest && length(one) >= 0 }));
    }

    /*! The place is the folder \a uri. */
    signal opened(uri: string)
    /*! The drive could not be opened. \a text says why. */
    signal told(text: string)

    /*! Goes to the place with this \a value. */
    function choose(value: string) {
        const drive = items.find(one => one.value === value)?.drive;
        if (drive)
            loader.item.open(drive);
        else
            opened(value);
    }

    LazyLoader {
        id: loader
        active: list.active

        Drives {
            onOpened: uri => list.opened(uri)
            onTold: (title, text) => list.told(text)
        }
    }
}
