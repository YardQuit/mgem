// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! What About shows of a program, with a button that asks for it as text, for telling of a fault. */
Item {
    id: sheet

    /*! The program, an entry of Catalogue.programs. */
    required property var program
    /*! MGEM's version, or "from source". */
    property string version
    /*! MGEM's build on one line, or "". */
    property string build
    /*! What is known of the computer, as SystemFacts has it. */
    property var facts: ({})
    /*! The pixels of the screen. */
    property PixelGrid pixels: PixelGrid {}

    /*! This text is to go on the clipboard. */
    signal copyAsked(text: string)
    /*! The sheet is done with. */
    signal finished

    // A program with a version of its own has no build of MGEM's.
    readonly property var release: [
        { name: qsTr("Version"), key: "version", value: program.version ?? version },
        { name: qsTr("Build"), key: "build", value: program.version ? "" : build }
    ].filter(row => row.value)

    /*! Name, version, build, Hyprland and system, a line to each. */
    function report(): string {
        return [{ name: qsTr("Program"), value: program.name }].concat(release, [
            { name: qsTr("Hyprland"), value: facts.hyprland }, { name: qsTr("System"), value: facts.system }
        ]).filter(row => row.value).map(row => row.name + ": " + row.value).join("\n") + "\n";
    }

    /*! Puts the sheet back as it was before anything was done with it. */
    function reset() {
        copy.done = false;
    }

    // A button that has the keyboard takes Return itself.
    Keys.onReturnPressed: finished()
    Keys.onEnterPressed: finished()

    implicitWidth: pixels.snap(Theme.fontSize * 34)
    implicitHeight: buttons.y + buttons.height + 18

    Icon {
        id: icon
        x: 18
        y: 18
        name: sheet.program.icon
        ratio: sheet.pixels.ratio
    }

    Column {
        id: head
        x: icon.x + icon.width + 14
        y: 18
        width: sheet.width - x - 18
        Label { objectName: "name"; width: parent.width; text: sheet.program.name; font.bold: true; wrapMode: Text.Wrap }
        Label { objectName: "sentence"; width: parent.width; text: sheet.program.sentence; wrapMode: Text.Wrap }
    }

    FactRows {
        id: rows
        x: 18
        y: sheet.pixels.snap(Math.max(head.y + head.height, icon.y + icon.height) + 14)
        width: sheet.width - 36
        pixels: sheet.pixels
        facts: sheet.release.concat([
            { name: qsTr("Author"), key: "author", value: "Michael A Jones" },
            { name: qsTr("Copyright"), key: "copyright", value: "(C) 2026 Michael A Jones" },
            { name: qsTr("Licence"), key: "licence", value: qsTr("GNU General Public License, version 3 or later") },
            { name: qsTr("Rests on"), key: "restsOn", value: sheet.program.restsOn ?? "" }
        ]).filter(row => row.value)
    }

    Label {
        id: terms
        objectName: "terms"
        x: 18
        y: sheet.pixels.snap(rows.y + rows.height + 14)
        width: sheet.width - 36
        text: qsTr("It is free software, which you may share and change on the terms of the licence. "
            + "It comes with absolutely no warranty.")
        wrapMode: Text.Wrap
    }

    Item {
        id: buttons
        x: 21
        y: sheet.pixels.snap(terms.y + terms.height + 18)
        width: sheet.width - 42
        height: ok.height

        Button {
            id: copy
            property bool done: false
            objectName: "copy"
            text: done ? qsTr("Copied") : qsTr("Copy")
            pixels: sheet.pixels
            onClicked: {
                done = true;
                sheet.copyAsked(sheet.report());
            }
        }
        Button {
            id: ok
            objectName: "ok"
            x: sheet.pixels.snap(parent.width - width)
            text: qsTr("OK")
            primary: true
            pixels: sheet.pixels
            onClicked: sheet.finished()
        }
    }
}
