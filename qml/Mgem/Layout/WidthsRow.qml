// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*! The widths of a layout as numbers to type, and buttons for one place more or less and for equal parts. */
Flow {
    id: row

    /*! The widths as they are saved. */
    property var saved: []
    /*! The widths as they are shown, which differ while something is being changed. */
    property var widths: saved
    property PixelGrid pixels: PixelGrid {}
    /*! The place whose number is being typed, or -1. */
    property int typing: -1

    /*! With what has been typed so far the widths would be these. It is null for what is no number. */
    signal tried(widths: var)
    /*! These widths are wanted. */
    signal wanted(widths: var)

    /*! Puts the number back that is being typed. Returns whether there was one. */
    function undo(): bool {
        const was = typing;
        typing = -1;
        tried(null);
        numbers.itemAt(was)?.show();
        return was >= 0;
    }

    /*! Takes the number that is being typed, if there is one. */
    function settle() {
        numbers.itemAt(typing)?.take();
    }

    // The widths with a number that was typed, or null.
    function read(place: int, text: string): var {
        return /^\s*\d{1,3}\s*%?\s*$/.test(text) ? StripLayouts.resized(saved, place, parseInt(text)) : null;
    }

    spacing: 12

    Repeater {
        id: numbers
        model: row.widths.length
        Column {
            id: number
            required property int index
            readonly property int value: row.widths[index] ?? 0

            function show() {
                box.text = String(value);
            }

            // Takes what was typed. A number out of the limits becomes the nearest.
            function take() {
                if (row.typing !== index)
                    return;
                const next = row.read(index, box.text);
                row.typing = -1;
                row.wanted(next ?? row.saved);
                show();
            }

            onValueChanged: if (row.typing !== index) show()
            Component.onCompleted: show()

            spacing: 3
            Label {
                text: qsTr("Place %1").arg(number.index + 1)
                color: Theme.dim
                font.pixelSize: Theme.smallFontSize
            }
            Row {
                spacing: 4
                TextBox {
                    id: box
                    objectName: "width" + number.index
                    width: row.pixels.snap(Theme.fontSize * 2.6 + 14)
                    label: qsTr("Width of place %1 in percent").arg(number.index + 1)
                    pixels: row.pixels
                    onEdited: {
                        row.typing = number.index;
                        row.tried(row.read(number.index, text));
                    }
                    onAccepted: number.take()
                    onTypingChanged: if (!typing) number.take()
                }
                Label {
                    height: box.height
                    verticalAlignment: Text.AlignVCenter
                    text: "%"
                }
            }
        }
    }

    component PlaceButton: Item {
        id: place
        property alias text: button.text
        property alias label: button.label
        property alias name: button.objectName
        signal clicked
        width: button.width
        height: row.pixels.snap(Theme.smallFontSize * 1.4 + 3 + Theme.fontSize + 16)
        Button {
            id: button
            property string label
            y: parent.height - height - 1
            pixels: row.pixels
            enabled: place.enabled
            Accessible.name: label
            onClicked: place.clicked()
        }
    }

    PlaceButton {
        name: "more"
        text: "+"
        label: qsTr("One place more")
        enabled: row.saved.length < StripLayouts.places
        onClicked: row.wanted(StripLayouts.widened(row.saved))
    }
    PlaceButton {
        name: "less"
        text: "-"
        label: qsTr("One place less")
        enabled: row.saved.length > 1
        onClicked: row.wanted(StripLayouts.narrowed(row.saved))
    }
    PlaceButton {
        name: "equal"
        text: qsTr("Equal parts")
        label: text
        enabled: String(row.saved) !== String(StripLayouts.equal(row.saved.length))
        onClicked: row.wanted(StripLayouts.equal(row.saved.length))
    }
}
