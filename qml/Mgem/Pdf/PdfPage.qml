// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! One page of a PDF: its picture, and marks on what is selected, what was found and what can be filled in. */
Rectangle {
    id: page

    /*! The picture, a URI, or empty while it is drawn. */
    property string picture
    /*! Whether it could not be drawn. */
    property bool failed: false
    /*! Units of length to a point of the page. */
    required property real enlarged
    /*! What is selected, as areas [x, y, width, height] in points. */
    property var selected: []
    /*! What was found, as such areas, and which of them is the present one. */
    property var found: []
    property int present: -1
    /*! What can be filled in, as such areas. */
    property var fields: []
    property PixelGrid pixels: PixelGrid {}

    // Paper is white in every theme, as what is printed on it was made for that.
    color: "white"

    component Mark: Rectangle {
        required property var modelData
        x: modelData[0] * page.enlarged
        y: modelData[1] * page.enlarged
        width: modelData[2] * page.enlarged
        height: modelData[3] * page.enlarged
    }

    Image {
        id: image
        anchors.fill: parent
        asynchronous: true
        cache: false
        retainWhileLoading: true
        // The one before stays until there is another.
        Binding on source {
            when: page.picture !== ""
            value: page.picture
            restoreMode: Binding.RestoreNone
        }
    }

    Repeater {
        model: page.fields
        Mark { color: "#285078b4" }
    }
    Repeater {
        model: page.found
        Mark {
            required property int index
            color: "transparent"
            border.width: index === page.present ? 3 : 1
            border.color: "black"
        }
    }
    Repeater {
        model: page.selected
        Mark { color: "#5078b4ff" }
    }

    Label {
        anchors.centerIn: parent
        width: Math.min(implicitWidth, parent.width - 24)
        visible: page.failed
        color: "black"
        text: qsTr("This page cannot be shown.")
        wrapMode: Text.Wrap
    }

    // The line around it, outside of the paper.
    Rectangle {
        anchors.fill: parent
        anchors.margins: -page.pixels.line
        color: "transparent"
        border.width: page.pixels.line
        border.color: Theme.ink
    }
}
