// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Files
import Mgem.Toolkit

/*!
    Many pictures, small, to choose one from. Only those in view are read, and stay on the disk, so
    that they are there at once the next time.
*/
GridView {
    id: grid

    /*! The pictures, as URIs. */
    property var pictures: []
    /*! The path of the folder for the small ones, as in PictureReader. */
    required property string work
    /*! Whether one click opens a picture. */
    property bool oneClick: false
    /*! Whether it is looked at. Nothing is read otherwise. */
    property bool active: true
    property PixelGrid pixels: PixelGrid {}
    /*! The selected picture, or empty. */
    readonly property string selected: pictures[currentIndex] ?? ""

    /*! The picture is to be shown large. */
    signal opened(uri: string)
    /*! The right button was pressed at \a x, \a y. The picture there is then selected. */
    signal menuRequested(x: real, y: real)

    readonly property int columns: Math.max(1, Math.floor((width - 2 * leftMargin) / 168))
    readonly property int side: Math.ceil(150 * pixels.ratio)
    // The rows in view and one more, so that the next is there when it is scrolled to.
    readonly property int firstShown: Math.max(0, Math.floor((contentY - originY) / cellHeight)) * columns
    readonly property int manyShown: (Math.ceil(height / cellHeight) + 2) * columns

    /*! Selects a picture and brings it into view. */
    function select(uri: string) {
        currentIndex = pictures.indexOf(uri);
        if (currentIndex >= 0)
            positionViewAtIndex(currentIndex, GridView.Contain);
    }

    /*! Selects the one a page further down, or up with \a by -1. Returns whether there is one. */
    function page(by: int): bool {
        const next = PageKeys.further(currentIndex, by * PageKeys.rows(height, cellHeight) * columns, count);
        if (next < 0)
            return false;
        currentIndex = next;
        return true;
    }

    /*! Reads again what has changed. */
    function refresh() {
        reader.refresh();
    }

    function wantFor(uri: string): var {
        return { uri: uri, width: side, height: side };
    }

    // The selected one stays so when others come or go.
    property string kept
    onCurrentIndexChanged: if (selected !== "") kept = selected
    onPicturesChanged: {
        const at = pictures.indexOf(kept);
        currentIndex = at >= 0 ? at : Math.min(Math.max(0, currentIndex), pictures.length - 1);
    }

    model: pictures.length
    leftMargin: 14
    topMargin: 10
    bottomMargin: 10
    cellWidth: pixels.snap((width - 2 * leftMargin) / columns)
    cellHeight: pixels.snap(150 + Theme.smallFontSize + 30)
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    // The bars of the window scroll; dragging does not.
    acceptedButtons: Qt.NoButton
    keyNavigationEnabled: true
    highlightMoveDuration: 0

    Accessible.role: Accessible.List

    Keys.onReturnPressed: if (selected !== "") opened(selected)
    Keys.onEnterPressed: if (selected !== "") opened(selected)
    Keys.onPressed: event => {
        // The letters beside the arrows, as for windows.
        const move = event.modifiers !== Qt.NoModifier ? undefined : { [Qt.Key_H]: moveCurrentIndexLeft, [Qt.Key_J]: moveCurrentIndexDown,
            [Qt.Key_K]: moveCurrentIndexUp, [Qt.Key_L]: moveCurrentIndexRight }[event.key];
        if (move) {
            move();
            event.accepted = true;
            return;
        }
        const by = event.key === Qt.Key_PageDown ? 1 : event.key === Qt.Key_PageUp ? -1 : 0;
        if (by) {
            event.accepted = page(by);
            return;
        }
        const to = { [Qt.Key_Home]: 0, [Qt.Key_End]: count - 1 }[event.key];
        if (to === undefined || count === 0)
            return;
        currentIndex = to;
        event.accepted = true;
    }

    PictureReader {
        id: reader
        folder: grid.work
        atOnce: 3
        remembers: true
        wanted: grid.active ? grid.pictures.slice(grid.firstShown, grid.firstShown + grid.manyShown).map(grid.wantFor) : []
    }

    delegate: Item {
        id: cell
        required property int index
        readonly property string uri: grid.pictures[index] ?? ""
        readonly property var want: grid.wantFor(uri)
        readonly property var result: reader.result(want)
        readonly property bool lit: GridView.isCurrentItem

        objectName: "picture" + index
        width: grid.cellWidth
        height: grid.cellHeight

        Accessible.role: Accessible.ListItem
        Accessible.name: Listing.shown(Listing.nameOf(uri))
        Accessible.selected: lit

        Rectangle {
            x: grid.pixels.snap((cell.width - width) / 2)
            y: 4
            width: 162
            height: 162
            color: "transparent"
            border.width: cell.lit ? 2 : 0
            border.color: Theme.ink
        }

        Image {
            id: small
            // The PNG that was gone and is read once more.
            property string repeated: ""
            x: grid.pixels.snap((cell.width - width) / 2)
            y: grid.pixels.snap(10 + (150 - height) / 2)
            width: sourceSize.width > 0 ? implicitWidth / grid.pixels.ratio : 0
            height: sourceSize.height > 0 ? implicitHeight / grid.pixels.ratio : 0
            source: cell.result?.file ?? ""
            asynchronous: true
            cache: false
            onStatusChanged: {
                if (status !== Image.Error || repeated === cell.uri)
                    return;
                repeated = cell.uri;
                reader.repeat(cell.want);
            }
        }

        // Until it is read, and for one that cannot be.
        Icon {
            x: grid.pixels.snap((cell.width - size) / 2)
            y: grid.pixels.snap(10 + (150 - size) / 2)
            visible: small.status !== Image.Ready
            opacity: cell.result?.problem ? 1 : 0.35
            name: cell.result?.problem ? "unknown" : "image-x-generic"
            ratio: grid.pixels.ratio
        }

        Label {
            x: 6
            y: 170
            width: cell.width - 12
            horizontalAlignment: Text.AlignHCenter
            text: Listing.shown(Listing.nameOf(cell.uri))
            elide: Text.ElideMiddle
            font.pixelSize: Theme.smallFontSize
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                grid.forceActiveFocus();
                grid.currentIndex = cell.index;
                if (mouse.button === Qt.RightButton) {
                    const at = mapToItem(grid, mouse.x, mouse.y);
                    grid.menuRequested(at.x, at.y);
                } else if (grid.oneClick) {
                    grid.opened(cell.uri);
                }
            }
            onDoubleClicked: mouse => {
                if (mouse.button === Qt.LeftButton && !grid.oneClick)
                    grid.opened(cell.uri);
            }
        }
    }
}
