// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import "Places.js" as Places

/*!
    The frame of a window: title, info line, scroll bars and sizer around the
    contents. How much of it is shown depends on its \l form.

    The frame only says what was asked for. FrameWindow carries it out.
*/
Item {
    id: frame

    enum Form {
        /*! Desktop mode: title, info line, scroll bars and sizer. */
        Full,
        /*! Strip mode: title and info line. */
        Slim,
        /*! Grid mode: title only. */
        Thin,
        /*! Strip and Grid without title bars: contents only. */
        Clean,
        /*! Calculator, clock and other small windows: title with a close box. */
        Accessory
    }

    /*! What is shown inside the frame. */
    default property alias contents: view.data
    property int form: Frame.Full
    property string title
    /*! Text of the line under the title. Without text there is no line. */
    property string info
    /*! Whether the window looks like the active one. */
    property bool focused: true
    /*! What the scroll bars scroll, usually the view among the contents. */
    property Flickable flickable: null
    /*! Screen pixels to one unit of length. */
    property real ratio: 1
    /*! Whether there is a close box, in the forms that have one. */
    property bool closable: true
    /*! Whether an accessory has a sizer. The full form always has one. */
    property bool resizable: false
    /*! Whether the frame draws the window's outer line. False where the compositor draws one. */
    property bool outlined: form !== Frame.Clean
    /*! Radius of the corners. The compositor cuts the contents to it. */
    property real corner: Theme.corner

    /*! The pixels of the screen the frame is on, for contents that draw lines. */
    readonly property PixelGrid pixels: PixelGrid { ratio: frame.ratio }

    /*! The close box was clicked, with Shift when the window is to go \a entirely and not only back. */
    signal closeRequested(entirely: bool)
    /*! The full box was clicked. */
    signal fullRequested
    /*! The title was dragged. */
    signal moveRequested
    /*! The sizer was dragged. */
    signal resizeRequested

    readonly property bool full: form === Frame.Full
    readonly property bool floats: full || form === Frame.Accessory
    readonly property bool inverted: focused && !floats
    readonly property real edge: outlined ? pixels.line : 0
    readonly property real barLength: pixels.snap(16)

    Rectangle {
        width: outline.width
        height: outline.height
        radius: frame.outlined ? frame.corner : 0
        color: Theme.paper
    }

    Item {
        id: inside
        x: frame.edge
        y: frame.edge
        width: outline.width - 2 * frame.edge
        height: outline.height - 2 * frame.edge

        Rectangle {
            id: titleBar

            readonly property color ink: frame.inverted ? Theme.paper : Theme.ink

            width: parent.width
            height: visible ? frame.pixels.snap(Theme.fontSize + 14) : 0
            visible: frame.form !== Frame.Clean
            topLeftRadius: frame.outlined ? Math.max(0, frame.corner - frame.edge) : 0
            topRightRadius: topLeftRadius
            color: frame.inverted ? Theme.ink : Theme.paper

            DragHandler {
                target: null
                enabled: frame.floats
                onActiveChanged: if (active) frame.moveRequested()
            }

            MarkButton {
                id: closeBox
                objectName: "closeBox"
                width: visible ? titleBar.height : 0
                height: titleBar.height - frame.pixels.line
                visible: frame.closable && frame.form !== Frame.Thin
                mark: "close"
                label: qsTr("Close")
                pixels: frame.pixels
                ink: titleBar.ink
                paper: titleBar.color
                onClicked: mouse => frame.closeRequested((mouse.modifiers & Qt.ShiftModifier) !== 0)
            }

            Item {
                id: middle
                x: closeBox.visible ? closeBox.width : frame.pixels.snap(10)
                y: frame.pixels.snap((titleBar.height - frame.pixels.line - height) / 2)
                width: parent.width - x - fullBox.width
                       - (frame.form === Frame.Accessory ? frame.pixels.snap(10) : 0)
                height: frame.pixels.snap(12) + frame.pixels.line

                Repeater {
                    model: frame.focused && frame.floats ? 4 : 0
                    Rectangle {
                        required property int index
                        y: frame.pixels.snap(index * 4)
                        width: middle.width
                        height: frame.pixels.line
                        color: Theme.ink
                    }
                }

                Rectangle {
                    x: frame.pixels.snap((middle.width - width) / 2)
                    width: Math.min(middle.width, frame.pixels.snap(Math.ceil(name.implicitWidth) + 25))
                    height: middle.height
                    visible: frame.title !== ""
                    color: titleBar.color

                    Label {
                        id: name
                        objectName: "titleText"
                        x: 12
                        y: frame.pixels.snap((parent.height - height) / 2)
                        width: parent.width - 24
                        text: frame.title
                        elide: Text.ElideMiddle
                        color: frame.focused ? titleBar.ink : Theme.dim
                        font.weight: frame.focused ? Font.DemiBold : Font.Normal
                    }
                }
            }

            MarkButton {
                id: fullBox
                objectName: "fullBox"
                x: parent.width - width
                width: visible ? titleBar.height : 0
                height: titleBar.height - frame.pixels.line
                visible: frame.full
                mark: "full"
                label: qsTr("Full size")
                pixels: frame.pixels
                onClicked: frame.fullRequested()
            }

            Rectangle {
                y: parent.height - height
                width: parent.width
                height: frame.pixels.line
                color: Theme.ink
            }
        }

        Item {
            id: infoLine
            objectName: "infoLine"
            y: titleBar.height
            width: parent.width
            height: visible ? frame.pixels.snap(Theme.smallFontSize + 12) : 0
            visible: frame.info !== "" && (frame.full || frame.form === Frame.Slim)

            Label {
                x: frame.pixels.snap(11)
                y: frame.pixels.snap((parent.height - frame.pixels.line - height) / 2)
                width: parent.width - 2 * x
                text: frame.info
                elide: Text.ElideRight
                font.pixelSize: Theme.smallFontSize
            }

            Rectangle {
                y: parent.height - height
                width: parent.width
                height: frame.pixels.line
                color: Theme.ink
            }
        }

        Item {
            id: view
            objectName: "view"
            y: infoLine.y + infoLine.height
            width: parent.width - (frame.full ? frame.barLength + frame.pixels.line : 0)
            height: parent.height - y - (frame.full ? frame.barLength + frame.pixels.line : 0)
            clip: true
        }

        Rectangle {
            x: view.width
            y: view.y
            width: frame.pixels.line
            height: view.height
            visible: frame.full
            color: Theme.ink
        }

        Rectangle {
            y: view.y + view.height
            width: parent.width
            height: frame.pixels.line
            visible: frame.full
            color: Theme.ink
        }

        ScrollBar {
            objectName: "verticalBar"
            readonly property real inset: overlay ? frame.pixels.snap(6) : 0
            x: parent.width - width
            // A thin bar is as long as what it scrolls, which can have something above or below it.
            readonly property bool beside: overlay && flickable !== null
            y: view.y + (beside ? Places.topIn(flickable, view) : 0) + inset
            width: overlay ? implicitWidth : frame.barLength
            height: (beside ? flickable.height : view.height) - 2 * inset
            overlay: !frame.full
            flickable: frame.flickable
            pixels: frame.pixels
        }

        ScrollBar {
            objectName: "horizontalBar"
            readonly property real inset: overlay ? frame.pixels.snap(6) : 0
            x: inset
            y: parent.height - height
            width: view.width - 2 * inset
            height: overlay ? implicitHeight : frame.barLength
            vertical: false
            overlay: !frame.full
            flickable: frame.flickable
            pixels: frame.pixels
        }

        MarkButton {
            objectName: "sizer"
            x: parent.width - width
            y: parent.height - height
            width: frame.barLength
            height: width
            visible: frame.full || frame.resizable && frame.form === Frame.Accessory
            mark: "size"
            label: qsTr("Change size")
            pixels: frame.pixels
            cursorShape: Qt.SizeFDiagCursor

            // The desktop takes the pointer and keeps the release. A handler gets over that; with
            // onPressed the button would count as held, and the next press would do nothing.
            DragHandler {
                target: null
                dragThreshold: 1
                onActiveChanged: if (active) frame.resizeRequested()
            }
        }
    }

    Rectangle {
        id: outline
        width: frame.pixels.snap(frame.width)
        height: frame.pixels.snap(frame.height)
        visible: frame.outlined
        radius: frame.corner
        color: "transparent"
        border.width: frame.pixels.line
        border.color: Theme.ink
    }
}
