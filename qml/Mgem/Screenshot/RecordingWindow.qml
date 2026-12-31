// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Menus
import Mgem.Toolkit

/*!
    A window that plays a recording over and over, no larger than it is. Qt reads it here, without a sandbox, so this is
    for what mgem-keep-picture has made, and not for files from anywhere.
*/
SmallWindow {
    id: win

    /*! The recording, as a URI. */
    required property string recording

    /*! The window is done with. */
    signal finished

    readonly property bool unreadable: film.status === AnimatedImage.Error
    // In units of length, one pixel of the recording to one of the screen.
    readonly property size natural: Qt.size(film.sourceSize.width / devicePixelRatio,
        film.sourceSize.height / devicePixelRatio)

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu]

    title: Listing.shown(Listing.nameOf(recording))
    info: unreadable ? "" : [qsTr("%1 x %2").arg(film.sourceSize.width).arg(film.sourceSize.height),
        film.paused ? qsTr("Paused") : ""].filter(text => text).join("  ")
    implicitWidth: 760
    implicitHeight: 560
    least: Qt.size(260, 200)
    onCloseRequested: finished()
    onClosed: finished()

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: win.finished() }
    Shortcut { sequence: "Space"; onActivated: film.paused = !film.paused }

    AnimatedImage {
        id: film
        objectName: "film"
        readonly property real shrunk: Math.min(1, (parent.width - 24) / win.natural.width,
            (parent.height - 24) / win.natural.height)
        x: win.pixels.snap((parent.width - width) / 2)
        y: win.pixels.snap((parent.height - height) / 2)
        width: win.pixels.snap(win.natural.width * shrunk)
        height: win.pixels.snap(win.natural.height * shrunk)
        visible: status === AnimatedImage.Ready
        source: win.recording
        // All its pictures together can take more memory than there is.
        cache: false
        Accessible.role: Accessible.Animation
        Accessible.name: win.title

        MouseArea { anchors.fill: parent; onClicked: film.paused = !film.paused }
    }

    // Where a picture ends that has the colour of the window.
    Rectangle {
        x: film.x - border.width
        y: film.y - border.width
        width: film.width + 2 * border.width
        height: film.height + 2 * border.width
        visible: film.visible
        color: "transparent"
        border.width: win.pixels.line
        border.color: Theme.dim
    }

    Label {
        anchors.centerIn: parent
        visible: win.unreadable
        text: qsTr("This recording cannot be played. It may be gone.")
    }

    AppMenu {
        id: fileMenu
        title: qsTr("File")
        MenuItem { text: qsTr("Pause"); checked: film.paused; onTriggered: film.paused = !film.paused }
        MenuItem { line: true }
        MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.finished() }
    }
}
