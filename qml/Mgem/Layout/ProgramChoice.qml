// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Launcher
import Mgem.Toolkit

/*! A window to choose a program of a layout: the one of a window, or with \l several more and more for a stack. */
FrameWindow {
    id: choice

    /*! The programs, as ProgramList has them. */
    property var programs: []
    /*! Whether it stays open for another one until it is closed. Without this "No program" can be chosen too. */
    property bool several: false
    /*! What stands under the list. */
    property string words
    /*! Whether one can be chosen now. */
    property bool free: true

    /*! The program with this id was chosen, or none with an empty text. */
    signal chosen(id: string)

    // The program there now.
    property string current

    /*! Shows the window, with the program \a current marked. */
    function ask(current: string) {
        choice.current = current;
        finder.text = "";
        visible = true;
        finder.takeFocus();
    }

    visible: false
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
        programs: choice.several ? choice.programs
            : [{ value: "", name: qsTr("No program"), detail: "", words: "" }].concat(choice.programs)
                .map(item => Object.assign({}, item, { marked: item.value === choice.current }))
        parting: choice.several ? 0 : 1
        onChosen: id => {
            if (!choice.free)
                return;
            choice.visible = choice.several;
            choice.chosen(id);
            if (!choice.several)
                return;
            text = "";
            takeFocus();
        }
    }
    Rectangle { y: finder.y + finder.height; width: parent.width; height: choice.pixels.line; color: Theme.ink }
    Label {
        id: under
        objectName: "words"
        x: 18
        y: choice.pixels.snap(finder.y + finder.height + 12)
        width: parent.width - 36
        height: text === "" ? 0 : Math.min(implicitHeight, Theme.fontSize * 4.5)
        wrapMode: Text.Wrap
        elide: Text.ElideRight
        text: choice.words
    }
    Button {
        objectName: "cancel"
        x: ok.x - width - 14
        y: ok.y
        text: choice.several ? qsTr("Done") : qsTr("Cancel")
        pixels: choice.pixels
        onClicked: choice.visible = false
    }
    Button {
        id: ok
        objectName: "ok"
        x: choice.pixels.snap(parent.width - width - 21)
        y: choice.pixels.snap(under.height > 0 ? under.y + under.height + 16 : finder.y + finder.height + 16)
        text: choice.several ? qsTr("Add") : qsTr("Choose")
        primary: true
        enabled: finder.lit && choice.free
        pixels: choice.pixels
        onClicked: finder.choose()
    }
}
