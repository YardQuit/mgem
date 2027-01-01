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
    /*! A command is to be typed: a new one where \a program is null, else that of one of \l logins. */
    signal commandRequested(program: var)
    /*! One of \l logins is to be deleted, which is to be asked about first. */
    signal deleteRequested(program: var)

    // The button that a command was asked for with, and the name of the one that is to be deleted.
    property Item asker: null
    property string doomed

    /*! Gives the keyboard back to the button that \l commandRequested came from. */
    function comeBack() {
        asker?.forceActiveFocus(Qt.TabFocusReason);
    }

    // One line for each name, which stays, with the keyboard on it, whatever comes and goes around it.
    function follow() {
        const names = (logins.found ?? []).map(one => one.name);
        for (let i = lines.count - 1; i >= 0; i--) {
            if (names.includes(lines.get(i).name))
                continue;
            const gone = lines.get(i).name === doomed;
            lines.remove(i);
            if (gone)
                Qt.callLater(standAt, i);
        }
        names.forEach((name, i) => {
            let at = i;
            while (at < lines.count && lines.get(at).name !== name)
                at++;
            if (at === lines.count)
                lines.insert(i, { name: name });
            else if (at !== i)
                lines.move(at, i, 1);
        });
    }

    // After a deletion the keyboard goes to the line that took its place, or to the one before.
    function standAt(place: int) {
        const line = shownLines.itemAt(Math.min(place, lines.count - 1));
        (line?.nextItemInFocusChain() ?? addProgram).forceActiveFocus(Qt.TabFocusReason);
    }

    readonly property var found: logins.found
    onFoundChanged: follow()
    Component.onCompleted: follow()

    title: qsTr("Start at login")
    words: qsTr("autostart startup programs run automatically background command delete change")

    ListModel { id: lines }

    Repeater {
        id: shownLines
        model: lines

        SettingChoice {
            id: line

            required property string name
            readonly property var modelData: page.logins.found?.find(one => one.name === name)
                ?? ({ name: "", title: "", command: "", icon: "", picture: "", on: false, lost: "", portal: "",
                    own: false, line: "" })

            page: page
            setting: "login-" + modelData.name
            label: modelData.title
            fullName: qsTr("%1 at login").arg(modelData.title)
            words: qsTr("start autostart")
            chosen: modelData.on
            ask: on => page.loginAsked(line.modelData.name, on)

            Button {
                id: changing
                objectName: "change-" + line.modelData.name
                visible: !!line.modelData.own
                enabled: !page.logins.busy
                text: qsTr("Change...")
                pixels: line.page.pixels
                onClicked: {
                    page.asker = changing;
                    page.commandRequested(line.modelData);
                }
            }

            Button {
                objectName: "delete-" + line.modelData.name
                visible: !!line.modelData.own
                enabled: !page.logins.busy
                text: qsTr("Delete")
                pixels: line.page.pixels
                onClicked: {
                    page.doomed = line.modelData.name;
                    page.deleteRequested(line.modelData);
                }
            }

            height: run.y + run.height + (remark.visible ? remark.height : 0) + 2

            // Below the buttons and not beside them: what is run.
            Item {
                id: run
                parent: line
                x: line.page.labelWidth
                // Clear of the line under a button, and below the buttons where they take more than one row.
                y: Math.max(line.page.lineHeight, line.rows) + 6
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
                    // One's own is shown as it was typed, where it can be typed at all.
                    text: line.modelData.own && line.modelData.line || line.modelData.command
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

    Flow {
        width: page.width
        spacing: 10

        Button {
            id: addProgram
            objectName: "addLogin"
            text: qsTr("Add a program...")
            enabled: !!page.logins.found && !page.logins.busy
            pixels: page.pixels
            onClicked: page.addRequested()
        }

        Button {
            id: addCommand
            objectName: "addCommand"
            text: qsTr("Add a command...")
            enabled: addProgram.enabled
            pixels: page.pixels
            onClicked: {
                page.asker = addCommand;
                page.commandRequested(null);
            }
        }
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
        text: qsTr("A switch, a change or a deletion holds at once, and Cancel does not take it back. "
            + "It counts from the next login.")
        wrapMode: Text.Wrap
    }
}
