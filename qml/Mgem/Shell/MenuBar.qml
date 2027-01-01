// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Mgem.Background
import Mgem.Settings
import Mgem.Toolkit
import "BarRules.js" as BarRules

/*!
    The bar at the top of a screen: the names of the menus at the left, then the parts in three zones, left, centre and
    right. It draws and says what was asked for; BarWindow does the rest.
*/
Item {
    id: bar

    /*!
        The names of the menus. The first is the desk's, and \l firstMenu says what is seen of it. A screen reader
        always says the name.
    */
    property list<string> menus
    /*! What stands for the desk's menu: MGEM's stone, "logo", its "name", or "both". */
    property string firstMenu: "logo"
    /*! Position of the menu that is open, or -1. */
    property int open: -1
    /*!
        The parts in the \c left, \c centre and \c right zone, in order, as Look.barLayout returns them: "workspaces",
        "background", "applet:" and a folder, a gap, or the \c id of one of \l cells.
    */
    property var zones: Look.barLayout(Look.settings("{}").values, [])
    /*! The workspaces, each with a \c name and whether it is \c active. */
    property var workspaces: []
    /*!
        Short texts, each with an \c id and a \c text. One can have an \c icon before the text, by its name, and is then
        \c spoken of in words. Those with neither text nor icon are left out. "sharing", "recording" and "doing" are in no
        zone of the settings and stand first at the right.
    */
    property var cells: []
    /*!
        Makes the applet with the folder \c name, as Applets has it. What it has as \c loaded, or else itself, is
        the applet. One whose drawing BarRules.drawing can tell gets the room of the bar's parts around that, and
        every other around the width it says.
    */
    property Component applet: null
    /*!
        The programs that run in the background, as BackgroundPrograms has them. As many icons as there is room for are
        shown, and the rest is behind an arrow.
    */
    property var background: []
    /*! The \c number of the program from whose icon a menu hangs now, 0 for the arrow, or null. */
    property var openBackground: null
    /*! The programs behind the arrow. */
    readonly property var backgroundRest: split.rest
    /*! The \c id of the text from which something hangs now, or empty. */
    property string openCell
    /*! Whether this is a picture of a bar, which screen readers pass over. */
    property bool picture: false
    property PixelGrid pixels: PixelGrid {}

    /*! A menu is to be opened, hanging from \a item. */
    signal menuRequested(index: int, item: Item)
    signal workspaceRequested(name: string)
    /*! A text at the right, \a item, was clicked. */
    signal cellClicked(id: string, item: Item)
    /*! The same with the right button. */
    signal cellRightClicked(id: string, item: Item)
    /*! The wheel was turned over a text at the right, by \a steps, up being more than 0. */
    signal cellTurned(id: string, steps: real)

    /*! The icon of a \a program in the background, \a item, was clicked with this \a button. */
    signal backgroundClicked(program: var, button: int, item: Item)
    /*! The wheel was turned over one, by \a delta as Qt counts it. */
    signal backgroundTurned(program: var, delta: int, sideways: bool)
    /*! The arrow, \a item, was clicked. */
    signal backgroundListRequested(item: Item)

    /*! Returns the text at the right with this \a id, to hang something from, or null when it is not shown. */
    function cellAt(id: string): Item {
        for (let place = 0; place < parts.count; place++) {
            const part = parts.itemAt(place);
            if (part?.name === id)
                return part.visible ? part.cell : null;
        }
        return null;
    }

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
        property real space: bar.half
        property real iconSize: bar.pixels.snap(Theme.barFontSize + 6)
        // The most that it may be wide, or 0: a longer name is cut short.
        property real limit: 0
        readonly property real natural: bar.pixels.snap(name.x + Math.ceil(name.implicitWidth) + space)
        readonly property bool cut: limit > 0 && limit < natural

        signal clicked

        implicitWidth: cut ? bar.pixels.snap(limit) : natural
        implicitHeight: bar.lineHeight - bar.pixels.line

        Accessible.role: Accessible.Button
        Accessible.name: spoken
        Accessible.onPressAction: clicked()
        Accessible.ignored: bar.picture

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
            marked: ({ ink: paper, paper: ink })
        }

        Label {
            id: name
            // Not by what is seen: a part that has no place yet is measured too.
            x: bar.pixels.snap(cell.space + (cell.icon !== "" ? sign.size + (text === "" ? 0 : 5) : 0))
            y: bar.pixels.snap((parent.height - height) / 2)
            width: cell.cut ? cell.width - x - cell.space : implicitWidth
            elide: Text.ElideRight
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
        x: bar.pixels.snap(BarRules.margin)

        Repeater {
            id: titles
            model: bar.menus
            onItemAdded: bar.settle()
            onItemRemoved: bar.settle()
            Cell {
                id: title
                required property int index
                required property string modelData
                readonly property string shows: index === 0 ? bar.firstMenu : "name"
                objectName: "menu" + index
                text: shows === "logo" ? "" : modelData
                icon: shows === "name" ? "" : "mgem-symbolic"
                // The stone is mostly room between its lines, so it is drawn larger than other signs.
                iconSize: bar.pixels.snap(Theme.barFontSize + 10)
                limit: index > 0 ? bar.fit.limit : 0
                onNaturalChanged: bar.settle()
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

    // The parts in the order they stand, which the keyboard and screen readers follow. What the desktop is doing is at
    // the inner end of the right zone, where nothing moves when it comes and goes.
    ListModel { id: order }

    // What stands at each side of what a part draws.
    readonly property real half: pixels.snap(BarRules.room / 2)
    readonly property real iconSign: pixels.snap(Theme.barFontSize + 5)
    readonly property real iconCell: iconSign + 2 * half

    // What there is room for, as BarRules.fit returns it, and where each part stands. They are worked out by settle and
    // not by bindings: a text measures itself only when it is asked, in the middle of working them out.
    property var fit: ({ dropped: {}, limit: 0, icons: 0 })
    property var places: ({})
    readonly property var split: BackgroundRules.split(background, fit.icons)

    /*! How wide a bar with these menus and parts would have to be for nothing to give way. */
    property real needed: 0

    property bool settling: false
    property bool unsettled: false

    function settle() {
        if (settling) {
            unsettled = true;
            return;
        }
        settling = true;
        // A width can change as it is read. Twice settles it; the third is in case.
        for (let round = 0; round < 3; round++) {
            unsettled = false;
            const menus = [];
            for (let place = 0; place < titles.count; place++)
                menus.push(titles.itemAt(place)?.natural ?? 0);
            fit = BarRules.fit(width, menus, pixels.snap(2 * half + 1.5 * Theme.barFontSize), measured({}, false),
                iconCell);
            const limit = pixels.snap(fit.limit);
            const wide = menus.reduce((sum, one, place) =>
                sum + (place > 0 && limit > 0 ? Math.min(one, limit) : one), 0);
            places = BarRules.places(width, wide, measured(fit.dropped, true), length => pixels.snap(length));
            needed = BarRules.needed(menus.reduce((sum, one) => sum + one, 0), measured({}, true));
            if (!unsettled)
                break;
        }
        settling = false;
    }

    function arrange() {
        const names = [].concat(zones.left, zones.centre, ["sharing", "recording", "doing"], zones.right);
        for (let place = order.count - 1; place >= 0; place--)
            if (!names.includes(order.get(place).name))
                order.remove(place);
        // Parts are moved and not made anew, so that applets go on as they were.
        names.forEach((name, place) => {
            let at = place;
            while (at < order.count && order.get(at).name !== name)
                at++;
            if (at === order.count)
                order.insert(place, { name: name });
            else if (at !== place)
                order.move(at, place, 1);
        });
        settle();
    }

    // The parts of each zone with their widths, none for those that are dropped. Without real widths the icons of
    // programs count with their arrow alone, so that how many there is room for does not hang on how many are shown.
    function measured(dropped: var, real: bool): var {
        const found = { left: [], centre: [], right: [] };
        for (let place = 0; place < parts.count; place++) {
            const part = parts.itemAt(place);
            // Without anything to say, those that are in no zone of the settings are not missing beside a gap.
            if (!part || ["sharing", "recording", "doing"].includes(part.name) && !part.wanted)
                continue;
            const zone = zones.left.includes(part.name) ? found.left
                : zones.centre.includes(part.name) ? found.centre : found.right;
            zone.push({ name: part.name, gap: Look.isGap(part.name), width: dropped[part.name] ? 0
                : part.name !== "background" || real ? part.wanted
                : BackgroundRules.split(background, 0).rest.length > 0 ? iconCell : 0 });
        }
        return found;
    }

    onZonesChanged: arrange()
    onWidthChanged: settle()
    onBackgroundChanged: settle()
    onIconCellChanged: settle()
    Component.onCompleted: arrange()

    component Dot: Rectangle {
        x: bar.pixels.snap(parent.width - bar.half - 4)
        y: bar.pixels.snap(3)
        width: bar.pixels.snap(7)
        height: width
        radius: width / 2
        color: Theme.ink
        border.width: bar.pixels.line
        border.color: Theme.paper
    }

    component ProgramRow: Row {
        id: programs
        // One that wants attention where it cannot be seen.
        readonly property bool calls: bar.split.rest.some(program => program.attention)

        Cell {
            id: arrow
            objectName: "background-more"
            visible: bar.split.rest.length > 0
            implicitWidth: bar.iconCell
            lit: bar.openBackground === 0
            spoken: programs.calls ? qsTr("More programs in the background, one wants attention")
                : qsTr("More programs in the background")
            onClicked: bar.backgroundListRequested(arrow)

            Shape {
                id: arrowShape
                x: bar.pixels.snap((parent.width - width) / 2)
                y: bar.pixels.snap((parent.height - height) / 2)
                // Nearly as wide as an icon, so that it has the same room beside it as one.
                width: bar.iconSign - 2
                height: width / 2
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: arrow.ink
                    strokeWidth: 1.5
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    startX: 1
                    startY: 1
                    PathLine { x: arrowShape.width / 2; y: arrowShape.height - 1 }
                    PathLine { x: arrowShape.width - 1; y: 1 }
                }
            }
            Dot { visible: programs.calls }
            MouseArea { anchors.fill: parent; onClicked: arrow.clicked() }
        }

        Repeater {
            // By number, so that an icon stays while something else of a program changes.
            model: bar.split.shown.length
            Cell {
                id: icon
                required property int index
                readonly property var program: bar.split.shown[index] ?? null
                objectName: "background" + index
                implicitWidth: bar.iconCell
                lit: program !== null && bar.openBackground === program.number
                spoken: program?.attention ? qsTr("%1 wants attention").arg(program.name) : program?.name ?? ""
                onClicked: bar.backgroundClicked(program, Qt.LeftButton, icon)

                OneColour {
                    x: bar.pixels.snap((parent.width - width) / 2)
                    y: bar.pixels.snap((parent.height - height) / 2)
                    size: bar.iconSign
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

    component WorkspaceRow: Row {
        Repeater {
            // By number: the list is made anew when anything in it changes, and a press on a cell is not to be lost.
            model: bar.workspaces.length
            Cell {
                id: workspace
                required property int index
                readonly property var told: bar.workspaces[index] ?? { name: "", active: false }
                objectName: "workspace" + told.name
                text: told.name
                lit: told.active
                onClicked: bar.workspaceRequested(told.name)

                MouseArea {
                    anchors.fill: parent
                    onClicked: workspace.clicked()
                }
            }
        }
    }

    component TextPart: Cell {
        id: status
        // Null while there is nothing to say.
        required property var told
        readonly property string key: told?.id ?? ""
        objectName: told ? "cell-" + key : ""
        visible: told !== null
        text: told?.text ?? ""
        icon: told?.icon ?? ""
        spoken: told?.spoken ?? text
        lit: told !== null && bar.openCell === key
        onClicked: bar.cellClicked(key, status)

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => mouse.button === Qt.RightButton ? bar.cellRightClicked(status.key, status) : status.clicked()
            onWheel: wheel => bar.cellTurned(status.key, wheel.angleDelta.y / 120)
        }
    }

    component Part: Item {
        id: part

        required property string name
        readonly property var told: bar.cells.find(cell => cell.id === name && (cell.text || cell.icon)) ?? null
        readonly property bool isGap: Look.isGap(name)
        readonly property bool isText: !isGap && !["workspaces", "background"].includes(name)
            && !name.startsWith("applet:")
        property Item made: null
        readonly property Item cell: content.item
        readonly property Item applet: made?.loaded !== undefined ? made.loaded : made
        // What of the applet stands for it, whether it has been made wider or narrower than it says, and whether that
        // is being done.
        property Item drawing: null
        property bool resized: false
        property bool fitting: false
        // How wide it is when there is room. It is not bound: reading a width can change it.
        property real wanted: 0

        function read(): real {
            return isText && !told ? 0 : content.item?.implicitWidth ?? 0;
        }

        // Returns how wide the applet's part is, and puts the applet in it. One whose drawing can be told is made as
        // wide as the part, to be clicked up to its neighbours, where the drawing stays the same by that.
        function fitApplet(): real {
            if (!applet)
                return 0;
            if (resized)
                applet.width = applet.implicitWidth;
            resized = false;
            drawing = BarRules.drawing(applet);
            if (drawing) {
                const seen = drawing.width, wide = bar.pixels.snap(seen + 2 * bar.half);
                applet.width = wide;
                if (drawing.width === seen) {
                    resized = true;
                    made.x = 0;
                    return wide;
                }
                applet.width = applet.implicitWidth;
            }
            made.x = bar.half;
            return applet.width > 0 ? bar.pixels.snap(applet.width + 2 * bar.half) : 0;
        }

        function measure() {
            if (made) {
                if (!fitting) {
                    fitting = true;
                    wanted = fitApplet();
                    fitting = false;
                }
                return;
            }
            read();
            wanted = read();
        }

        onWantedChanged: bar.settle()
        onToldChanged: measure()
        onMadeChanged: measure()

        x: bar.places[name] ?? 0
        visible: bar.places[name] !== undefined
        width: wanted
        height: bar.lineHeight - bar.pixels.line
        objectName: isGap ? name : ""
        // Nothing of an applet lies over its neighbours.
        clip: made !== null

        Connections {
            target: part.made
            function onWidthChanged() { part.measure(); }
        }
        Connections {
            target: part.applet
            function onImplicitWidthChanged() { part.measure(); }
        }
        Connections {
            target: part.drawing
            function onWidthChanged() { part.measure(); }
        }
        Connections {
            target: bar
            function onHalfChanged() { if (part.made) part.measure(); }
        }
        Loader {
            id: content
            onImplicitWidthChanged: part.measure()
            sourceComponent: part.name === "workspaces" ? workspaceRow : part.name === "background" ? programRow
                : part.isGap ? gap : part.isText ? textPart : null
        }
        Component { id: gap; Item { implicitWidth: bar.iconSign } }
        Component { id: workspaceRow; WorkspaceRow {} }
        Component { id: programRow; ProgramRow {} }
        Component { id: textPart; TextPart { told: part.told } }

        Component.onCompleted: {
            if (name.startsWith("applet:") && bar.applet)
                made = bar.applet.createObject(part, { name: name.slice(7) });
            measure();
        }
    }

    Item {
        anchors.fill: parent

        Repeater {
            id: parts
            model: order
            onItemAdded: bar.settle()
            Part {}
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
