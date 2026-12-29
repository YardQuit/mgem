// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*!
    A window with a terminal. The program in it starts with the window. Font and size are those of the Theme.
*/
FrameWindow {
    id: window

    /*! The program and its arguments, or empty for the person's shell. */
    property var command: []
    /*! The folder it starts in. */
    property string folder: "/"
    /*! The 16 colours that programs choose from. */
    property alias palette: terminal.palette

    /*! The window is done: closed, or its program has ended. */
    signal finished

    title: terminal.title || qsTr("Terminal")
    flickable: scroll
    implicitWidth: Math.ceil(80 * terminal.cell.width) + 2 * terminal.margin + 21
    implicitHeight: Math.ceil(24 * terminal.cell.height) + 2 * terminal.margin + Theme.fontSize + 35
    onCloseRequested: finished()
    onClosed: finished()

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
        onPasteRefused: question.visible = true
        onFinished: (status, problem) => {
            if (!problem)
                return window.finished();
            failure.text = qsTr("The program could not be started: %1").arg(problem);
        }
        Component.onCompleted: start(window.command, window.folder)
    }

    Shortcut { sequence: "Ctrl+Shift+C"; onActivated: terminal.copy() }
    Shortcut { sequence: "Ctrl+Shift+V"; onActivated: terminal.paste() }
    Shortcut { sequence: "Shift+PgUp"; onActivated: terminal.scrollBy(1 - terminal.visibleRows) }
    Shortcut { sequence: "Shift+PgDown"; onActivated: terminal.scrollBy(terminal.visibleRows - 1) }

    Question {
        id: question
        title: qsTr("Paste")
        text: qsTr("The text on the clipboard has several lines or hidden signs. "
            + "Pasted here, it can run commands at once.")
        answer: qsTr("Paste")
        onAnswered: terminal.paste(true)
    }

    Label {
        id: failure
        anchors.fill: terminal
        wrapMode: Text.Wrap
    }
}
