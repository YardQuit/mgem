// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! The window on the locked screen: the time, who is logged in, and a box for the password. */
Item {
    id: dialog

    property string time
    property string date
    /*! Who is logged in. */
    property string name
    /*! The keyboard layout in use, or empty when there is only one. */
    property string layout
    /*! What is to be said, such as that the password was wrong. */
    property string message
    /*! Whether the message says that something went wrong. */
    property bool wrong: false
    /*! What is typed. The dialogs of several screens share it. */
    property string typed
    /*! Whether dots are shown in place of what is typed. */
    property bool secret: true
    /*! Whether something can be typed now. */
    property bool ready: true
    property real ratio: 1

    /*! Something was typed. */
    signal edited(text: string)
    /*! What is typed is to be checked. */
    signal accepted
    /*! The layout was clicked. */
    signal layoutRequested

    implicitWidth: frame.pixels.snap(Theme.fontSize * 28)
    implicitHeight: frame.pixels.snap(column.implicitHeight + Theme.fontSize + 14 + 44)

    onReadyChanged: if (ready) box.takeFocus()
    Component.onCompleted: box.takeFocus()

    Frame {
        id: frame
        anchors.fill: parent
        form: Frame.Accessory
        closable: false
        title: qsTr("Locked")
        ratio: dialog.ratio

        Column {
            id: column
            x: 22
            y: 20
            width: parent.width - 44
            spacing: 14

            Label {
                objectName: "time"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: dialog.time
                font.pixelSize: Theme.fontSize * 3.4
                font.weight: Font.DemiBold
            }
            Label {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: dialog.date
            }
            Label {
                objectName: "name"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                topPadding: 8
                text: dialog.name
                elide: Text.ElideRight
                font.weight: Font.DemiBold
            }
            Row {
                width: parent.width
                spacing: 12

                TextBox {
                    id: box
                    objectName: "password"
                    width: parent.width - unlock.width - 15 - (layout.visible ? layout.width + 12 : 0)
                    height: unlock.height
                    label: qsTr("Password")
                    secret: dialog.secret
                    enabled: dialog.ready
                    pixels: frame.pixels
                    onEdited: dialog.edited(text)
                    onAccepted: dialog.accepted()
                    // Typing breaks a plain binding.
                    Binding on text { value: dialog.typed }
                    Keys.onEscapePressed: dialog.edited("")
                }
                Button {
                    id: layout
                    objectName: "layout"
                    visible: dialog.layout !== ""
                    text: dialog.layout
                    pixels: frame.pixels
                    onClicked: {
                        dialog.layoutRequested();
                        box.takeFocus();
                    }
                }
                Button {
                    id: unlock
                    objectName: "unlock"
                    text: qsTr("Unlock")
                    primary: true
                    enabled: dialog.ready
                    pixels: frame.pixels
                    onClicked: dialog.accepted()
                }
            }
            // Its place is kept, so that nothing moves when there is something to say.
            Label {
                objectName: "message"
                width: parent.width
                height: Theme.fontSize * 2.8
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: dialog.message
                color: dialog.wrong ? Theme.error : Theme.ink
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                maximumLineCount: 2
            }
        }
    }
}
