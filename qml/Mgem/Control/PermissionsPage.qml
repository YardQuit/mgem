// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Files
import Mgem.Permissions
import Mgem.Toolkit

/*!
    What the desktop portal keeps of what programs may do, a line for each program. It is not among the settings: a
    choice is made at once and stays.
*/
Page {
    id: page

    /*! The programs, in the form of the properties of Permissions, with the \c title of each that is known. */
    property var permissions: ({})
    readonly property var found: permissions.found ?? null

    /*! A \a value is to be kept of a \a kind for the program with this \a id. */
    signal permissionAsked(kind: string, value: string, id: string)

    // What a program can be let do, by the kinds of mgem-permissions.
    readonly property var kinds: ({
        screenshot: qsTr("Take pictures of the screen"),
        sharing: qsTr("Share the same screen or window again"),
        control: qsTr("Use the pointer and the keyboard again"),
        camera: qsTr("Use the camera"),
        location: qsTr("Know where the computer is"),
        background: qsTr("Run without a window"),
        wallpaper: qsTr("Change the background of the desktop"),
        notices: qsTr("Show notices")
    })

    function nameOf(kind: string, value: string): string {
        return value === "yes" ? qsTr("Allow") : value === "no" ? qsTr("Refuse")
            : PermissionRules.unset[kind] === "ask" ? qsTr("Ask next time") : qsTr("Ask each time");
    }

    // A text that a program chose, as it can be shown: a name or an ID can have any length.
    function cut(text: string): string {
        const shown = Listing.shown(text.slice(0, 200));
        return shown.length > 60 ? shown.slice(0, 59) + "…" : shown;
    }

    title: qsTr("Permissions")
    words: qsTr("privacy allow refuse deny permission flatpak portal screenshot record screen camera location background")

    Label {
        width: page.width
        text: qsTr("What programs were allowed or refused when they asked. A program in a sandbox can only do these things "
            + "through MGEM. One without a sandbox can do most of them without asking.")
        wrapMode: Text.Wrap
    }

    // By their places, so that a line stays, with the keyboard on it, when something of its program is chosen.
    Repeater {
        model: page.found?.length ?? 0

        SettingLine {
            id: line

            required property int index
            readonly property var program: page.found?.[index] ?? ({ id: "", title: "", leaves: [] })
            readonly property string known: program.id === "" ? qsTr("Programs without an ID")
                : page.cut(program.title) || qsTr("Unknown program")

            page: page
            label: known
            fullName: qsTr("Permissions of %1").arg(program.title || program.id === "" ? known : page.cut(program.id))
            words: page.cut(program.id)
            spacing: 8

            Label {
                objectName: "id-" + line.program.id
                // Also where the program is not known yet, so that nothing moves when it is.
                visible: text !== ""
                width: line.width - line.page.labelWidth
                height: line.page.lineHeight
                verticalAlignment: Text.AlignVCenter
                // A program can call itself what it likes, and this is harder to make up.
                text: page.cut(line.program.id)
                elide: Text.ElideRight
                color: Theme.dim
            }

            Repeater {
                model: line.program.leaves.length

                Column {
                    id: leave

                    required property int index
                    readonly property var modelData: line.program.leaves[index] ?? ({ kind: "", value: "", choices: [] })

                    width: line.width - line.page.labelWidth
                    spacing: 4
                    bottomPadding: 4

                    Label {
                        width: parent.width
                        text: page.kinds[leave.modelData.kind] ?? leave.modelData.kind
                        wrapMode: Text.Wrap
                    }

                    Flow {
                        width: parent.width
                        spacing: 10

                        Repeater {
                            model: leave.modelData.choices.length

                            Button {
                                required property int index
                                readonly property string value: leave.modelData.choices[index] ?? ""
                                objectName: `permission-${line.program.id}-${leave.modelData.kind}-${value}`
                                text: page.nameOf(leave.modelData.kind, value)
                                checked: leave.modelData.value === value
                                enabled: PermissionRules.offered(leave.modelData, value)
                                pixels: page.pixels
                                Accessible.name: `${page.kinds[leave.modelData.kind]}: ${text}`
                                onClicked: page.permissionAsked(leave.modelData.kind, value, line.program.id)
                            }
                        }
                    }
                }
            }
        }
    }

    Label {
        objectName: "noPermissions"
        width: page.width
        visible: page.found !== null && page.found.length === 0
        text: qsTr("No program has asked for anything yet.")
    }

    Label {
        objectName: "permissionsTrouble"
        width: page.width
        visible: text !== ""
        text: page.permissions.trouble ?? ""
        color: Theme.error
        wrapMode: Text.Wrap
    }

    Label {
        width: page.width
        visible: (page.found?.length ?? 0) > 0
        text: qsTr("A choice holds at once, and Cancel does not take it back. What a program is doing now goes on until it ends. "
            + "A program that was never asked about running without a window is allowed to.")
        wrapMode: Text.Wrap
    }
}
