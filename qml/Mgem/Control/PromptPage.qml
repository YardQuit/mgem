// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*!
    The prompt of Bash in terminals: what it shows, with a picture of it. The tag that MGEM's terminal puts in its
    title is beside the prompt's own tag for a remote shell.
*/
Page {
    id: page

    /*! The prompt, in the form of the properties of TerminalPrompt. */
    property var prompt: ({})
    /*! The colours of the theme in use, which terminals are given. */
    property var colours

    /*! The prompt is to be loaded in toolboxes too, or no longer. */
    signal toolboxesAsked(on: bool)
    /*! It is to be put on another computer, or taken away from one with \a remove. */
    signal computerAsked(remove: bool)

    title: qsTr("Terminal prompt")
    words: qsTr("bash shell command line git")

    readonly property var terminalColours: colours ? Palette.terminal(colours) : []
    // Where each name of a colour stands among the sixteen of a terminal.
    readonly property var places: ({ red: 1, green: 2, yellow: 3, blue: 4, purple: 5, cyan: 6, white: 7 })

    component Part: SettingChoice {
        page: page
    }

    Part { label: qsTr("Prompt"); fullName: qsTr("MGEM's prompt"); setting: "prompt" }

    Rectangle {
        objectName: "promptPicture"
        width: page.width
        height: page.pixels.snap(picture.height + 16)
        color: page.colours?.paper ?? Theme.paper
        border.color: Theme.ink
        border.width: page.pixels.line
        Accessible.role: Accessible.Graphic
        Accessible.name: qsTr("A picture of the prompt")

        Column {
            id: picture
            x: 8
            y: 8
            width: parent.width - 16

            Repeater {
                model: page.prompt.lines ?? []
                Flow {
                    id: row
                    required property var modelData
                    width: picture.width
                    // An empty line is as high as any other.
                    height: Math.max(implicitHeight, Theme.fontSize + 4)

                    Repeater {
                        model: row.modelData
                        Label {
                            required property var modelData
                            text: modelData.text
                            color: page.terminalColours[page.places[modelData.colour]] ?? page.colours?.ink ?? Theme.ink
                            font.family: page.values.terminalFont || page.values.font
                            font.bold: modelData.bold
                        }
                    }
                }
            }

            Label {
                objectName: "promptWithout"
                width: parent.width
                visible: !(page.prompt.lines?.length > 0)
                text: page.prompt.present === false ? qsTr("The prompt needs the package mgem-prompt.")
                    : page.prompt.lines ? qsTr("The system's own prompt is shown.") : qsTr("Reading...")
                wrapMode: Text.Wrap
            }
        }
    }

    Part { label: qsTr("Sudo tag"); fullName: qsTr("Tag for sudo privileges"); setting: "promptSudo" }
    Part { label: qsTr("Remote tag"); fullName: qsTr("Tag for a remote shell"); words: qsTr("ssh"); setting: "promptRemote" }
    Part {
        label: qsTr("SSH in title")
        fullName: qsTr("Tag in the terminal's title while ssh runs")
        words: qsTr("remote shell mgem-terminal")
        setting: "terminalRemote"
    }
    Part {
        label: qsTr("Container tag")
        fullName: qsTr("Tag for a container")
        words: qsTr("toolbox distrobox podman")
        setting: "promptContainer"
    }
    Part { label: qsTr("Git"); fullName: qsTr("Git in the prompt"); words: qsTr("branch repository"); setting: "promptGit" }
    Part {
        label: qsTr("Git counts")
        fullName: qsTr("What git counts in the prompt")
        words: qsTr("changes status")
        setting: "promptCounts"
    }
    Part {
        label: qsTr("Time taken")
        fullName: qsTr("Time that a command took")
        words: qsTr("duration slow")
        setting: "promptTime"
    }
    Part {
        label: qsTr("Folders")
        fullName: qsTr("Folders shown in the prompt")
        words: qsTr("path directory")
        setting: "promptFolders"
        choices: [1, 2, 3, 4, 5].map(value => ({ name: String(value), value: value }))
    }
    Part {
        label: qsTr("Lines")
        fullName: qsTr("Lines of the prompt")
        setting: "promptLines"
        choices: [{ name: qsTr("One"), value: 1 }, { name: qsTr("Two"), value: 2 }]
    }
    Part {
        label: qsTr("Also in toolboxes")
        fullName: qsTr("Prompt in toolboxes")
        words: qsTr("distrobox container bashrc")
        setting: "toolboxes"
        offered: !!page.prompt.toolboxes
        chosen: page.prompt.toolboxes?.on ?? false
        ask: on => page.toolboxesAsked(on)
    }

    Label {
        objectName: "toolboxesLine"
        width: page.width
        visible: !!page.prompt.toolboxes
        text: visible ? qsTr("A toolbox or Distrobox does not read the computer's /etc/profile.d. On puts this line "
            + "into %1 at once, and Off takes it away; Cancel does not take it back.\n%2")
            .arg(page.prompt.toolboxes.file).arg(page.prompt.toolboxes.line) : ""
        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
    }

    Label {
        objectName: "toolboxesTrouble"
        width: page.width
        visible: text !== ""
        text: page.prompt.trouble ?? ""
        color: Theme.error
        wrapMode: Text.Wrap
    }

    SettingLine {
        page: page
        label: qsTr("Other computers")
        fullName: qsTr("Prompt on another computer")
        words: qsTr("ssh send remote server bashrc remove")
        offered: page.prompt.present !== false

        Button {
            objectName: "promptPut"
            text: qsTr("Put on a computer...")
            pixels: page.pixels
            onClicked: page.computerAsked(false)
        }
        Button {
            objectName: "promptRemove"
            text: qsTr("Take it away...")
            pixels: page.pixels
            onClicked: page.computerAsked(true)
        }
    }

    Label {
        width: page.width
        text: qsTr("Open terminals follow at their next Enter. A prompt that you set yourself in ~/.bashrc, such as "
            + "Starship, is left alone.")
        wrapMode: Text.Wrap
    }
}
