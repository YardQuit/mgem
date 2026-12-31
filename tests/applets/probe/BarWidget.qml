// SPDX-License-Identifier: GPL-3.0-or-later
// An applet for the tests. A click writes down what the bar has given it, the right button opens a window that wants the
// keyboard, and the middle one a panel that hangs from the bar and stays. By "quickshell ipc", with the name of its
// screen, it is asked for the rest: "grab" opens a menu that takes the keyboard and "over" the window of the right
// button; "keep" opens that one again each time it has lost the keyboard, and "slow" a good second after, until
// "leave". The menu and the window write down what is typed.
import QtQuick
import Quickshell
import Quickshell.Io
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
        // And for one that never comes to an end.
        while (Quickshell.env("MGEM_PROBE") === "hangs")
            ;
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

    IpcHandler {
        target: "probe " + probe.barWindow.screen.name
        function grab() { menu.visible = true; }
        function over() { popup.visible = true; }
        function keep() { popup.keeps = true; popup.visible = true; }
        function slow() { popup.pause = 1050; keep(); }
        function leave() { popup.keeps = false; popup.visible = false; }
    }

    PopupWindow {
        id: menu
        anchor.window: probe.barWindow
        anchor.rect: Qt.rect(440, 200, 1, 1)
        grabFocus: true
        implicitWidth: 400
        implicitHeight: 300
        color: "red"

        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: event => probe.tell("/tmp/probed", event.text)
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
        property bool keeps: false
        property int pause: 30
        readonly property bool heard: keys.Window.active
        Timer {
            interval: popup.pause
            repeat: true
            running: popup.keeps && !popup.heard
            onTriggered: {
                popup.visible = false;
                popup.visible = true;
            }
        }
        visible: false
        screen: probe.barWindow.screen
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "#40000000"
        WlrLayershell.namespace: "probe"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        Item {
            id: keys
            focus: true
            Keys.onPressed: event => probe.tell("/tmp/probed", event.text)
        }
    }
}
