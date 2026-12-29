// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.System
import Mgem.Toolkit

/*! What the computer is and what runs on it. Its name can be changed, which holds for everyone and stays. */
Page {
    id: page

    /*! What is known, by name, as SystemFacts has it. */
    property var facts: ({})
    /*! The changing of the name, in the form of the properties of ComputerName. */
    property var naming: ({})

    /*! The computer is to have this name. */
    signal nameAsked(name: string)

    readonly property string computer: facts.computer ?? ""
    // Whether something was typed that is not the name yet.
    property bool typed: false

    function rename() {
        if (!typed || naming.busy)
            return;
        misnamed.visible = !NameRules.isValid(box.text);
        if (!misnamed.visible)
            nameAsked(box.text);
    }

    // Shows the name that the computer has, unless another is being typed.
    function follow() {
        typed = typed && box.text !== computer;
        if (!typed)
            box.text = computer;
    }

    onComputerChanged: follow()
    Component.onCompleted: follow()

    title: qsTr("About")
    words: qsTr("version computer system")

    SettingLine {
        offered: page.computer !== ""
        page: page
        label: qsTr("Computer")
        fullName: qsTr("Name of the computer")
        words: qsTr("hostname host rename network")
        TextBox {
            id: box
            objectName: "computerName"
            width: parent.width - put.width - 14
            label: qsTr("Name of the computer")
            enabled: !(page.naming.busy ?? false)
            pixels: page.pixels
            onAccepted: page.rename()
            onEdited: {
                misnamed.visible = false;
                page.typed = text !== page.computer;
            }
        }
        Button {
            id: put
            objectName: "rename"
            text: qsTr("Change")
            enabled: page.typed && !(page.naming.busy ?? false)
            pixels: page.pixels
            onClicked: page.rename()
        }
    }

    Label {
        id: misnamed
        objectName: "misnamed"
        visible: false
        width: page.width
        text: qsTr("A name has letters from a to z, digits and hyphens, at most 63 in all. It does not begin or end with a hyphen.")
        wrapMode: Text.Wrap
    }

    Label {
        objectName: "nameTrouble"
        width: page.width
        visible: text !== "" && !misnamed.visible
        text: page.naming.trouble ?? ""
        wrapMode: Text.Wrap
    }

    Repeater {
        model: [
            { name: qsTr("MGEM"), fact: "mgem" }, { name: qsTr("Hyprland"), fact: "hyprland" },
            { name: qsTr("System"), fact: "system" }, { name: qsTr("Kernel"), fact: "kernel" },
            { name: qsTr("Processor"), fact: "processor" },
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
