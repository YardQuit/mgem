// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Menus
import Mgem.Toolkit

/*!
    A window with a terminal. The program in it starts with the window. Before the window closes while a program
    runs, it asks.
*/
FrameWindow {
    id: window

    /*! The program and its arguments, or empty for the person's shell. */
    property var command: []
    /*! The folder it starts in. */
    property string folder: "/"
    /*! The 16 colours that programs choose from. */
    property alias colours: terminal.colours

    /*! The font of the terminal and its size in pixels. */
    property alias fontFamily: terminal.fontFamily
    property alias fontSize: terminal.fontSize

    /*! A title that stays whatever the program says, or empty for the program's. */
    property string name: ""
    /*! Whether the title says so while ssh is in front, and to which computer. */
    property bool remoteTag: true
    /*! Whether the window stays when the program has ended, to show what it printed. */
    property bool hold: false

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu, editMenu]

    /*! The window is done: closed, or its program has ended. */
    signal finished
    /*! The window cannot be drawn, for \a reason, and nothing was started in it. */
    signal undrawable(string reason)
    /*! Another window was asked for. */
    signal anotherAsked

    title: (name || terminal.title || qsTr("Terminal")) + (ended ? " " + qsTr("(ended)") : "")
    tag: remoteTag && !ended ? terminal.remote : ""
    flickable: scroll
    implicitWidth: Math.ceil(80 * terminal.cell.width) + 2 * terminal.margin + 21
    implicitHeight: Math.ceil(24 * terminal.cell.height) + 2 * terminal.margin + Theme.fontSize + 35
    onCloseRequested: leave()
    // Closed from outside, such as by a key of the desktop.
    // It is gone then, though its property says otherwise, and comes back when it has to ask.
    onClosed: {
        visible = false;
        Qt.callLater(leave);
    }

    /*! Closes the window, and asks first when that would end a program. */
    function leave() {
        const name = terminal.running();
        if (name === null)
            return finished();
        visible = true;
        closing.text = (name ? qsTr("\"%1\" is still running.").arg(name) : qsTr("A program is still running."))
            + "\n\n" + qsTr("It ends if the window is closed, and what it has not saved is lost.");
        closing.visible = true;
    }

    property bool ended: false

    // Only counts rows for the scroll bar. The terminal draws those in view, wherever that is among very many.
    Flickable {
        id: scroll
        anchors.fill: terminal
        interactive: false
        contentHeight: height + (terminal.totalRows - terminal.visibleRows) * terminal.cell.height
        onContentYChanged: terminal.firstRow = contentY / terminal.cell.height
    }

    Rectangle {
        anchors.fill: parent
        color: terminal.background
    }

    Terminal {
        id: terminal
        // As much as kitty has with MGEM's settings.
        readonly property real margin: window.pixels.snap(6)
        x: margin
        y: margin
        width: parent.width - 2 * margin
        height: parent.height - 2 * margin
        focus: true
        visible: failure.text === ""
        fontFamily: Theme.fontFamily
        fontSize: Theme.fontSize
        foreground: Theme.ink
        background: Theme.paper
        onViewChanged: {
            if (Math.round(scroll.contentY / cell.height) !== firstRow)
                scroll.contentY = firstRow * cell.height;
        }
        onUndrawable: reason => window.undrawable(reason)
        onPasteRefused: question.visible = true
        onFinished: (status, problem) => {
            closing.visible = false;
            if (problem)
                failure.text = qsTr("The program could not be started: %1").arg(problem);
            else if (window.hold)
                window.ended = true;
            else
                window.finished();
        }
        Component.onCompleted: start(window.command, window.folder)
    }

    AppMenu {
        id: fileMenu
        title: qsTr("File")

        MenuItem { text: qsTr("New window"); keys: "Shift+^N"; onTriggered: window.anotherAsked() }
        MenuItem { line: true }
        MenuItem { text: qsTr("Close"); keys: "Shift+^W"; onTriggered: window.leave() }
    }

    AppMenu {
        id: editMenu
        title: qsTr("Edit")

        MenuItem { text: qsTr("Copy"); keys: "Shift+^C"; onTriggered: terminal.copy() }
        MenuItem { text: qsTr("Paste"); keys: "Shift+^V"; onTriggered: terminal.paste() }
        MenuItem { text: qsTr("Select all"); keys: "Shift+^A"; onTriggered: terminal.selectAll() }
    }

    Shortcut { sequence: "Ctrl+Shift+N"; onActivated: window.anotherAsked() }
    Shortcut { sequence: "Ctrl+Shift+C"; onActivated: terminal.copy() }
    Shortcut { sequence: "Ctrl+Shift+V"; onActivated: terminal.paste() }
    Shortcut { sequence: "Shift+Ins"; onActivated: terminal.paste(true) }
    Shortcut { sequence: "Ctrl+Shift+A"; onActivated: terminal.selectAll() }
    Shortcut { sequence: "Ctrl+Shift+W"; onActivated: window.leave() }
    Shortcut { sequence: "Shift+PgUp"; onActivated: terminal.scrollBy(1 - terminal.visibleRows) }
    Shortcut { sequence: "Shift+PgDown"; onActivated: terminal.scrollBy(terminal.visibleRows - 1) }

    Question {
        id: question
        parentWindow: window
        title: qsTr("Paste")
        text: qsTr("The text on the clipboard has several lines or hidden signs. "
            + "Pasted here, it can run commands at once.")
        answer: qsTr("Paste")
        onAnswered: terminal.pasteAnyway()
    }

    Question {
        id: closing
        parentWindow: window
        title: qsTr("Close the terminal")
        answer: qsTr("Close")
        onAnswered: window.finished()
    }

    Label {
        id: failure
        anchors.fill: terminal
        wrapMode: Text.Wrap
    }
}
