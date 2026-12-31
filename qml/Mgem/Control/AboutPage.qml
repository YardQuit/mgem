// SPDX-License-Identifier: GPL-3.0-or-later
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
    /*! The window is wanted in which usual settings are put back. */
    signal usualAsked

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
    words: qsTr("version build computer system")

    Item {
        width: page.width
        height: stone.height

        Icon {
            id: stone
            objectName: "stone"
            name: "mgem-symbolic"
            ratio: page.pixels.ratio
        }
        Label {
            x: page.pixels.snap(stone.width + 14)
            y: page.pixels.snap((stone.height - height) / 2)
            text: "MGEM"
            font.bold: true
            font.pixelSize: 2 * Theme.fontSize
        }
    }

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
        color: Theme.error
        wrapMode: Text.Wrap
    }

    FactRows {
        width: page.width
        spacing: page.spacing
        labelWidth: page.labelWidth
        pixels: page.pixels
        facts: [
            { name: qsTr("MGEM"), key: "mgem" }, { name: qsTr("Hyprland"), key: "hyprland" },
            { name: qsTr("System"), key: "system" }, { name: qsTr("Kernel"), key: "kernel" },
            { name: qsTr("Processor"), key: "processor" },
            { name: qsTr("Memory"), key: "memory" }, { name: qsTr("Graphics"), key: "graphics" },
            { name: qsTr("Disk"), key: "disk" }
        ].filter(row => page.facts[row.key]).map(row => Object.assign({ value: page.facts[row.key] }, row))
    }

    SettingLine {
        page: page
        label: qsTr("Settings")
        fullName: qsTr("Put back usual settings")
        words: qsTr("reset default factory restore undo broken")
        Button {
            objectName: "usual"
            text: qsTr("Put back usual settings...")
            pixels: page.pixels
            onClicked: page.usualAsked()
        }
    }
}
