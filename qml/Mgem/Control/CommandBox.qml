// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! The box for a command that is to start at login: a new one, or one of one's own that is changed. */
StepPanel {
    id: box

    /*! The programs, with the functions of LoginPrograms, its busy and trouble, and its signal done. */
    required property var logins
    /*! The program that is changed, in the form of one of LoginPrograms, or null for a new command. */
    property var program: null

    /*! The box is to be closed: it was cancelled, or what it sent was done. */
    signal ended

    // Why the last try was not taken.
    property string why
    // Whether something was sent from here that has not been answered. Other changes end too.
    property bool sent: false
    // One whose command cannot be typed here has only its name to change.
    readonly property bool typable: !program || program.line !== ""

    lines: [{ name: "", detail: program ? qsTr("What starts at login can be changed here.")
        : qsTr("A command of your own, to start at login.") }]
    fields: [{ id: "name", name: qsTr("Name"), text: program?.title ?? "" }]
        .concat(typable ? [{ id: "command", name: qsTr("Command"), text: program?.line ?? "" }] : [])
    words: why || (typable ? qsTr("Type the command as in a terminal. Pipes, && and $NAMES do not work here; "
        + "put those in a script.") : qsTr("Its command cannot be typed here, so only the name can be changed."))
    wrong: why !== ""
    actions: [{ id: "cancel", name: qsTr("Cancel") },
        { id: "keep", name: program ? qsTr("Change") : qsTr("Add"), primary: true,
            off: logins.busy || !(entries.name ?? "").trim() || typable && !(entries.command ?? "").trim() }]
    onActed: id => {
        if (id === "cancel") {
            ended();
            return;
        }
        sent = true;
        if (program)
            logins.change(program, entries.name, entries.command ?? "");
        else
            logins.addCommand(entries.name, entries.command);
    }
    Component.onCompleted: begin()

    Connections {
        target: box.logins
        function onDone(why) {
            if (!box.sent)
                return;
            box.sent = false;
            if (why === "") {
                box.ended();
            } else {
                box.why = why;
                box.logins.trouble = "";
            }
        }
    }
}
