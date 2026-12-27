// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Toolkit

/*! A window with the installed programs as icons. One that is opened is started. */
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

    title: qsTr("Programs")
    info: grid.selected?.detail || qsTr("%1 programs").arg(programs.length)
    implicitWidth: 700
    implicitHeight: 480
    flickable: grid
    onCloseRequested: finished()
    onClosed: finished()
    onProgramsChanged: grid.show(programs, [])
    Component.onCompleted: grid.forceActiveFocus()

    FileGrid {
        id: grid
        anchors.fill: parent
        pixels: win.pixels
        onOpened: item => win.started(item.value)

        Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }
    }
}
