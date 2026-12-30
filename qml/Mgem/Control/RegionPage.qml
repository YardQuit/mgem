// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Region
import Mgem.Toolkit

/*! How dates, numbers and money are written, apart from the language. */
Page {
    id: page

    /*! The regions there are, as Regions.known returns them. */
    property var known: []
    /*! The region of the computer, in the form of the properties of SystemRegion. */
    property var computer: ({})

    /*! Another region is to be chosen from the list. */
    signal regionRequested
    /*! Another region for the whole computer is to be chosen from the list. */
    signal computerRegionRequested

    // Every form has its day, month and hour apart in this one.
    readonly property date example: new Date(2026, 11, 28, 18, 30)

    title: qsTr("Region")

    SettingLine {
        page: page
        label: qsTr("Region")
        words: qsTr("language country locale format money numbers")
        Button {
            objectName: "region"
            width: parent.width - 4
            text: Search.nameOf(page.values.region, Regions.forAccount(page.known, page.computer.region ?? ""))
            enabled: page.known.length > 0
            pixels: page.pixels
            onClicked: page.regionRequested()
        }
    }

    SettingLine {
        page: page
        label: qsTr("For the whole computer")
        fullName: qsTr("Region of the whole computer")
        words: qsTr("system locale login screen new accounts country language formats money numbers paper measures")
        Button {
            objectName: "computerRegion"
            width: parent.width - 4
            text: page.computer.known ? Search.nameOf(page.computer.region, Regions.forComputer(page.known)) : ""
            enabled: page.known.length > 0 && (page.computer.known ?? false) && !page.computer.busy
            pixels: page.pixels
            onClicked: page.computerRegionRequested()
        }
    }

    SettingLine {
        page: page
        label: qsTr("Looks like")
        words: qsTr("example format")
        Label {
            objectName: "example"
            width: parent.width
            y: page.pixels.snap((parent.height - height) / 2)
            text: [Format.moment(page.example), Format.day(page.example, "dddd"), Format.money(1234.5)].join("   ")
            elide: Text.ElideRight
        }
    }

    Label {
        width: page.width
        text: qsTr("Your region: MGEM follows at once, other programs from the next login. The computer's counts "
            + "from its next start, for the login screen, new accounts and those who have chosen none.")
        wrapMode: Text.Wrap
    }

    Label {
        objectName: "regionTrouble"
        width: page.width
        visible: text !== ""
        text: page.computer.trouble ?? ""
        color: Theme.error
        wrapMode: Text.Wrap
    }
}
