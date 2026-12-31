// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*!
    The widths of a layout as numbers to type, with the height of the chosen window where another is above or below it,
    and buttons for one place more or less and for equal parts.
*/
Flow {
    id: row

    /*! The layout before what is being changed. */
    property var layout: ({ widths: [] })
    /*! The layout as it is shown, which differs while something is being changed. */
    property var shown: layout
    /*! The number of the chosen window. */
    property int chosen: 0
    property PixelGrid pixels: PixelGrid {}
    /*! The place whose number is being typed, the one after the last place for the height, or -1. */
    property int typing: -1
    /*! The number before the typing, and the least and the most that it can be. */
    readonly property var limits: typing < 0 ? { was: 0, least: 0, most: 0 }
        : typing < widths.length
        ? { was: widths[typing], least: StripLayouts.least, most: StripLayouts.largest(widths) }
        : { was: heightIn(layout), least: StripLayouts.leastHeight, most: StripLayouts.highest(layout, chosen) }

    /*! With what has been typed so far the layout would be this one. It is null for what is no number. */
    signal tried(layout: var)
    /*! This layout is wanted. */
    signal wanted(layout: var)

    readonly property var widths: layout.widths
    readonly property bool joins: StripLayouts.joins(shown, chosen)

    function heightIn(layout: var): int {
        return StripLayouts.windowsOf(layout)[chosen]?.height ?? 0;
    }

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

    // The layout with a number that was typed, or null.
    function read(place: int, text: string): var {
        if (!/^\s*\d{1,3}\s*%?\s*$/.test(text))
            return null;
        return place < widths.length ? StripLayouts.edited(layout, StripLayouts.resized(widths, place, parseInt(text)))
            : StripLayouts.raised(layout, chosen, parseInt(text));
    }

    function want(widths: var) {
        wanted(StripLayouts.edited(layout, widths));
    }

    spacing: 12

    Repeater {
        id: numbers
        model: row.shown.widths.length + (row.joins ? 1 : 0)
        Column {
            id: number
            required property int index
            readonly property bool high: index >= row.shown.widths.length
            readonly property string window: StripLayouts.windowsOf(row.shown)[row.chosen]?.name ?? ""
            readonly property int value: high ? row.heightIn(row.shown) : row.shown.widths[index] ?? 0

            function show() {
                box.text = String(value);
            }

            // Takes what was typed. A number out of the limits becomes the nearest.
            function take() {
                if (row.typing !== index)
                    return;
                const next = row.read(index, box.text);
                row.typing = -1;
                row.wanted(next ?? row.layout);
                show();
            }

            onValueChanged: if (row.typing !== index) show()
            Component.onCompleted: show()

            spacing: 3
            Label {
                text: number.high ? qsTr("Height %1").arg(number.window) : qsTr("Place %1").arg(number.index + 1)
                color: Theme.dim
                font.pixelSize: Theme.smallFontSize
            }
            Row {
                spacing: 4
                TextBox {
                    id: box
                    objectName: number.high ? "height" : "width" + number.index
                    width: row.pixels.snap(Theme.fontSize * 2.6 + 14)
                    label: number.high ? qsTr("Height of %1 in percent").arg(number.window)
                        : qsTr("Width of place %1 in percent").arg(number.index + 1)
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
        enabled: StripLayouts.windowsOf(row.layout).length < StripLayouts.places
        onClicked: row.want(StripLayouts.widened(row.widths))
    }
    PlaceButton {
        name: "less"
        text: "-"
        label: qsTr("One place less")
        enabled: row.widths.length > 1
        onClicked: row.want(StripLayouts.narrowed(row.widths))
    }
    PlaceButton {
        name: "equal"
        text: qsTr("Equal parts")
        label: text
        enabled: String(row.widths) !== String(StripLayouts.equal(row.widths.length))
        onClicked: row.want(StripLayouts.equal(row.widths.length))
    }
}
