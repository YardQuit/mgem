// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! The usual programs. They are not among the settings: a choice is made at once and stays. */
Page {
    id: page

    /*! The programs, in the form of the properties of DefaultPrograms. */
    property var programs: ({})

    /*! Another program for a \a purpose is to be chosen from the list. */
    signal programRequested(purpose: string)

    title: qsTr("Default programs")
    words: qsTr("usual applications standard open files with")

    // Names a few of many kinds, and says how many more there are.
    function shortened(kinds: var): string {
        const most = 5, left = kinds.length - most + 1;
        return kinds.length <= most ? kinds.join(", ")
            : qsTr("%1 and %2 more").arg(kinds.slice(0, most - 1).join(", ")).arg(left);
    }

    component Purpose: SettingLine {
        id: line

        /*! What the program is for, by its name in DefaultRules. */
        required property string purpose
        readonly property var found: page.programs.found?.[purpose] ?? { title: "", choices: [], others: [] }

        page: page
        offered: found.choices.length > 0
        height: others.visible ? page.pixels.snap(others.y + others.height + 2) : page.lineHeight

        Button {
            objectName: "program-" + line.purpose
            width: parent.width - 4
            text: line.found.title || qsTr("None")
            enabled: !(page.programs.busy ?? false)
            pixels: page.pixels
            Accessible.name: line.fullName + ": " + text
            onClicked: page.programRequested(line.purpose)
        }

        Label {
            id: others
            objectName: "others-" + line.purpose
            // Below the button and not beside it.
            parent: line
            x: line.page.labelWidth
            y: page.lineHeight + 2
            width: line.width - x
            visible: text !== ""
            text: line.found.others
                .map(other => qsTr("With %1: %2.").arg(other.title).arg(page.shortened(other.kinds))).join("\n")
            wrapMode: Text.Wrap
        }
    }

    Purpose {
        label: qsTr("Terminal")
        fullName: qsTr("Default terminal")
        words: qsTr("console shell command line")
        purpose: "terminal"
    }
    Purpose {
        label: qsTr("Web")
        fullName: qsTr("Default web browser")
        words: qsTr("internet links html")
        purpose: "web"
    }
    Purpose {
        label: qsTr("Mail")
        fullName: qsTr("Default mail program")
        words: qsTr("email post")
        purpose: "mail"
    }
    Purpose {
        label: qsTr("Files")
        fullName: qsTr("Default file manager")
        words: qsTr("folders")
        purpose: "files"
    }
    Purpose {
        label: qsTr("Text")
        fullName: qsTr("Default text editor")
        words: qsTr("notes write")
        purpose: "text"
    }
    Purpose {
        label: qsTr("Pictures")
        fullName: qsTr("Default program for pictures")
        words: qsTr("images photos viewer")
        purpose: "pictures"
    }
    Purpose {
        label: qsTr("Music")
        fullName: qsTr("Default music player")
        words: qsTr("audio sound")
        purpose: "music"
    }
    Purpose {
        label: qsTr("Video")
        fullName: qsTr("Default video player")
        words: qsTr("films movies")
        purpose: "video"
    }
    Purpose {
        label: qsTr("PDF")
        fullName: qsTr("Default PDF reader")
        words: qsTr("documents viewer")
        purpose: "pdf"
    }

    Label {
        objectName: "programsTrouble"
        width: page.width
        visible: text !== ""
        text: page.programs.trouble ?? ""
        color: Theme.error
        wrapMode: Text.Wrap
    }

    Label {
        width: page.width
        text: page.programs.found ? qsTr("A choice holds at once, and Cancel does not take it back. Other "
            + "desktops go by it too, but for the terminal only some programs do. A program gets only the kinds of files that it says it opens.") : qsTr("Reading...")
        wrapMode: Text.Wrap
    }
}
