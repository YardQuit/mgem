// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Hyprland
import Mgem.Toolkit

/*! Makes the lines of a Menu that lists windows. */
Instantiator {
    id: maker

    required property WindowList windows
    /*!
        What is in the menu, in order: windows as WindowList tells of them, each with the \c keys to be shown at the
        right if there are any, and between them objects with only a \c heading.
    */
    property var lines: []
    /*! The lines, for the menu. */
    property var items: []

    function collect() {
        items = Array.from({ length: count }, (_, place) => objectAt(place)).filter(item => item);
    }

    model: lines.length
    // Once for all of them: the menu makes its rows anew each time.
    onObjectAdded: Qt.callLater(collect)
    onObjectRemoved: Qt.callLater(collect)

    delegate: MenuItem {
        required property int index
        readonly property var told: maker.lines[index] ?? null
        text: told?.heading ?? (told?.name || qsTr("Window without a name"))
        keys: told?.keys ?? ""
        heading: told?.heading !== undefined
        checked: told?.used ?? false
        enabled: heading || maker.windows.has(told?.address ?? "")
        onTriggered: maker.windows.go(told.address)
    }
}
