// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*!
    One page of a PDF: its picture, and marks on what is selected, what was found, what can be filled in and
    what becomes black.
*/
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
    /*! What was found, as such areas, and those of them that are the present place. */
    property var found: []
    property var present: []
    /*! What becomes black when the document is saved, as such areas. It can be read until then. */
    property var black: []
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
        model: page.black
        Mark { color: "#8c000000"; border.width: 1; border.color: "black" }
    }
    component Frame: Mark { color: "transparent"; border.width: 1; border.color: "black" }
    Repeater {
        model: page.found
        Frame {}
    }
    Repeater {
        model: page.present
        Frame { border.width: 3 }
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
