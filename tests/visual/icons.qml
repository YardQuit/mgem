//@ pragma AppId mgem-demo
// SPDX-License-Identifier: GPL-3.0-or-later
// Every icon with its name, on paper and highlighted, for checking by eye.
import QtQuick
import Quickshell
import Mgem.Settings
import Mgem.Toolkit

ShellRoot {
    Settings {}

    FrameWindow {
        id: win
        title: "Icons"
        info: Drawings.names().length + " icons."
        implicitWidth: 1240
        implicitHeight: 790
        flickable: page
        onCloseRequested: Qt.quit()
        onClosed: Qt.quit()

        component Sample: Column {
            id: sample
            required property string name
            property alias emblem: plain.emblem
            property alias sheets: plain.sheets
            width: 150
            spacing: 4

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                Icon { id: plain; name: sample.name; ratio: win.devicePixelRatio }
                Rectangle {
                    width: 48
                    height: 48
                    color: Theme.ink
                    Icon {
                        name: sample.name
                        emblem: sample.emblem
                        sheets: sample.sheets
                        ratio: win.devicePixelRatio
                        ink: Theme.paper
                        paper: Theme.ink
                    }
                }
                Icon { name: sample.name; emblem: sample.emblem; sheets: sample.sheets; size: 24; ratio: win.devicePixelRatio }
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                font.pixelSize: 11
                text: sample.name
            }
        }

        Flickable {
            id: page
            anchors.fill: parent
            contentWidth: width
            contentHeight: samples.height + 32

            Flow {
                id: samples
                x: 8
                y: 16
                width: parent.width - 16
                spacing: 20

                Repeater {
                    model: Drawings.names()
                    Sample { required property string modelData; name: modelData }
                }
                Sample { name: "folder"; emblem: "link" }
                Sample { name: "text-x-generic"; emblem: "link" }
                Sample { name: "folder"; emblem: "lock" }
                Sample { name: "text-x-generic"; sheets: 1 }
                Sample { name: "application-pdf"; sheets: 1 }
                Sample { name: "application-pdf"; sheets: 3 }
            }
        }
    }
}
