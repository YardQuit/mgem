// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit
import "ProgramRules.js" as ProgramRules

/*! A box to type in, and below it the programs that fit what is typed, with the best one lit. */
Item {
    id: finder

    /*! The programs, as ProgramList has them. */
    property var programs: []
    property PixelGrid pixels: PixelGrid {}
    /*! What is typed. */
    property alias text: entry.text
    /*! How many programs are shown at a time. */
    property int rows: 8
    /*! What stands in the list when there are no programs at all. */
    property string empty: qsTr("Nothing found.")
    /*! Whether the first one is lit before anything is typed. */
    property bool eager: true
    /*! Whether it takes two clicks to choose one, as in PickList. */
    property alias twice: list.twice
    /*! The number of programs above a line that is there until something is typed, or 0. */
    property int parting: 0
    /*! The room at both sides of the box to type in. */
    property real edge: 12
    /*! Whether one is lit. */
    readonly property bool lit: list.currentIndex >= 0

    /*! The program with this id was chosen. */
    signal chosen(id: string)

    /*! Takes the keyboard. */
    function takeFocus() {
        entry.takeFocus();
    }

    /*! Chooses the one that is lit. */
    function choose() {
        list.choose();
    }

    // It keeps its height, so that nothing jumps while someone types.
    implicitHeight: list.y + list.height

    TextBox {
        id: entry
        objectName: "entry"
        x: finder.edge
        width: parent.width - 2 * finder.edge
        label: qsTr("Program")
        pixels: finder.pixels
        onAccepted: list.choose()
        Keys.onPressed: event => {
            const turned = PageKeys.way(event.key, event.modifiers);
            const by = { [Qt.Key_Down]: 1, [Qt.Key_Up]: -1 }[event.key];
            event.accepted = turned !== 0 || by !== undefined;
            if (turned)
                list.page(turned);
            else if (by && list.count > 0)
                list.currentIndex = Math.max(0, Math.min(list.count - 1, list.currentIndex + by));
        }
    }

    PickList {
        id: list
        objectName: "list"
        y: finder.pixels.snap(entry.height + finder.edge)
        width: parent.width
        height: finder.rows * rowHeight
        clip: true
        searched: finder.text
        first: finder.eager || finder.text !== ""
        parting: finder.text === "" ? finder.parting : 0
        items: ProgramRules.ranked(finder.programs, finder.text)
        pixels: finder.pixels
        onChosen: id => finder.chosen(id)

        Label {
            x: 18
            y: 8
            width: parent.width - 36
            visible: list.count === 0
            text: finder.programs.length > 0 ? qsTr("Nothing found.") : finder.empty
            wrapMode: Text.Wrap
        }
    }

    ScrollBar {
        x: parent.width - width - 5
        y: list.y + 5
        height: list.height - 10
        overlay: true
        flickable: list
        pixels: finder.pixels
    }
}
