// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*!
    The stored fingers: a click on a finger adds it, or offers to remove one that is there.
    They belong to the account and change at once.
*/
Page {
    id: page

    /*! The reader and the fingers, in the form of the properties of Fingers. */
    property var fingers: ({})
    readonly property var stored: fingers.stored ?? []
    readonly property string adding: fingers.adding ?? ""
    readonly property bool busy: fingers.busy ?? false
    /*! The stored finger that was clicked, or empty. */
    property string chosen

    readonly property var names: ({
        "left-little-finger": qsTr("left little finger"), "left-ring-finger": qsTr("left ring finger"),
        "left-middle-finger": qsTr("left middle finger"), "left-index-finger": qsTr("left index finger"),
        "left-thumb": qsTr("left thumb"), "right-thumb": qsTr("right thumb"),
        "right-index-finger": qsTr("right index finger"), "right-middle-finger": qsTr("right middle finger"),
        "right-ring-finger": qsTr("right ring finger"), "right-little-finger": qsTr("right little finger")
    })

    /*! A finger is to be added, or, when it is empty, adding is to stop. */
    signal addAsked(finger: string)
    /*! A stored finger is to be removed. */
    signal removeAsked(finger: string)

    title: qsTr("Fingers")
    words: qsTr("fingerprint reader")
    offered: fingers.present ?? false
    onVisibleChanged: chosen = ""

    component Hand: Flow {
        id: hand
        width: page.width
        property string side
        property string label
        property var order
        spacing: 6

        Label {
            width: page.pixels.snap(Theme.fontSize * 4)
            height: page.pixels.snap(Theme.fontSize + 14)
            verticalAlignment: Text.AlignVCenter
            text: hand.label
        }
        Repeater {
            model: hand.order
            Button {
                required property var modelData
                readonly property string finger: hand.side + "-" + modelData.value
                objectName: finger
                text: modelData.name
                checked: page.stored.includes(finger) || page.adding === finger
                enabled: !page.busy
                pixels: page.pixels
                Accessible.name: page.names[finger]
                onClicked: {
                    page.chosen = page.stored.includes(finger) ? finger : "";
                    if (page.chosen === "")
                        page.addAsked(finger);
                }
            }
        }
    }

    readonly property var order: [{ name: qsTr("Little"), value: "little-finger" }, { name: qsTr("Ring"), value: "ring-finger" },
        { name: qsTr("Middle"), value: "middle-finger" }, { name: qsTr("Index"), value: "index-finger" },
        { name: qsTr("Thumb"), value: "thumb" }]

    Hand { side: "left"; label: qsTr("Left"); order: page.order }
    Hand { side: "right"; label: qsTr("Right"); order: page.order.slice().reverse() }

    Row {
        width: page.width
        height: picture.height
        spacing: 20

        FingerPicture {
            id: picture
            objectName: "picture"
            ratio: page.pixels.ratio
            part: page.adding === "" ? 0
                : Math.min(1, (page.fingers.touches ?? 0) / ((page.fingers.wanted ?? 0) || 10))
        }
        Column {
            width: parent.width - picture.width - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12

            Label {
                objectName: "words"
                width: parent.width
                wrapMode: Text.Wrap
                text: {
                    const said = page.fingers.message ?? "";
                    if (page.adding !== "")
                        return said || qsTr("Touch the reader with the %1, again and again, until the picture is full.")
                            .arg(page.names[page.adding]);
                    if (page.chosen !== "" && !page.busy)
                        return qsTr("The %1 is stored.").arg(page.names[page.chosen]);
                    return said || qsTr("Click a finger to add it. The dark ones are stored.");
                }
            }
            Button {
                objectName: "act"
                visible: page.adding !== "" || page.chosen !== "" && !page.busy
                text: page.adding !== "" ? qsTr("Stop") : qsTr("Remove")
                pixels: page.pixels
                onClicked: {
                    const finger = page.chosen;
                    page.chosen = "";
                    if (page.adding !== "")
                        page.addAsked("");
                    else
                        page.removeAsked(finger);
                }
            }
        }
    }

    Rule { page: page }

    SettingChoice {
        page: page
        label: qsTr("Unlock screen")
        fullName: qsTr("Unlock the screen with a finger")
        words: qsTr("fingerprint lock")
        setting: "fingerUnlock"
    }

    Label {
        objectName: "note"
        width: page.width
        wrapMode: Text.Wrap
        text: (page.fingers.allowed ?? true)
            ? qsTr("The fingers belong to your account, so other desktops and the login screen can use them too. "
                + "After a login by finger, saved passwords stay closed until you type yours.")
            : qsTr("This system's sign-in does not take fingers yet, and so neither does the lock screen. An "
                + "administrator turns it on with: sudo authselect enable-feature with-fingerprint")
    }
}
