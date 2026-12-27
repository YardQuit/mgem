// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A bar to find something in an Editor, and to put something else in its place. */
FindBar {
    id: bar

    required property Editor editor
    /*! Whether there is a second row, to replace. */
    property bool replacing: false

    /*! What came of it is to be told. */
    signal told(text: string)

    onSought: back => told(editor.find(text, back) ? "" : qsTr("Not found."))

    Row {
        spacing: 10
        visible: bar.replacing
        TextBox {
            id: other
            objectName: "other"
            width: bar.boxWidth
            label: qsTr("Replace with")
            pixels: bar.pixels
            onAccepted: one.clicked()
        }
        Button {
            id: one
            objectName: "replace"
            text: qsTr("Replace")
            pixels: bar.pixels
            onClicked: bar.told(bar.editor.replace(bar.text, other.text) ? "" : qsTr("Not found."))
        }
        Button {
            objectName: "all"
            text: qsTr("All")
            pixels: bar.pixels
            onClicked: bar.told(qsTr("%1 replaced.").arg(bar.editor.replaceAll(bar.text, other.text)))
        }
    }
}
