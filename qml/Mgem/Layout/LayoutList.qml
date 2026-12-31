// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit

/*! The saved layouts below each other, each with a small picture of its windows. The arrows choose another. */
ListView {
    id: list

    /*! The layouts, as the settings have them. */
    property var layouts: []
    /*! The name of the chosen one. */
    property string chosen
    /*! Whether the chosen one has changes that are not saved. */
    property bool changed: false
    /*! The colour of the desk in the pictures. */
    property color desk
    property PixelGrid pixels: PixelGrid {}

    /*! Another one was chosen, by its name. */
    signal picked(name: string)

    // The part of the whole that some percents are together.
    function sum(percents: var): real {
        return percents.reduce((all, one) => all + one, 0) / 100;
    }

    function pick(index: int) {
        if (index >= 0 && index < layouts.length)
            picked(layouts[index].name);
    }

    /*! Chooses the one a page further down, or up with \a by -1. Returns whether there is another. */
    function page(by: int): bool {
        const next = PageKeys.further(currentIndex, by * PageKeys.rows(height, pixels.snap(Theme.fontSize * 2 + 24)),
            layouts.length);
        if (next < 0 || next === currentIndex)
            return false;
        pick(next);
        return true;
    }

    model: layouts.length
    currentIndex: layouts.findIndex(one => one.name === chosen)
    acceptedButtons: Qt.NoButton
    boundsBehavior: Flickable.StopAtBounds
    highlightMoveDuration: 0
    keyNavigationEnabled: false
    activeFocusOnTab: true
    clip: true

    Accessible.role: Accessible.List

    Keys.onUpPressed: pick(currentIndex - 1)
    Keys.onDownPressed: pick(currentIndex + 1)
    Keys.onPressed: event => {
        event.accepted = event.key === Qt.Key_Home || event.key === Qt.Key_End;
        if (event.accepted)
            pick(event.key === Qt.Key_Home ? 0 : layouts.length - 1);
    }

    delegate: Rectangle {
        id: row
        required property int index
        readonly property var layout: list.layouts[index] ?? { name: "", widths: [] }
        readonly property var windows: StripLayouts.windowsOf(layout)
        readonly property bool lit: ListView.isCurrentItem
        readonly property bool changed: lit && list.changed

        objectName: "layout" + index
        width: list.width
        height: list.pixels.snap(Theme.fontSize * 2 + 24)
        color: Theme.paper

        Accessible.role: Accessible.ListItem
        Accessible.name: [layout.name, StripLayouts.described(layout)].concat(changed ? qsTr("Not saved") : [])
            .join(", ")
        Accessible.selected: lit

        SelectionFill {
            anchors.fill: parent
            visible: row.lit
            pixels: list.pixels
        }

        // A screen with its windows. The lines are too close for the frame that real ones have.
        Rectangle {
            id: picture
            x: 14
            y: list.pixels.snap((row.height - height) / 2)
            width: list.pixels.snap(Theme.fontSize * 4)
            height: list.pixels.snap(Theme.fontSize * 2.3)
            color: list.desk
            border.width: list.pixels.line
            border.color: Theme.ink

            Repeater {
                model: row.windows.length
                Rectangle {
                    required property int index
                    readonly property var window: row.windows[index]
                    readonly property real from: list.sum(row.layout.widths.slice(0, window.place))
                    readonly property real above: list.sum(row.windows
                        .filter(one => one.place === window.place && one.row < window.row).map(one => one.height))
                    readonly property real room: picture.width - 2 * list.pixels.snap(2)
                    readonly property real high: picture.height - 2 * list.pixels.snap(3)
                    readonly property real gap: list.pixels.snap(row.layout.widths.length > 8 ? 0 : 1)
                    x: list.pixels.snap(2 + room * from) + gap
                    y: list.pixels.snap(3 + high * above) + (window.row > 0 ? list.pixels.snap(1) : 0)
                    width: list.pixels.snap(2 + room * (from + row.layout.widths[window.place] / 100)) - x - gap
                    height: list.pixels.snap(3 + high * (above + window.height / 100)) - y
                    radius: 2
                    color: Theme.paper
                    border.width: list.pixels.line
                    border.color: Theme.ink
                }
            }
        }
        Label {
            x: picture.x + picture.width + 16
            y: list.pixels.snap(row.height / 2 - height)
            width: parent.width - x - 14
            text: Listing.shown(row.layout.name)
            elide: Text.ElideMiddle
            color: row.lit ? Theme.accentInk : Theme.ink
        }
        Label {
            x: picture.x + picture.width + 16
            y: list.pixels.snap(row.height / 2 + 2)
            width: parent.width - x - 14
            text: row.changed ? qsTr("Not saved") : row.layout.widths.join("/") + "%"
            elide: Text.ElideRight
            font.pixelSize: Theme.smallFontSize
            color: row.lit ? Theme.accentInk : Theme.dim
        }
        MouseArea {
            anchors.fill: parent
            onClicked: {
                list.forceActiveFocus();
                list.pick(row.index);
            }
        }
    }
}
