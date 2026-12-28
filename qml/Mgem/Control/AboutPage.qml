// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! What the computer is and what runs on it. */
Page {
    id: page

    /*! What is known, by name, as SystemFacts has it. */
    property var facts: ({})

    title: qsTr("About")
    words: qsTr("version computer system")

    Repeater {
        model: [
            { name: qsTr("MGEM"), fact: "mgem" }, { name: qsTr("Hyprland"), fact: "hyprland" },
            { name: qsTr("System"), fact: "system" }, { name: qsTr("Kernel"), fact: "kernel" },
            { name: qsTr("Computer"), fact: "computer" }, { name: qsTr("Processor"), fact: "processor" },
            { name: qsTr("Memory"), fact: "memory" }, { name: qsTr("Graphics"), fact: "graphics" },
            { name: qsTr("Disk"), fact: "disk" }
        ].filter(row => page.facts[row.fact])

        Item {
            id: row
            required property var modelData
            width: page.width
            height: page.pixels.snap(Math.max(name.height, text.height))
            Label { id: name; text: row.modelData.name }
            Label {
                id: text
                objectName: "fact-" + row.modelData.fact
                x: page.labelWidth
                width: parent.width - x
                text: page.facts[row.modelData.fact]
                wrapMode: Text.Wrap
            }
        }
    }
}
