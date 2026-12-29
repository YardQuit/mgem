// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Menus
import Mgem.Toolkit
import "ProgramRules.js" as ProgramRules

/*!
    A window with the installed programs as icons. One that is opened is started. Typing narrows them
    down, as ProgramRules.ranked does.
*/
FrameWindow {
    id: win

    /*! The programs, as ProgramList has them. */
    property var programs: []
    /*! Whether one click opens, as in FileGrid. */
    property alias oneClick: grid.oneClick

    /*! The program with this id is to be started. */
    signal started(id: string)
    /*! The window is done with. */
    signal finished

    /*! What the window adds to the menu bar. */
    readonly property var menus: [viewMenu]

    title: qsTr("Programs")
    info: grid.selected?.detail || qsTr("%1 programs").arg(programs.length)
    implicitWidth: 700
    implicitHeight: 480
    flickable: grid
    onCloseRequested: finished()
    onClosed: finished()
    onProgramsChanged: search.show(programs, [])

    FileSearch {
        id: search
        width: parent.width
        height: implicitHeight
        grid: grid
        pixels: win.pixels
        match: (items, text) => ProgramRules.ranked(items, text)
    }

    AppMenu {
        id: viewMenu
        title: qsTr("View")
        role: "view"

        MenuItem { text: qsTr("Find..."); keys: "^F"; onTriggered: search.find() }
    }

    FileGrid {
        id: grid
        anchors { top: search.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
        pixels: win.pixels
        onOpened: item => win.started(item.value)

        Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }
    }
}
