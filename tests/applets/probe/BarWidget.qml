// SPDX-License-Identifier: GPL-3.0-or-later
// An applet for the tests. A click writes down what the bar has given it, the right button
// opens a window that wants the keyboard and writes down what is typed, and the middle one a
// panel that hangs from the bar and stays.
import QtQuick
import Quickshell
import Quickshell.Wayland

Rectangle {
    id: probe
    property var theme
    property var barWindow

    function tell(file, text) {
        Quickshell.execDetached(["sh", "-c", 'echo "$2" >> "$1"', "sh", file, text]);
    }

    implicitWidth: 30
    implicitHeight: theme.barHeight
    color: theme.accent
    Component.onCompleted: {
        tell("/tmp/probe-loaded", "yes");
        // For the test of a shell that does not get far with it.
        if (Quickshell.env("MGEM_PROBE") === "ends")
            Qt.exit(3);
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton)
                popup.visible = true;
            else if (mouse.button === Qt.MiddleButton)
                panel.visible = true;
            else
                probe.tell("/tmp/probe", [probe.theme.background, probe.theme.foreground, probe.theme.font,
                    probe.theme.barHeight, !!probe.barWindow.screen].join(" "));
        }
    }

    PopupWindow {
        id: panel
        anchor.window: probe.barWindow
        anchor.rect: Qt.rect(200, 40, 1, 1)
        implicitWidth: 400
        implicitHeight: 300
        color: "red"
    }

    PanelWindow {
        id: popup
        visible: false
        screen: probe.barWindow.screen
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "#40000000"
        WlrLayershell.namespace: "probe"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        Item {
            focus: true
            Keys.onPressed: event => probe.tell("/tmp/probed", event.text)
        }
    }
}
