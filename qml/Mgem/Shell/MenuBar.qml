// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Mgem.Background
import Mgem.Toolkit

/*!
    The bar at the top of a screen: the names of the menus at the left, the
    workspaces and what the computer has to tell at the right. It draws and says what
    was asked for; BarWindow does the rest.
*/
Item {
    id: bar

    /*!
        The names of the menus. The first is the desk's: MGEM's stone stands for it, and the name is only said by a
        screen reader, unless \l deskWord is set.
    */
    property list<string> menus
    /*! Whether the desk's menu has its name instead of the stone. */
    property bool deskWord: false
    /*! Position of the menu that is open, or -1. */
    property int open: -1
    /*! The workspaces, each with a \c name and whether it is \c active. */
    property var workspaces: []
    /*!
        Short texts at the right, each with an \c id and a \c text. One can have an \c icon before the text, by its
        name, and is then \c spoken of in words. Those with neither text nor icon are left out.
    */
    property var cells: []
    /*! The same left of the workspaces, for what can come and go: the others keep their place. */
    property var leading: []
    /*!
        The programs that run in the background, as BackgroundPrograms has them. As many icons as there is room for are
        left of the workspaces, which so stay in their place, and the rest is behind an arrow.
    */
    property var background: []
    /*! The \c number of the program from whose icon a menu hangs now, 0 for the arrow, or null. */
    property var openBackground: null
    /*! The programs behind the arrow. */
    readonly property alias backgroundRest: programs.rest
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

    /*! The icon of a \a program in the background, \a item, was clicked with this \a button. */
    signal backgroundClicked(program: var, button: int, item: Item)
    /*! The wheel was turned over one, by \a delta as Qt counts it. */
    signal backgroundTurned(program: var, delta: int, sideways: bool)
    /*! The arrow, \a item, was clicked. */
    signal backgroundListRequested(item: Item)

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
        property real iconSize: bar.pixels.snap(Theme.barFontSize + 6)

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
            size: cell.iconSize
            ratio: bar.pixels.ratio
            ink: cell.ink
            paper: cell.lit ? Theme.ink : Theme.paper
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
        id: names
        x: 6
        spacing: 2

        Repeater {
            id: titles
            model: bar.menus
            Cell {
                id: title
                required property int index
                required property string modelData
                readonly property bool stone: index === 0 && !bar.deskWord
                objectName: "menu" + index
                text: stone ? "" : modelData
                icon: stone ? "mgem-symbolic" : ""
                // The stone is mostly room between its lines, so it is drawn larger than other signs.
                iconSize: bar.pixels.snap(Theme.barFontSize + 10)
                spoken: modelData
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
        id: programs
        readonly property real sign: bar.pixels.snap(Theme.barFontSize + 5)
        readonly property real cell: bar.pixels.snap(sign + 12)
        readonly property var parts: BackgroundRules.split(bar.background,
            Math.floor((others.x - names.x - names.width - 24) / (cell + spacing)))
        readonly property var rest: parts.rest
        // One that wants attention where it cannot be seen.
        readonly property bool calls: rest.some(program => program.attention)

        x: bar.pixels.snap(others.x - width - 8)
        spacing: 2

        component Dot: Rectangle {
            x: bar.pixels.snap(programs.cell - width - 3)
            y: bar.pixels.snap(3)
            width: bar.pixels.snap(7)
            height: width
            radius: width / 2
            color: Theme.ink
            border.width: bar.pixels.line
            border.color: Theme.paper
        }

        Cell {
            id: arrow
            objectName: "background-more"
            visible: programs.rest.length > 0
            implicitWidth: programs.cell
            lit: bar.openBackground === 0
            spoken: programs.calls ? qsTr("More programs in the background, one wants attention")
                : qsTr("More programs in the background")
            onClicked: bar.backgroundListRequested(arrow)

            Shape {
                x: bar.pixels.snap((parent.width - width) / 2)
                y: bar.pixels.snap((parent.height - height) / 2)
                width: 10
                height: 6
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: arrow.ink
                    strokeWidth: 1.5
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: "M1 1L5 5L9 1" }
                }
            }
            Dot { visible: programs.calls }
            MouseArea { anchors.fill: parent; onClicked: arrow.clicked() }
        }

        Repeater {
            // By number, so that an icon stays while something else of a program changes.
            model: programs.parts.shown.length
            Cell {
                id: icon
                required property int index
                readonly property var program: programs.parts.shown[index] ?? null
                objectName: "background" + index
                implicitWidth: programs.cell
                lit: program !== null && bar.openBackground === program.number
                spoken: program?.attention ? qsTr("%1 wants attention").arg(program.name) : program?.name ?? ""
                onClicked: bar.backgroundClicked(program, Qt.LeftButton, icon)

                OneColour {
                    x: bar.pixels.snap((parent.width - width) / 2)
                    y: bar.pixels.snap((parent.height - height) / 2)
                    size: programs.sign
                    pixels: bar.pixels
                    ink: icon.ink
                    name: icon.program?.name ?? ""
                    sign: icon.program?.sign ?? { drawing: "", picture: "" }
                }
                Dot { visible: icon.program?.attention ?? false }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: mouse => bar.backgroundClicked(icon.program, mouse.button, icon)
                    onWheel: wheel => {
                        const sideways = wheel.angleDelta.y === 0;
                        bar.backgroundTurned(icon.program, sideways ? wheel.angleDelta.x : wheel.angleDelta.y, sideways);
                    }
                }
            }
        }
    }

    component Texts: Repeater {
        id: texts
        property var cells: []
        // By number, so that a cell stays the same item while a text changes: a press on it is not lost, and what
        // hangs from it stays. One without anything to show is hidden.
        model: cells.length
        Cell {
            id: status
            required property int index
            readonly property var told: texts.cells[index] ?? { id: "", text: "" }
            readonly property string key: told.id
            visible: text !== "" || icon !== ""
            objectName: visible ? "cell-" + key : ""
            text: told.text
            icon: told.icon ?? ""
            spoken: told.spoken ?? text
            lit: bar.openCell === key
            onClicked: bar.cellClicked(key, status)

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => mouse.button === Qt.RightButton ? bar.cellRightClicked(status.key) : status.clicked()
                onWheel: wheel => bar.cellTurned(status.key, wheel.angleDelta.y / 120)
            }
        }
    }

    Row {
        id: others
        x: bar.pixels.snap(parent.width - width - 6)
        spacing: 2

        Texts { cells: bar.leading }

        Repeater {
            // By number too: the list is made anew when anything in it changes.
            model: bar.workspaces.length
            Cell {
                id: workspace
                required property int index
                readonly property var told: bar.workspaces[index] ?? { name: "", active: false }
                objectName: "workspace" + told.name
                text: told.name
                lit: told.active
                space: 8
                onClicked: bar.workspaceRequested(told.name)

                MouseArea {
                    anchors.fill: parent
                    onClicked: workspace.clicked()
                }
            }
        }

        Item {
            id: extras
            width: bar.pixels.snap(childrenRect.width)
            height: bar.lineHeight - bar.pixels.line
        }

        Texts { cells: bar.cells }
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
