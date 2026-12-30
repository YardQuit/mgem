// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Hyprland
import Mgem.Toolkit

/*! A small map of the screens. One is chosen with a click and moved by dragging it. */
Rectangle {
    id: map

    /*! The screens, as ScreenRules.connected returns them. */
    property var screens: []
    property int current: 0
    /*! The name of the main screen, which is marked. */
    property string main: ""
    property PixelGrid pixels: PixelGrid {}

    /*! The screen at \a index was clicked. */
    signal chosen(index: int)
    /*! The screen at \a index was let go at a place, in units of the desktop. */
    signal moved(index: int, x: real, y: real)

    readonly property var sizes: screens.map(screen => ScreenRules.sizeOf(screen, screen.wanted))
    readonly property real wide: Math.max(1, ...screens.map((screen, i) => (screen.wanted.x ?? 0) + sizes[i].width))
    readonly property real high: Math.max(1, ...screens.map((screen, i) => (screen.wanted.y ?? 0) + sizes[i].height))
    // There is room around them to put a screen at another side.
    readonly property real ratio: Math.min((width - 80) / wide, (height - 40) / high)

    color: Theme.paper
    border.width: pixels.line
    border.color: Theme.ink
    radius: 5
    clip: true

    Repeater {
        model: map.screens.length

        Rectangle {
            id: box
            required property int index
            readonly property var wanted: map.screens[index]?.wanted ?? ({})
            readonly property var size: map.sizes[index] ?? ({ width: 0, height: 0 })
            readonly property real homeX: (map.width - map.wide * map.ratio) / 2 + (wanted.x ?? 0) * map.ratio
            readonly property real homeY: (map.height - map.high * map.ratio) / 2 + (wanted.y ?? 0) * map.ratio
            readonly property bool lit: map.current === index

            objectName: "screen" + index
            x: map.pixels.snap(homeX + (area.dragging ? area.shiftX : 0))
            y: map.pixels.snap(homeY + (area.dragging ? area.shiftY : 0))
            z: lit ? 1 : 0
            width: map.pixels.snap(size.width * map.ratio)
            height: map.pixels.snap(size.height * map.ratio)
            visible: wanted.on === true || lit
            opacity: wanted.on ? 1 : 0.4
            color: Theme.paper
            border.width: map.pixels.line
            border.color: Theme.ink

            Accessible.role: Accessible.Button
            Accessible.name: map.screens[index]?.title ?? ""

            SelectionFill {
                anchors.fill: parent
                visible: box.lit
                pixels: map.pixels
                // Every screen has a line, so the chosen one's is thicker where the accent alone would not tell it.
                border.width: (Theme.accentFaint ? 3 : 1) * map.pixels.line
            }

            Label {
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 8)
                readonly property string name: map.screens[box.index]?.name ?? ""
                text: name === map.main ? qsTr("%1\nMain").arg(name) : name
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                color: box.lit ? Theme.accentInk : Theme.ink
            }

            MouseArea {
                id: area
                property real fromX: 0
                property real fromY: 0
                property real shiftX: 0
                property real shiftY: 0
                property bool dragging: false

                anchors.fill: parent
                preventStealing: true
                onPressed: mouse => {
                    const at = mapToItem(map, mouse.x, mouse.y);
                    fromX = at.x;
                    fromY = at.y;
                    shiftX = shiftY = 0;
                    map.chosen(box.index);
                }
                onPositionChanged: mouse => {
                    const at = mapToItem(map, mouse.x, mouse.y);
                    shiftX = at.x - fromX;
                    shiftY = at.y - fromY;
                    if (Math.abs(shiftX) + Math.abs(shiftY) > 4)
                        dragging = true;
                }
                onReleased: {
                    if (dragging)
                        map.moved(box.index, (box.wanted.x ?? 0) + shiftX / map.ratio,
                            (box.wanted.y ?? 0) + shiftY / map.ratio);
                    dragging = false;
                }
                onCanceled: dragging = false
            }
        }
    }
}
