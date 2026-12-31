// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! The programs that start at login. They are not among the settings: a switch is made at once and stays. */
Page {
    id: page

    /*! The programs, in the form of the properties of LoginPrograms. */
    property var logins: ({})

    /*! A program is to be switched on or off. */
    signal loginAsked(name: string, on: bool)
    /*! A program to add is to be chosen from the list. */
    signal addRequested

    title: qsTr("Start at login")
    words: qsTr("autostart startup programs run automatically background")

    // By their places, so that a line stays, with the keyboard on it, when its program is switched.
    Repeater {
        model: page.logins.found?.length ?? 0

        SettingChoice {
            id: line

            required property int index
            readonly property var modelData: page.logins.found?.[index]
                ?? ({ name: "", title: "", command: "", icon: "", picture: "", on: false, lost: "", portal: "" })

            page: page
            setting: "login-" + modelData.name
            label: modelData.title
            fullName: qsTr("%1 at login").arg(modelData.title)
            words: qsTr("start autostart")
            chosen: modelData.on
            ask: on => page.loginAsked(line.modelData.name, on)

            height: run.y + run.height + (remark.visible ? remark.height : 0) + 2

            // Below the buttons and not beside them: what is run.
            Item {
                id: run
                parent: line
                x: line.page.labelWidth
                // Clear of the line under a button.
                y: line.page.lineHeight + 6
                width: line.width - x
                height: Math.max(picture.height, command.height)

                Icon {
                    id: picture
                    y: line.page.pixels.snap((parent.height - height) / 2)
                    size: 16
                    name: line.modelData.icon
                    picture: line.modelData.picture
                    ratio: line.page.pixels.ratio
                }

                Label {
                    id: command
                    objectName: "command-" + line.modelData.name
                    x: picture.width + 6
                    width: parent.width - x
                    text: line.modelData.command
                    elide: Text.ElideRight
                    color: Theme.dim
                }
            }

            // What there is to say of this one, and most have nothing. That it does not start comes first.
            Label {
                id: remark
                objectName: "remark-" + line.modelData.name
                parent: line
                visible: text !== ""
                x: line.page.labelWidth
                y: run.y + run.height
                width: line.width - x
                text: line.modelData.lost === "masked" ? qsTr("Does not start: it is masked in systemd.")
                    : line.modelData.lost === "refused" ? qsTr("Does not start: systemd refuses its unit.")
                    : line.modelData.lost ? qsTr("Does not start: systemd does not find its program.")
                    : line.modelData.portal === "forbidden" ? (line.modelData.on
                        ? qsTr("May not run in the background: it is ended when it has no window. Off, then On allows it.")
                        : qsTr("May not run in the background. On allows it again."))
                    : line.modelData.portal === "open"
                        ? qsTr("May switch itself on again without asking. Off again has it ask.")
                    : line.modelData.portal === "unasked" ? qsTr("May switch itself on again without asking.")
                    : ""
                wrapMode: Text.Wrap
                color: Theme.error
            }
        }
    }

    Label {
        width: page.width
        visible: (page.logins.found?.length ?? -1) === 0
        text: qsTr("No program starts at login.")
    }

    Button {
        objectName: "addLogin"
        text: qsTr("Add a program...")
        enabled: !!page.logins.found && !page.logins.busy
        pixels: page.pixels
        onClicked: page.addRequested()
    }

    Label {
        objectName: "loginTrouble"
        width: page.width
        visible: text !== ""
        text: page.logins.trouble ?? ""
        color: Theme.error
        wrapMode: Text.Wrap
    }

    Label {
        width: page.width
        text: qsTr("A switch holds at once, and Cancel does not take it back. It counts from the next login.")
        wrapMode: Text.Wrap
    }
}
