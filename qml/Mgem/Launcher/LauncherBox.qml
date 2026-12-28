// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! The inside of Launcher: what is typed, and the programs that fit it with the best one lit. */
Rectangle {
    id: box

    /*! The programs, as ProgramList has them. */
    property alias programs: finder.programs
    property alias pixels: finder.pixels
    /*! What is typed. */
    property alias text: finder.text

    /*! The program with this id is to be started. */
    signal started(id: string)

    implicitHeight: finder.y + finder.height + pixels.snap(finder.edge)
    radius: Theme.corner
    color: Theme.paper
    border.width: pixels.line
    border.color: Theme.ink
    Component.onCompleted: finder.takeFocus()

    // A click beside the lines is not one outside.
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

    ProgramFinder {
        id: finder
        x: pixels.line
        y: pixels.snap(edge)
        width: parent.width - 2 * x
        height: implicitHeight
        onChosen: id => box.started(id)
    }
}
