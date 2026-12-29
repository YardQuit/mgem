// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

/*! Names at the left and what is known of each at the right. */
Column {
    id: rows

    /*! Each with a \c name, a \c value and a \c key. A row is found as "fact-" and its key. */
    property var facts: []
    /*! Where the values begin. */
    property real labelWidth: pixels.snap(Theme.fontSize * 9)
    /*! The pixels of the screen. */
    property PixelGrid pixels: PixelGrid {}

    Repeater {
        model: rows.facts

        Item {
            id: row
            required property var modelData
            width: rows.width
            height: rows.pixels.snap(Math.max(name.height, value.height))
            Label { id: name; text: row.modelData.name }
            Label {
                id: value
                objectName: "fact-" + row.modelData.key
                x: rows.labelWidth
                width: parent.width - x
                text: row.modelData.value
                wrapMode: Text.Wrap
            }
        }
    }
}
