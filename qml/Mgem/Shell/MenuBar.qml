// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*!
    The bar at the top of a screen: the names of the menus at the left, the
    workspaces and what the computer has to tell at the right. It draws and says what
    was asked for; BarWindow does the rest.
*/
Item {
    id: bar

    /*! The names of the menus. */
    property list<string> menus
    /*! Position of the menu that is open, or -1. */
    property int open: -1
    /*! The workspaces, each with a \c name and whether it is \c active. */
    property var workspaces: []
    /*!
        Short texts at the right, each with an \c id and a \c text. One can have an \c icon before the text, by its
        name, and is then \c spoken of in words. Those with neither text nor icon are left out.
    */
    property var cells: []
    /*! The \c id of the text from which something hangs now, or empty. */
    property string openCell
    /*! What else is in the bar, between the workspaces and the texts. */
    property alias extras: extras.data
    property PixelGrid pixels: PixelGrid {}

    /*! A menu is to be opened, hanging from \a item. */
    signal menuRequested(index: int, item: Item)
    signal workspaceRequested(name: string)
    /*! A text at the right, \a item, was clicked. */
    signal cellClicked(id: string, item: Item)
    /*! The same with the right button. */
    signal cellRightClicked(id: string)
    /*! The wheel was turned over a text at the right, by \a steps, up being more than 0. */
    signal cellTurned(id: string, steps: real)

    /*! Returns the name of the menu at \a index, to hang the menu from. */
    function titleAt(index: int): Item {
        return titles.itemAt(index);
    }

    readonly property real lineHeight: pixels.snap(Theme.barFontSize + 14)

    implicitHeight: lineHeight

    component Cell: Item {
        id: cell
        property string text
        property string icon
        property string spoken: text
        property bool lit: false
        readonly property color ink: lit ? Theme.paper : Theme.ink
        property real space: 10

        signal clicked

        implicitWidth: bar.pixels.snap(name.x + Math.ceil(name.implicitWidth) + space)
        implicitHeight: bar.lineHeight - bar.pixels.line

        Accessible.role: Accessible.Button
        Accessible.name: spoken
        Accessible.onPressAction: clicked()

        Rectangle {
            y: bar.pixels.snap(3)
            width: parent.width
            height: parent.height - 2 * y
            visible: cell.lit
            radius: 5
            color: Theme.ink
        }

        Icon {
            id: sign
            visible: cell.icon !== ""
            x: bar.pixels.snap(cell.space)
            y: bar.pixels.snap((parent.height - height) / 2)
            name: cell.icon
            size: bar.pixels.snap(Theme.barFontSize + 6)
            ratio: bar.pixels.ratio
            ink: cell.ink
        }

        Label {
            id: name
            x: bar.pixels.snap(cell.space + (sign.visible ? sign.size + (text === "" ? 0 : 5) : 0))
            y: bar.pixels.snap((parent.height - height) / 2)
            text: cell.text
            color: cell.ink
            font.family: Theme.barFontFamily
            font.pixelSize: Theme.barFontSize
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.paper
    }

    Row {
        x: 6
        spacing: 2

        Repeater {
            id: titles
            model: bar.menus
            Cell {
                id: title
                required property int index
                required property string modelData
                objectName: "menu" + index
                text: modelData
                lit: bar.open === index
                Accessible.role: Accessible.MenuItem
                onClicked: bar.menuRequested(index, title)

                MouseArea {
                    anchors.fill: parent
                    onPressed: title.clicked()
                }

                // With one menu open, the pointer opens the others as it passes.
                HoverHandler {
                    onHoveredChanged: if (hovered && bar.open >= 0 && bar.open !== title.index) title.clicked()
                }
            }
        }
    }

    Row {
        x: bar.pixels.snap(parent.width - width - 6)
        spacing: 2

        Repeater {
            model: bar.workspaces
            Cell {
                id: workspace
                required property var modelData
                objectName: "workspace" + modelData.name
                text: modelData.name
                lit: modelData.active
                space: 8
                onClicked: bar.workspaceRequested(modelData.name)

                MouseArea {
                    anchors.fill: parent
                    onClicked: workspace.clicked()
                }
            }
        }

        Item {
            id: extras
            visible: width > 0
            width: bar.pixels.snap(childrenRect.width)
            height: bar.lineHeight - bar.pixels.line
        }

        Repeater {
            model: bar.cells.filter(cell => cell.text || cell.icon)
            Cell {
                id: status
                required property var modelData
                objectName: "cell-" + modelData.id
                text: modelData.text
                icon: modelData.icon ?? ""
                spoken: modelData.spoken ?? text
                lit: bar.openCell === modelData.id
                onClicked: bar.cellClicked(modelData.id, status)

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => mouse.button === Qt.RightButton ? bar.cellRightClicked(status.modelData.id)
                        : status.clicked()
                    onWheel: wheel => bar.cellTurned(status.modelData.id, wheel.angleDelta.y / 120)
                }
            }
        }
    }

    Rectangle {
        objectName: "edge"
        y: parent.height - height
        width: parent.width
        height: bar.pixels.line
        // The edge towards the desk. Light ink would shine there.
        color: Theme.dark ? "#000000" : Theme.ink
    }
}
