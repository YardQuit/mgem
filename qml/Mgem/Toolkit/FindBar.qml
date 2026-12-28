// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! A bar to find something in what a window shows. What is put in it comes below, as more rows. */
Rectangle {
    id: bar

    default property alias more: rows.data
    /*! What is looked for. */
    readonly property alias text: wanted.text
    /*! Whether the box has the keyboard. */
    readonly property alias typing: wanted.typing
    /*! Width of the box, for others below it. */
    readonly property alias boxWidth: wanted.width
    property PixelGrid pixels: PixelGrid {}

    /*! The next place with the text is to be found, or the one before with \a back. */
    signal sought(back: bool)

    /*! Takes the keyboard, with what was looked for last selected. */
    function takeFocus() {
        wanted.takeFocus();
        wanted.select(wanted.text.length);
    }

    function find(back: bool) {
        if (wanted.text !== "")
            sought(back);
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
    }
}
