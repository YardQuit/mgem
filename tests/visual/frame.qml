//@ pragma AppId mgem-demo
// SPDX-License-Identifier: GPL-3.0-or-later
// Every form of the frame side by side, with and without focus, for checking by
// eye. The window itself has a frame that works.
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Settings
import Mgem.Toolkit

ShellRoot {
    Settings { id: settings }
    WindowMode { id: mode; values: settings.values }

    FrameWindow {
        id: win
        form: mode.form
        corner: mode.corner
        title: "Home/library/"
        info: "3.2 GB used in 70 items."
        implicitWidth: 1000
        implicitHeight: 640
        flickable: page
        onCloseRequested: Qt.quit()
        onClosed: Qt.quit()

        component Sample: Frame {
            id: sample
            width: 300
            height: 200
            ratio: win.devicePixelRatio
            title: "readme.txt"
            info: "Line 14 of 18, saved."
            flickable: list

            ListView {
                id: list
                anchors.fill: parent
                model: 40
                delegate: Label {
                    required property int index
                    leftPadding: 14
                    text: "Line " + (index + 1)
                }
            }
        }

        Flickable {
            id: page
            anchors.fill: parent
            contentWidth: width
            contentHeight: samples.height + 40

            Grid {
                id: samples
                x: 20
                y: 20
                columns: 3
                spacing: 16

                Sample {}
                Sample { form: Frame.Slim }
                Sample { form: Frame.Thin }
                Sample { focused: false }
                Sample { form: Frame.Slim; focused: false }
                Sample { form: Frame.Thin; focused: false }
                Sample { form: Frame.Accessory; title: "Calc" }
                Sample { form: Frame.Clean }
                Sample { title: "a/very/long/path/to/a/folder/deep/in/the/tree/"; info: "" }
            }
        }
    }
}
