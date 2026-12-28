// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Region
import Mgem.Toolkit

/*! How dates, numbers and money are written, apart from the language. */
Page {
    id: page

    /*! The regions there are, as Regions.known returns them. */
    property var known: []

    /*! Another region is to be chosen from the list. */
    signal regionRequested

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
            text: Search.nameOf(page.values.region, page.known)
            enabled: page.known.length > 0
            pixels: page.pixels
            onClicked: page.regionRequested()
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
        text: qsTr("MGEM follows at once, other programs from the next login.")
        wrapMode: Text.Wrap
    }
}
