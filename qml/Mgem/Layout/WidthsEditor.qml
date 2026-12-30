// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*!
    A layout drawn large: the screen, the windows on it and a grip on each border between two. A grip is dragged, or
    moved with Left and Right when it has the keyboard. It only says what was asked for.
*/
Item {
    id: editor

    /*! The widths, in percents. */
    property var widths: []
    /*! The colour of the desk. */
    property color desk
    property PixelGrid pixels: PixelGrid {}

    /*! A border is being dragged, and the widths would be these. */
    signal tried(widths: var)
    /*! These widths are wanted. */
    signal wanted(widths: var)

    // Where a place begins, and the end of the last one.
    function edge(place: int): real {
        return pixels.snap(width * widths.slice(0, place).reduce((all, one) => all + one, 0) / 100);
    }

    Rectangle {
        anchors.fill: parent
        color: editor.desk
        border.width: editor.pixels.line
        border.color: Theme.ink
    }

    Repeater {
        model: editor.widths.length
        Rectangle {
            id: place
            required property int index
            x: editor.edge(index) + editor.pixels.snap(4)
            y: editor.pixels.snap(6)
            width: editor.edge(index + 1) - editor.pixels.snap(4) - x
            height: editor.height - 2 * y
            radius: Math.min(Theme.corner, width / 3)
            color: Theme.paper
            border.width: editor.pixels.line
            border.color: Theme.ink

            TitleBand {
                objectName: "title" + place.index
                x: editor.pixels.snap(8)
                y: editor.pixels.snap((title.y - height) / 2)
                width: parent.width - 2 * x
                visible: width > Theme.fontSize * 1.5
                // The first one is drawn as the window in use.
                style: "lines"
                focused: place.index === 0 && width > Theme.fontSize * 3
                title: String(place.index + 1)
                pixels: editor.pixels
            }
            Rectangle {
                id: title
                y: editor.pixels.snap(Theme.fontSize + 14)
                width: parent.width
                height: editor.pixels.line
                color: Theme.ink
            }
            Label {
                readonly property int part: editor.widths[place.index] ?? 0
                readonly property bool narrow: parent.width < Theme.fontSize * 5
                x: editor.pixels.snap((parent.width - width) / 2)
                y: editor.pixels.snap((parent.height + title.y - height) / 2)
                text: narrow ? part : part + "%"
                font.pixelSize: narrow ? Theme.smallFontSize : Math.round(Theme.fontSize * 1.6)
            }
        }
    }

    Repeater {
        model: Math.max(0, editor.widths.length - 1)
        Item {
            id: grip
            required property int index
            readonly property bool held: area.pressed || activeFocus

            function ask(widths: var) {
                if (String(widths) !== String(editor.widths))
                    editor.wanted(widths);
            }

            objectName: "grip" + index
            x: editor.edge(index + 1) - editor.pixels.snap(6)
            y: editor.pixels.snap((editor.height + Theme.fontSize + 14 - height) / 2)
            width: editor.pixels.snap(12)
            height: editor.pixels.snap(44)
            activeFocusOnTab: true

            Accessible.role: Accessible.Slider
            Accessible.name: qsTr("Border between %1 and %2").arg(index + 1).arg(index + 2)
            Accessible.focusable: true
            Accessible.onIncreaseAction: ask(StripLayouts.dragged(editor.widths, index, 1))
            Accessible.onDecreaseAction: ask(StripLayouts.dragged(editor.widths, index, -1))
            Keys.onLeftPressed: ask(StripLayouts.dragged(editor.widths, index, -1))
            Keys.onRightPressed: ask(StripLayouts.dragged(editor.widths, index, 1))

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: grip.held ? Theme.ink : Theme.paper
                border.width: editor.pixels.line
                border.color: Theme.ink
                Repeater {
                    model: 2
                    Rectangle {
                        required property int index
                        x: editor.pixels.snap(4 + 3 * index)
                        y: editor.pixels.snap(13)
                        width: editor.pixels.line
                        height: grip.height - 2 * y
                        color: grip.held ? Theme.paper : Theme.ink
                    }
                }
            }
            MouseArea {
                id: area
                // The widths when the border was taken hold of, and where that was.
                property var before: []
                property real from: 0

                anchors.fill: parent
                anchors.margins: -3
                preventStealing: true
                cursorShape: Qt.SplitHCursor
                onPressed: mouse => {
                    grip.forceActiveFocus();
                    before = editor.widths;
                    from = mapToItem(editor, mouse.x, 0).x;
                }
                onPositionChanged: mouse => editor.tried(StripLayouts.dragged(before, grip.index,
                    (mapToItem(editor, mouse.x, 0).x - from) / editor.width * 100))
                onReleased: editor.wanted(editor.widths)
                onCanceled: editor.tried(null)
            }
        }
    }
}
