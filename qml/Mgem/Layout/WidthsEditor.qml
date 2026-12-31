// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*!
    A layout drawn large: the screen, the windows on it with their programs, and a grip on each border between two. A
    grip is dragged, or moved with Left and Right when it has the keyboard. The picture itself takes the keyboard after
    them: Left and Right choose a window, Return asks for its program. It only says what was asked for.
*/
Item {
    id: editor

    /*! The widths, in percents. */
    property var widths: []
    /*! What is known of the program of each place, in the form that LayoutWindow.programs has. */
    property var programs: []
    /*! The chosen place, which is drawn as the window in use. */
    property int chosen: 0
    /*! The colour of the desk. */
    property color desk
    property PixelGrid pixels: PixelGrid {}

    /*! A border is being dragged, and the widths would be these. */
    signal tried(widths: var)
    /*! These widths are wanted. */
    signal wanted(widths: var)
    /*! Another \a place was chosen. */
    signal picked(place: int)
    /*! The program of the chosen place is to be changed. */
    signal asked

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
            readonly property var program: editor.programs[index] ?? null
            // Whether the program has room under the number.
            readonly property bool roomy: height - title.y > number.height + icon.height + 14
            x: editor.edge(index) + editor.pixels.snap(4)
            y: editor.pixels.snap(6)
            width: editor.edge(index + 1) - editor.pixels.snap(4) - x
            height: editor.height - 2 * y
            radius: Math.min(Theme.corner, width / 3)
            color: Theme.paper
            border.width: editor.pixels.line
            border.color: Theme.ink

            MouseArea {
                anchors.fill: parent
                onClicked: {
                    windows.forceActiveFocus();
                    editor.picked(place.index);
                }
                onDoubleClicked: editor.asked()
            }
            TitleBand {
                objectName: "title" + place.index
                x: editor.pixels.snap(8)
                y: editor.pixels.snap((title.y - height) / 2)
                width: parent.width - 2 * x
                visible: width > Theme.fontSize * 1.5
                style: "lines"
                focused: place.index === editor.chosen && width > Theme.fontSize * 3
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
                id: number
                readonly property int part: editor.widths[place.index] ?? 0
                readonly property bool narrow: parent.width < Theme.fontSize * 5
                x: editor.pixels.snap((parent.width - width) / 2)
                y: editor.pixels.snap((parent.height + title.y - height
                    - (place.program !== null && place.roomy ? icon.height + 6 : 0)) / 2)
                text: narrow ? part : part + "%"
                font.pixelSize: narrow ? Theme.smallFontSize : Math.round(Theme.fontSize * 1.6)
            }
            // The program, as far as there is room. The row under the picture has it in full.
            Icon {
                id: icon
                visible: place.program !== null && place.program.icon !== "" && place.roomy && parent.width > width + 6
                x: editor.pixels.snap(name.visible ? name.x - width - 6 : (parent.width - width) / 2)
                y: editor.pixels.snap(number.y + number.height + 6)
                size: 24
                name: place.program?.icon ?? ""
                picture: place.program?.picture ?? ""
                ratio: editor.pixels.ratio
            }
            Label {
                id: name
                objectName: "name" + place.index
                // Between the grips at both sides, with the icon before it.
                readonly property real beside: icon.visible ? icon.width + 6 : 0
                readonly property real room: parent.width - 24 - beside
                visible: text !== "" && place.roomy && room > Theme.fontSize * 2
                x: editor.pixels.snap((parent.width - width + beside) / 2)
                y: editor.pixels.snap(number.y + number.height + 6 + (icon.height - height) / 2)
                width: Math.min(implicitWidth, room)
                elide: Text.ElideRight
                color: place.program?.missing ? Theme.warning : Theme.ink
                text: place.program?.name ?? ""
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
            z: 1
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
    Item {
        id: windows
        objectName: "windows"
        anchors.fill: parent
        activeFocusOnTab: true
        Accessible.role: Accessible.List
        Accessible.name: qsTr("Place %1, %2").arg(editor.chosen + 1)
            .arg(editor.programs[editor.chosen]?.name ?? qsTr("No program"))
        Accessible.focusable: true
        Keys.onLeftPressed: editor.picked(Math.max(0, editor.chosen - 1))
        Keys.onRightPressed: editor.picked(Math.min(editor.widths.length - 1, editor.chosen + 1))
        Keys.onReturnPressed: editor.asked()
        Keys.onEnterPressed: editor.asked()
        Keys.onSpacePressed: editor.asked()

        // Around the chosen window while the keyboard is here.
        Rectangle {
            visible: windows.activeFocus
            x: editor.edge(editor.chosen) + editor.pixels.snap(1)
            y: editor.pixels.snap(3)
            width: editor.edge(editor.chosen + 1) - editor.pixels.snap(1) - x
            height: parent.height - 2 * y
            radius: Theme.corner + 3
            color: "transparent"
            border.width: 2 * editor.pixels.line
            border.color: Theme.ink
        }
    }
}
