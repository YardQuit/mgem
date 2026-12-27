// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A bar to find something in an Editor, and to put something else in its place. */
Rectangle {
    id: bar

    required property Editor editor
    /*! Whether there is a second row, to replace. */
    property bool replacing: false
    property PixelGrid pixels: PixelGrid {}

    /*! What came of it is to be told. */
    signal told(text: string)
    /*! It is done with. */
    signal finished

    /*! Takes the keyboard, with what was looked for last selected. */
    function takeFocus() {
        wanted.takeFocus();
        wanted.select(wanted.text.length);
    }

    function find(back: bool) {
        if (wanted.text !== "")
            told(editor.find(wanted.text, back) ? "" : qsTr("Not found."));
    }

    implicitHeight: rows.y + rows.height + 10
    color: Theme.paper

    Rectangle { width: parent.width; height: bar.pixels.line; color: Theme.ink }

    Column {
        id: rows
        x: 10
        y: 10
        width: parent.width - 20
        spacing: 8

        Row {
            spacing: 10
            TextBox {
                id: wanted
                objectName: "wanted"
                width: bar.pixels.snap(Math.min(320, rows.width - next.width - previous.width - 20))
                label: qsTr("Find")
                pixels: bar.pixels
                onAccepted: bar.find(false)
                Keys.onDownPressed: bar.find(false)
                Keys.onUpPressed: bar.find(true)
            }
            Button { id: next; objectName: "next"; text: qsTr("Next"); pixels: bar.pixels; onClicked: bar.find(false) }
            Button { id: previous; objectName: "previous"; text: qsTr("Previous"); pixels: bar.pixels; onClicked: bar.find(true) }
        }
        Row {
            spacing: 10
            visible: bar.replacing
            TextBox {
                id: other
                objectName: "other"
                width: wanted.width
                label: qsTr("Replace with")
                pixels: bar.pixels
                onAccepted: one.clicked()
            }
            Button {
                id: one
                objectName: "replace"
                text: qsTr("Replace")
                pixels: bar.pixels
                onClicked: bar.told(bar.editor.replace(wanted.text, other.text) ? "" : qsTr("Not found."))
            }
            Button {
                objectName: "all"
                text: qsTr("All")
                pixels: bar.pixels
                onClicked: bar.told(qsTr("%1 replaced.").arg(bar.editor.replaceAll(wanted.text, other.text)))
            }
        }
    }
}
