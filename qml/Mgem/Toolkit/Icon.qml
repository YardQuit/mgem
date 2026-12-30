// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import "Drawings.js" as Drawings

/*!
    An icon in the theme's colours, drawn for the size and scale it is shown at.
    A name without a drawing shows the icon for an unknown file.
*/
Image {
    id: icon

    /*! Which icon, by its freedesktop name, such as "folder" or "application-pdf". */
    required property string name
    /*! Side of the square. Outlines are sharpest at multiples of 48. */
    property real size: 48
    /*! Screen pixels to one unit of length. */
    property real ratio: 1
    /*! Sheets of paper in a document's icon: 1, 2 or 3. */
    property int sheets: Theme.iconSheets
    /*! A sign in the corner: "link", "lock" or empty for none. */
    property string emblem: ""
    /*! A picture to show in place of a drawing, by its URL, or empty: the icon of another program. The drawing is
        shown when it cannot be read. */
    property string picture: ""
    property color ink: Theme.ink
    property color paper: Theme.paper
    property color accent: Theme.accent

    // The one that could not be read.
    property string broken: ""
    readonly property string shown: picture === broken ? "" : picture
    onStatusChanged: if (status === Image.Error) broken = picture

    width: size
    height: size
    sourceSize: shown ? Qt.size(Math.round(size * ratio), Math.round(size * ratio)) : undefined
    fillMode: Image.PreserveAspectFit
    // One from elsewhere may take its time.
    asynchronous: shown !== ""
    // In other colours a drawing is read anew, which takes a frame. The one before stays until then.
    retainWhileLoading: shown === ""

    // The colours change one after another, and a window can have a hundred icons: each is drawn once for all of them.
    readonly property var wanted: [name, size * ratio, sheets, emblem, ink, paper, accent, Theme.accentInk]
    property bool drawn: false
    onWantedChanged: if (drawn) Qt.callLater(draw)
    onShownChanged: if (drawn) draw()
    Component.onCompleted: draw()

    function draw() {
        drawn = true;
        source = shown || "data:image/svg+xml," + encodeURIComponent(Drawings.svg(name, Math.round(size * ratio), sheets, emblem,
            { ink: ink, paper: paper, accent: accent, onaccent: Theme.accentInk }));
    }

    Accessible.ignored: true
}
