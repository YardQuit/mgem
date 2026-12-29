// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Effects
import Quickshell
import Mgem.Toolkit

/*! A slider for the volume, hanging from its text in the menu bar, which closes it for a click elsewhere. */
PopupWindow {
    id: popup

    /*! What is set, in the form that Sound has it, or null. */
    property var entry: null

    /*! The \c volume or \c muted of \l entry was asked for. */
    signal asked(changes: var)

    /*! What takes the keys, for the menu bar that passes them on. */
    readonly property Item keyTarget: slider
    readonly property PixelGrid pixels: PixelGrid { ratio: popup.devicePixelRatio }
    // Space around it for its shadow.
    readonly property int room: 30

    /*! Opens it hanging from the lower edge of \a item. */
    function openUnder(item: Item) {
        const window = item.Window.contentItem, place = item.mapToItem(window, 0, 0);
        // The bar makes its texts anew when one changes, so it cannot hang from the text itself.
        anchor.item = window;
        // Its middle is under the middle of the text, where the screen has room for that.
        anchor.rect.x = Math.round(place.x + (item.width - implicitWidth) / 2);
        anchor.rect.y = Math.round(place.y + item.height);
        visible = true;
    }

    function close() {
        visible = false;
    }

    // Without sound there is nothing to set.
    onEntryChanged: if (!entry) close()

    anchor.edges: Edges.Top | Edges.Left
    anchor.gravity: Edges.Bottom | Edges.Right
    anchor.adjustment: PopupAdjustment.SlideX
    color: "transparent"
    implicitWidth: sheet.width + 2 * room
    implicitHeight: sheet.height + room
    mask: Region { item: sheet }

    RectangularShadow {
        anchors.fill: sheet
        radius: Theme.corner
        offset.y: 8
        blur: 20
        color: Qt.rgba(0, 0, 0, Theme.shadow)
    }

    Rectangle {
        id: sheet
        x: popup.room
        width: popup.pixels.snap(Theme.barFontSize * 24)
        height: popup.pixels.snap(mute.implicitHeight + 20)
        radius: Theme.corner
        color: Theme.paper
        border.width: popup.pixels.line
        border.color: Theme.ink

        Slider {
            id: slider
            objectName: "volume"
            x: 12
            y: popup.pixels.snap((parent.height - height) / 2)
            width: amount.x - x - 6
            label: qsTr("Volume")
            value: Math.min(to, Math.round(popup.entry?.volume ?? 0))
            pixels: popup.pixels
            onMoved: value => popup.asked({ volume: value })
            Keys.onEscapePressed: popup.close()
            Keys.onReturnPressed: popup.close()
        }

        Label {
            id: amount
            x: mute.x - width - 10
            y: popup.pixels.snap((parent.height - height) / 2)
            width: popup.pixels.snap(Theme.barFontSize * 3)
            font.family: Theme.barFontFamily
            font.pixelSize: Theme.barFontSize
            horizontalAlignment: Text.AlignRight
            text: Math.round(popup.entry?.volume ?? 0) + "%"
        }

        Button {
            id: mute
            objectName: "mute"
            x: popup.pixels.snap(parent.width - width - 12)
            y: popup.pixels.snap((parent.height - height) / 2)
            text: qsTr("Mute")
            fontFamily: Theme.barFontFamily
            fontSize: Theme.barFontSize
            checked: popup.entry?.muted ?? false
            pixels: popup.pixels
            onClicked: popup.asked({ muted: !checked })
        }
    }
}
