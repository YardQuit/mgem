// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Region
import Mgem.Toolkit

/*! What is shared with programs, hanging from "Stop sharing" in the menu bar. Each line ends one. */
MenuPopup {
    id: popup

    required property Sharing sharing

    grabs: false
    fontFamily: Theme.barFontFamily
    fontSize: Theme.barFontSize

    // The lines move when one comes or goes, and another one would be under the pointer.
    readonly property string those: sharing.list.map(one => `${one.since}-${one.number}`).join(" ")
    onThoseChanged: close()

    readonly property MenuItem heading: MenuItem { heading: true; text: qsTr("Being shared. Choose one to stop it") }
    readonly property list<MenuItem> last: [
        MenuItem { line: true },
        MenuItem { text: qsTr("Stop all sharing"); onTriggered: popup.sharing.stopAll() }
    ]
    property var lines: []
    items: [heading].concat(lines, Array.from(last))

    readonly property Instantiator maker: Instantiator {
        model: popup.sharing.list.length

        function collect() {
            popup.lines = Array.from({ length: count }, (_, place) => objectAt(place)).filter(item => item);
        }
        onObjectAdded: collect()
        onObjectRemoved: Qt.callLater(collect)

        delegate: MenuItem {
            required property int index
            readonly property var one: popup.sharing.list[index] ?? null
            text: one ? one.who + ", " + one.what : ""
            keys: one ? qsTr("since %1").arg(Format.time(new Date(one.since * 1000))) : ""
            onTriggered: if (one) popup.sharing.stop(one)
        }
    }
}
