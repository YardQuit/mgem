// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Files
import Mgem.Menus
import Mgem.Toolkit

/*!
    A window that shows all pictures of a folder, small, and one of them large, from which it goes on to
    the others. It turns and enlarges only what is shown: the files are not changed.
*/
FrameWindow {
    id: win

    /*! The folder the pictures are in, as a URI. */
    required property string folder
    /*! The picture that is shown, as a URI, or empty to begin with all of them. */
    property string picture
    /*! Whether pictures in the folders within are shown too. */
    property bool deep: false
    /*! The path of a folder in which small pictures stay, as in PictureReader. */
    required property string smallWork
    /*! Whether one click opens a picture among all. */
    property bool oneClick: false
    /*! The path of a folder for the reader, as in PictureReader. */
    required property string work
    /*! A message in the info line, until something else is done. */
    property string notice: ""

    /*! The window is done with. */
    signal finished
    /*! The picture, by its path, is to be the wallpaper. */
    signal wallpaperChosen(path: string)
    /*! The picture, by its path, is to be changed. */
    signal pictureEdited(path: string)

    /*! Whether all pictures are shown, and not one. */
    property bool overview: picture === ""
    // Whether it began with all of them, so that Escape goes back there.
    property bool began: false
    Component.onCompleted: began = overview

    property var pictures: []
    // Those of them that can be changed.
    property var editable: new Set()
    property int place: -1
    /*! Screen pixels to one point of the picture, or 0 to fit the window. */
    property real zoom: 0
    /*! Quarters of a turn to the right. */
    property int turns: 0

    // Read for the whole screen, so that the size of the window does not matter.
    readonly property real ratio: devicePixelRatio
    readonly property int boxWidth: Math.ceil((screen?.width ?? 0) * ratio)
    readonly property int boxHeight: Math.ceil((screen?.height ?? 0) * ratio)
    readonly property var current: wantFor(picture)
    readonly property var whole: picture === "" ? null : { uri: picture, width: 16384, height: 16384 }
    readonly property var result: reader.result(whole) ?? reader.result(current)

    // The size of the picture on the screen, and whether that needs more than was read for the screen.
    readonly property size own: turns % 2 ? Qt.size(image.own.height, image.own.width) : image.own
    readonly property real fitting: own.width > 0
        ? Math.min(1, view.width * ratio / own.width, view.height * ratio / own.height) : 1
    readonly property real scale: zoom || fitting
    readonly property real readScale: Math.min(1, boxWidth / image.own.width, boxHeight / image.own.height)
    readonly property bool needsWhole: image.shows === picture && readScale < 1 && scale > readScale * 1.01

    function wantFor(uri: string): var {
        return uri === "" || boxWidth < 1 ? null : { uri: uri, width: boxWidth, height: boxHeight };
    }

    /*! Shows all pictures, with the present one selected. */
    function showAll() {
        notice = "";
        overview = true;
        if (picture !== "")
            grid.select(picture);
        grid.forceActiveFocus();
    }

    /*! Goes from one picture back to all of them, when it began there, and else closes. */
    function back() {
        if (began && !overview)
            showAll();
        else
            finished();
    }

    /*! Shows one picture large. */
    function open(uri: string) {
        show(uri);
        overview = false;
        view.forceActiveFocus();
    }

    function show(uri: string) {
        notice = "";
        zoom = 0;
        turns = 0;
        picture = uri;
        place = pictures.indexOf(uri);
    }

    /*! Goes on by so many pictures, or back. */
    function step(by: int) {
        // One that was taken away has left its place to the one after it.
        const from = pictures.indexOf(picture);
        const to = from >= 0 ? from + by : by > 0 ? place + by - 1 : place + by;
        if (to >= 0 && to < pictures.length)
            show(pictures[to]);
    }

    function neighbour(by: int): string {
        const at = pictures.indexOf(picture);
        return at < 0 ? "" : pictures[at + by] ?? "";
    }

    // Moves the picture to a place, as far as it goes.
    function moveTo(x: real, y: real) {
        view.contentX = Math.max(0, Math.min(view.contentWidth - view.width, x));
        view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, y));
    }

    // Moves it by so much.
    function shift(x: real, y: real) {
        moveTo(view.contentX - x, view.contentY - y);
    }

    /*! Shows the picture at another size. What is at the point \a x, \a y of the view stays there. */
    function enlarge(to: real, x: real, y: real) {
        const across = (view.contentX + x - image.startX) / image.across, down = (view.contentY + y - image.startY) / image.down;
        zoom = to === 0 ? 0 : Math.max(Math.min(0.05, fitting), Math.min(16, to));
        moveTo(image.startX + across * image.across - x, image.startY + down * image.down - y);
    }

    // Zooms by the wheel. What is under the pointer stays there.
    function wheel(event: WheelEvent) {
        enlarge(scale * Math.pow(1.25, event.angleDelta.y / 120), event.x - view.contentX, event.y - view.contentY);
    }

    function enlargeBy(by: real) {
        enlarge(scale * by, view.width / 2, view.height / 2);
    }

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu, viewMenu]

    title: overview || picture === "" ? qsTr("Pictures") : Listing.shown(Listing.nameOf(picture))
    info: {
        if (notice)
            return notice;
        if (overview || picture === "")
            return list.loading ? qsTr("Reading...") : pictures.length === 0 ? qsTr("No pictures.")
                : pictures.length === 1 ? qsTr("1 picture") : qsTr("%1 pictures").arg(pictures.length);
        const at = pictures.indexOf(picture);
        return [at < 0 ? "" : qsTr("%1 of %2").arg(at + 1).arg(pictures.length),
                !result ? qsTr("Reading...") : result.problem ? "" : qsTr("%1 x %2").arg(result.width).arg(result.height),
                result?.file && image.shows === picture ? Math.round(scale * 100) + " %" : ""].filter(part => part).join("  ");
    }
    implicitWidth: 900
    implicitHeight: 640
    flickable: overview ? grid : view
    onCloseRequested: entirely => entirely ? finished() : back()
    onClosed: finished()

    FolderReader {
        id: list
        folder: win.folder
        deep: win.deep
        onLoaded: {
            const known = win.pictures.indexOf(win.picture);
            const found = Listing.sorted(items, win.deep ? "date" : "name").filter(item => !item.folder && Listing.isPicture(item.type));
            win.editable = new Set(found.filter(item => Listing.isEditable(item.type)).map(item => item.uri));
            win.pictures = found.map(item => item.uri);
            win.place = win.pictures.includes(win.picture) ? win.pictures.indexOf(win.picture) : Math.max(known, win.place);
        }
    }

    // The next and the previous one are read ahead.
    PictureReader {
        id: reader
        folder: win.work
        wanted: win.overview ? [] : [win.current, win.needsWhole ? win.whole : null, win.wantFor(win.neighbour(1)),
                 win.wantFor(win.neighbour(-1))].filter(want => want)
    }

    PictureGrid {
        id: grid
        anchors.fill: parent
        visible: win.overview
        active: win.overview
        focus: win.overview
        pictures: win.pictures
        work: win.smallWork
        oneClick: win.oneClick
        pixels: win.pixels
        onOpened: uri => win.open(uri)
        onMenuRequested: (x, y) => gridMenu.openAt(grid, x, y)
    }

    Flickable {
        id: view
        anchors.fill: parent
        visible: !win.overview
        contentWidth: Math.max(width, image.across)
        contentHeight: Math.max(height, image.down)
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        focus: !win.overview

        // A picture that is shown large is left for the next one, as by Page Down and Page Up.
        function page(by: int): bool {
            if (!menu.visible)
                win.step(by);
            return true;
        }

        Image {
            id: image

            // The one before stays, with its size, until the next can be shown.
            property size own: Qt.size(0, 0)
            property string shows: ""
            readonly property real across: win.own.width * win.scale / win.ratio
            readonly property real down: win.own.height * win.scale / win.ratio
            readonly property real startX: win.pixels.snap(Math.max(0, (view.width - across) / 2))
            readonly property real startY: win.pixels.snap(Math.max(0, (view.height - down) / 2))

            width: own.width * win.scale / win.ratio
            height: own.height * win.scale / win.ratio
            x: startX + (across - width) / 2
            y: startY + (down - height) / 2
            rotation: win.turns * 90
            visible: shows !== "" && !win.result?.problem
            asynchronous: true
            cache: false
            retainWhileLoading: true
            // Points of the picture are to be seen as such when it is much enlarged.
            smooth: win.scale < 4
            mipmap: true
            // The PNG that was gone and is read once more.
            property string repeated: ""

            // Either can come last: the picture, or that it is the one wanted.
            function take() {
                const file = win.result?.file ?? "";
                if (file === "" || source.toString() !== file)
                    return;
                if (status === Image.Ready) {
                    own = Qt.size(win.result.width, win.result.height);
                    shows = win.picture;
                    repeated = "";
                } else if (status === Image.Error && repeated !== file) {
                    // The reader keeps only so many, and this one had to go.
                    repeated = file;
                    source = "";
                    reader.repeat(reader.result(win.whole) ? win.whole : win.current);
                }
            }

            onStatusChanged: take()
            Connections {
                target: win
                function onResultChanged() { Qt.callLater(image.take); }
            }

            Binding on source {
                when: !!win.result?.file
                value: win.result?.file ?? ""
                restoreMode: Binding.RestoreNone
            }
        }

        TapHandler {
            acceptedButtons: Qt.LeftButton
            onDoubleTapped: point => win.zoom ? win.enlarge(0, 0, 0)
                : win.enlarge(1, point.position.x - view.contentX, point.position.y - view.contentY)
        }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: point => menu.openAt(view, point.position.x - view.contentX, point.position.y - view.contentY)
        }
        // The wheel of a mouse zooms. Two fingers on a touchpad move the picture, and zoom with Ctrl. Qt takes
        // both for a touchpad, but only fingers begin and end. Their end has no way to go.
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                if (event.angleDelta.y !== 0
                        && (event.phase === Qt.NoScrollPhase || event.modifiers & Qt.ControlModifier))
                    win.wheel(event);
                else
                    win.shift(event.pixelDelta.x, event.pixelDelta.y);
            }
        }
    }

    Label {
        anchors.centerIn: parent
        width: Math.min(implicitWidth, parent.width - 36)
        visible: text !== "" && !win.overview
        text: win.result?.problem ?? ""
        color: Theme.error
        wrapMode: Text.Wrap
    }

    // An open menu has the arrows.
    Shortcut { sequences: ["Right", "Down", "L", "J", "Space"]; enabled: !win.overview && !menu.visible; onActivated: win.step(1) }
    Shortcut { sequences: ["Left", "Up", "H", "K", "Backspace"]; enabled: !win.overview && !menu.visible; onActivated: win.step(-1) }
    Shortcut { sequences: ["+", "=", "Ctrl++"]; enabled: !win.overview; onActivated: win.enlargeBy(1.25) }
    Shortcut { sequences: ["-", "Ctrl+-"]; enabled: !win.overview; onActivated: win.enlargeBy(0.8) }
    Shortcut { sequences: ["0", "Ctrl+0"]; enabled: !win.overview; onActivated: win.enlarge(0, 0, 0) }
    Shortcut { sequence: "1"; enabled: !win.overview; onActivated: win.enlarge(1, view.width / 2, view.height / 2) }
    Shortcut { sequence: "Ctrl+L"; enabled: !win.overview; onActivated: win.turns = (win.turns + 1) % 4 }
    Shortcut { sequence: "Ctrl+H"; enabled: !win.overview; onActivated: win.turns = (win.turns + 3) % 4 }
    Shortcut { sequences: [StandardKey.Refresh]; onActivated: { reader.refresh(); grid.refresh(); list.refresh(); } }
    Shortcut { sequence: "G"; onActivated: if (win.overview) { if (grid.selected !== "") win.open(grid.selected); } else win.showAll() }
    Shortcut { sequences: [StandardKey.Cancel]; onActivated: win.back() }
    Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }

    // The one that the menus are about, as a URI, and its path. Either is empty where there is none.
    readonly property string chosen: overview ? grid.selected : result?.file ? picture : ""
    readonly property string chosenPath: chosen === "" ? "" : Listing.pathOf(chosen)
    readonly property MenuItem editItem: MenuItem {
        text: qsTr("Edit picture")
        enabled: win.chosenPath !== "" && win.editable.has(win.chosen)
        onTriggered: win.pictureEdited(win.chosenPath)
    }
    readonly property MenuItem wallpaperItem: MenuItem {
        text: qsTr("Use as wallpaper")
        enabled: win.chosenPath !== ""
        onTriggered: win.wallpaperChosen(win.chosenPath)
    }
    readonly property MenuItem openItem: MenuItem {
        text: qsTr("Open")
        keys: "Return"
        present: win.overview
        enabled: grid.selected !== ""
        onTriggered: win.open(grid.selected)
    }

    AppMenu {
        id: fileMenu
        title: qsTr("File")
        items: [win.openItem, win.editItem, win.wallpaperItem, line, close]
        readonly property MenuItem line: MenuItem { line: true }
        readonly property MenuItem close: MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.finished() }
    }

    // What is done with one picture is not for all of them.
    component PictureItem: MenuItem { enabled: !win.overview }

    AppMenu {
        id: viewMenu
        title: qsTr("View")
        role: "view"

        PictureItem { text: qsTr("All pictures"); keys: "G"; onTriggered: win.showAll() }
        MenuItem { line: true }
        MenuItem {
            text: qsTr("Next")
            keys: "Right"
            enabled: !win.overview && win.neighbour(1) !== ""
            onTriggered: win.step(1)
        }
        MenuItem {
            text: qsTr("Previous")
            keys: "Left"
            enabled: !win.overview && win.neighbour(-1) !== ""
            onTriggered: win.step(-1)
        }
        MenuItem { line: true }
        PictureItem { text: qsTr("Zoom in"); keys: "+"; onTriggered: win.enlargeBy(1.25) }
        PictureItem { text: qsTr("Zoom out"); keys: "-"; onTriggered: win.enlargeBy(0.8) }
        PictureItem {
            text: qsTr("Fit the window")
            keys: "0"
            checked: !win.overview && win.zoom === 0
            onTriggered: win.enlarge(0, 0, 0)
        }
        PictureItem {
            text: qsTr("Its own size")
            keys: "1"
            checked: !win.overview && win.zoom === 1
            onTriggered: win.enlarge(1, view.width / 2, view.height / 2)
        }
        MenuItem { line: true }
        PictureItem { text: qsTr("Turn right"); keys: "^L"; onTriggered: win.turns = (win.turns + 1) % 4 }
        PictureItem { text: qsTr("Turn left"); keys: "^H"; onTriggered: win.turns = (win.turns + 3) % 4 }
    }

    MenuPopup { id: gridMenu; items: [win.openItem, win.editItem, win.wallpaperItem] }

    MenuPopup {
        id: menu
        readonly property MenuItem line: MenuItem { line: true }
        items: Array.from(viewMenu.items).concat(line, win.editItem, win.wallpaperItem)
    }
}
