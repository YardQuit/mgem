// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "BluetoothMenuRules.js" as Rules

/*! The menu of Bluetooth, which hangs from its sign in the menu bar. */
LineMenu {
    id: popup

    required property BluetoothStatus status

    // The paired devices of the menu, which keep their places while it is open.
    property var held: []

    grabs: false
    marksBesideSigns: true
    fontFamily: Theme.barFontFamily
    fontSize: Theme.barFontSize

    row: Component {
        MenuLine {
            id: entry
            required property int index
            told: popup.lines[index] ?? null
            sign: told?.picture ? drawing : null

            readonly property Component drawing: Component {
                Icon {
                    property PixelGrid pixels
                    name: entry.told?.picture ?? ""
                    ratio: pixels?.ratio ?? 1
                }
            }
        }
    }

    // The lines stay as they are when the menu closes: what is chosen in it runs after that.
    function tell() {
        if (!visible || !status.facts)
            return;
        held = LineRules.hold(held, status.facts.list.filter(device => device.paired), "device", () => ({}), Infinity);
        told = Rules.lines(Object.assign({ held: held }, status.facts));
    }

    onVisibleChanged: {
        if (!visible)
            return;
        held = [];
        tell();
    }

    readonly property Connections heard: Connections {
        target: popup.status
        function onFactsChanged() { popup.tell(); }
        // Its sign has left the bar.
        function onPresentChanged() {
            if (!popup.status.present)
                popup.close();
        }
    }

    onChosen: does => status.act(does)
}
