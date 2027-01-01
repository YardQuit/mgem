// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Files
import Mgem.Toolkit
import "ColourForms.js" as ColourForms

/*! All that is said of one colour: how it is written, its nearest in MGEM's palette, and how it goes with another. */
Column {
    id: facts

    /*! The colour, as "#rrggbb". */
    required property string colour
    /*! The name that the person gave it, or empty. */
    property string name
    /*! The name of the one in MGEM's palette that looks most like it. */
    property string nearest
    /*! The colour that it is compared with. */
    property string other: "#ffffff"
    /*! The form that is copied, and the names of all, as ColourForms.js has them. */
    property string form
    property var formNames: ({})
    property PixelGrid pixels: PixelGrid {}
    /*! How much of the right end of the last line something else has. */
    property real spared: 0

    /*! The colour is to be copied in this \a form, now and later. */
    signal asked(form: string)
    /*! Others are to be compared with this one. */
    signal compareAsked
    /*! It is to be the accent colour. */
    signal accentAsked

    readonly property real contrast: Contrast.contrast(colour, other)

    spacing: 10

    Row {
        spacing: 14
        Rectangle {
            width: facts.pixels.snap(Theme.fontSize * 5)
            height: facts.pixels.snap(Theme.fontSize * 3)
            radius: 6
            color: facts.colour
            border.width: facts.pixels.line
            border.color: Theme.ink
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            Label { text: Listing.shown(facts.name) || facts.colour; font.bold: true }
            Label { text: qsTr("Nearest in MGEM's palette: %1").arg(facts.nearest) }
        }
    }

    // A form is copied by a press, and the one that Ctrl+C copies is marked.
    Grid {
        id: forms
        // The longest, OKLCH, is to be seen whole.
        columns: facts.width < Theme.fontSize * 43 ? 1 : 2
        rowSpacing: 6
        columnSpacing: 10
        Repeater {
            model: ColourForms.forms
            Button {
                required property string modelData
                objectName: modelData
                width: facts.pixels.snap((facts.width + 10) / forms.columns - 10)
                text: `${facts.formNames[modelData] ?? modelData}  ${ColourForms.written(facts.colour, modelData)}`
                checked: facts.form === modelData
                pixels: facts.pixels
                onClicked: facts.asked(modelData)
            }
        }
    }

    Row {
        spacing: 10
        Rectangle {
            width: facts.pixels.snap(sample.implicitWidth + 24)
            height: facts.pixels.snap(Theme.fontSize + 14)
            radius: 6
            color: facts.other
            border.width: facts.pixels.line
            border.color: Theme.ink
            Label { id: sample; anchors.centerIn: parent; text: qsTr("Text"); font.bold: true; color: facts.colour }
        }
        Label {
            objectName: "contrast"
            height: facts.pixels.snap(Theme.fontSize + 14)
            verticalAlignment: Text.AlignVCenter
            // The figures of the web's accessibility rules. Rounded down, so that none seems to reach one by mistake.
            text: qsTr("%1 to 1 on %2: %3").arg((Math.floor(facts.contrast * 10) / 10).toFixed(1)).arg(facts.other)
                .arg(facts.contrast >= 4.5 ? qsTr("text can be read") : facts.contrast >= 3 ? qsTr("for large text")
                    : qsTr("too little for text"))
        }
    }

    Flow {
        width: parent.width - facts.spared
        spacing: 10
        Button {
            objectName: "compare"
            text: qsTr("Compare others with it")
            pixels: facts.pixels
            onClicked: facts.compareAsked()
        }
        Button {
            objectName: "accent"
            text: qsTr("Use as accent colour")
            pixels: facts.pixels
            onClicked: facts.accentAsked()
        }
    }
}
