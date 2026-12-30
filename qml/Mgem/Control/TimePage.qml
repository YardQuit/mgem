// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Region
import Mgem.Toolkit

/*! The time zone and the time of the computer. A change holds for everyone, is made at once and stays. */
Page {
    id: page

    /*! The zone and where the time comes from, in the form of the properties of TimeDate. */
    property var time: ({})
    readonly property bool known: (time.zone ?? "") !== ""
    readonly property bool byHand: known && !time.automatic
    readonly property bool free: known && !time.busy

    /*! Another zone is to be chosen from the list. */
    signal zoneRequested
    /*! The time is to come from the network, or no longer. */
    signal automaticAsked(on: bool)
    /*! The clock is to be set to this, in milliseconds since 1970. */
    signal timeAsked(moment: real)

    // Whether something was typed that is not set yet.
    property bool typed: false

    function set() {
        if (!typed)
            return;
        const moment = Zones.read(box.text, Date.now());
        misread.visible = isNaN(moment);
        if (misread.visible || !free)
            return;
        typed = false;
        timeAsked(moment);
    }

    onByHandChanged: typed = false

    // What the clock says is there to be corrected, and goes on until someone is at it.
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: page.visible && page.byHand && !page.typed && !box.typing
        onTriggered: {
            misread.visible = false;
            box.text = Zones.written(new Date());
        }
    }

    title: qsTr("Date and time")

    SettingLine {
        page: page
        label: qsTr("Time zone")
        words: qsTr("city clock")
        Button {
            objectName: "zone"
            width: parent.width - 4
            text: page.time.zoneName ?? ""
            enabled: page.free
            pixels: page.pixels
            onClicked: page.zoneRequested()
        }
    }

    SettingLine {
        page: page
        label: qsTr("From network")
        fullName: qsTr("Time from the network")
        words: qsTr("ntp automatic set clock by hand")
        Repeater {
            model: [{ name: qsTr("On"), value: true }, { name: qsTr("Off"), value: false }]
            Button {
                required property var modelData
                objectName: "automatic-" + modelData.value
                text: modelData.name
                checked: page.known && page.time.automatic === modelData.value
                enabled: page.free && (page.time.canAutomatic ?? false)
                pixels: page.pixels
                onClicked: page.automaticAsked(modelData.value)
            }
        }
    }

    SettingLine {
        offered: page.byHand
        page: page
        label: qsTr("Set it to")
        fullName: qsTr("Set the time")
        words: qsTr("clock by hand")
        TextBox {
            id: box
            objectName: "moment"
            width: parent.width - put.width - 14
            label: qsTr("Year-month-day hours:minutes")
            pixels: page.pixels
            onAccepted: page.set()
            onEdited: {
                misread.visible = false;
                page.typed = true;
            }
        }
        Button {
            id: put
            objectName: "set"
            text: qsTr("Set")
            enabled: page.free && page.typed
            pixels: page.pixels
            onClicked: page.set()
        }
    }

    Label {
        id: misread
        objectName: "misread"
        visible: false
        width: page.width
        text: qsTr("There is no such time. Write it as %1.").arg("2026-12-31 18:30")
        wrapMode: Text.Wrap
    }

    Label {
        objectName: "timeTrouble"
        width: page.width
        visible: text !== ""
        text: page.time.trouble ?? ""
        color: Theme.error
        wrapMode: Text.Wrap
    }
}
