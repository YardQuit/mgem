// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! What stands in a section for a program with a window of its own: what it does, and a button that opens it. */
Page {
    id: part

    /*! The program, as Tools has it. */
    required property var tool

    /*! The program is to be opened. */
    signal asked

    title: tool.name

    Item {
        width: part.width
        height: Math.max(says.height, open.height + 4)

        Label {
            id: says
            y: part.pixels.snap((parent.height - height) / 2)
            width: open.x - 14
            text: part.tool.about ?? ""
            wrapMode: Text.Wrap
        }

        Button {
            id: open
            objectName: part.tool.program
            x: parent.width - width - 3
            y: part.pixels.snap((parent.height - height) / 2)
            text: qsTr("Open...")
            pixels: part.pixels
            Accessible.name: qsTr("Open %1").arg(part.tool.name)
            onClicked: part.asked()
        }
    }
}
