// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Launcher
import Mgem.Settings
import Mgem.Toolkit

/*! A window to choose the program that starts in a place of a layout, or none. */
FrameWindow {
    id: choice

    /*! The programs, as ProgramList has them. */
    property var programs: []
    /*! What it was asked for: the name of the layout, the number of the place from 0, and the program there now. */
    property string of
    property int place
    property string current

    /*! The program with this id was chosen, or none with an empty text. */
    signal chosen(id: string)

    /*! Asks for the program of a \a place of a \a layout, which stays the one that is asked for until it is chosen. */
    function ask(layout: var, place: int) {
        choice.of = layout.name;
        choice.place = place;
        current = StripLayouts.programsOf(layout)[place] ?? "";
        finder.text = "";
        visible = true;
        finder.takeFocus();
    }

    visible: false
    title: qsTr("Program for place %1").arg(place + 1)
    form: Frame.Accessory
    implicitWidth: pixels.snap(Theme.fontSize * 34)
    implicitHeight: ok.y + ok.height + Theme.fontSize + 14 + 18
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    onCloseRequested: visible = false
    onVisibleChanged: if (visible) finder.takeFocus()

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: choice.visible = false }

    ProgramFinder {
        id: finder
        objectName: "finder"
        y: 18
        width: parent.width
        height: implicitHeight
        pixels: choice.pixels
        twice: true
        edge: 18
        programs: [{ value: "", name: qsTr("No program"), detail: "", words: "" }].concat(choice.programs)
            .map(item => Object.assign({}, item, { marked: item.value === choice.current }))
        parting: 1
        onChosen: id => {
            choice.visible = false;
            choice.chosen(id);
        }
    }
    Rectangle { y: finder.y + finder.height; width: parent.width; height: choice.pixels.line; color: Theme.ink }
    Button {
        objectName: "cancel"
        x: ok.x - width - 14
        y: ok.y
        text: qsTr("Cancel")
        pixels: choice.pixels
        onClicked: choice.visible = false
    }
    Button {
        id: ok
        objectName: "ok"
        x: choice.pixels.snap(parent.width - width - 21)
        y: choice.pixels.snap(finder.y + finder.height + 16)
        text: qsTr("Choose")
        primary: true
        enabled: finder.lit
        pixels: choice.pixels
        onClicked: finder.choose()
    }
}
