// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Menus
import Mgem.Toolkit

/*! A window that plays a recording of the folder for them. */
SmallWindow {
    id: win

    /*! The recording, as a URI. */
    required property string recording
    /*! The path of the folder for recordings. */
    required property string folder
    /*! The path of a folder in memory, for a copy of the recording. */
    required property string work

    /*! The window is done with. */
    signal finished

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu]

    title: Listing.shown(Listing.nameOf(recording))
    info: [view.measure, view.paused ? qsTr("Paused") : ""].filter(text => text).join("  ")
    implicitWidth: 760
    implicitHeight: 560
    least: Qt.size(260, 200)
    onCloseRequested: finished()
    onClosed: finished()

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: win.finished() }
    Shortcut { sequence: "Space"; onActivated: view.paused = !view.paused }

    TakenView {
        id: view
        anchors.fill: parent
        file: Listing.pathOf(win.recording)
        moving: true
        folder: win.folder
        work: win.work
        pixels: win.pixels
    }

    AppMenu {
        id: fileMenu
        title: qsTr("File")
        MenuItem { text: qsTr("Pause"); checked: view.paused; onTriggered: view.paused = !view.paused }
        MenuItem { line: true }
        MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.finished() }
    }
}
