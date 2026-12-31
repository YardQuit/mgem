// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*!
    The window on the locked screen: the time, who is logged in, and a box for the password. The login screen has the
    same one, with more below it and sometimes something else in place of the box.
*/
Item {
    id: dialog

    property string title: qsTr("Locked")
    property string time
    property string date
    /*! Who is logged in. */
    property string name
    /*! Whether another one can be asked for. */
    property bool others: false
    /*! What is typed in the box, for screen readers. */
    property string asked: qsTr("Password")
    /*! What the button beside the box says. */
    property string action: qsTr("Unlock")
    /*! What there is in place of the name, the box and the message, or null. It is as wide as they are, and a FocusScope. */
    property Component instead: null
    /*! What stands at the foot of the window, or null. */
    property Component foot: null
    /*! The pixels of the screen it is on. */
    readonly property alias pixels: frame.pixels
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
    /*! Another person was asked for. */
    signal personRequested

    /*! Gives the keyboard to the box, or to what is in its place. */
    function takeFocus() {
        if (substitute.item)
            substitute.item.forceActiveFocus();
        else
            box.takeFocus();
    }

    implicitWidth: frame.pixels.snap(Theme.fontSize * 28)
    implicitHeight: frame.pixels.snap(column.implicitHeight + Theme.fontSize + 14 + 44)

    onReadyChanged: if (ready) takeFocus()
    Component.onCompleted: takeFocus()

    Frame {
        id: frame
        anchors.fill: parent
        form: Frame.Accessory
        closable: false
        title: dialog.title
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
            Loader {
                id: substitute
                width: parent.width
                active: dialog.instead !== null
                visible: active
                sourceComponent: dialog.instead
            }
            Row {
                visible: !dialog.instead
                topPadding: 8
                spacing: 8
                x: Math.round((parent.width - width) / 2)
                Label {
                    objectName: "name"
                    width: Math.min(implicitWidth, column.width - 2 * (other.width + parent.spacing))
                    text: dialog.name
                    elide: Text.ElideRight
                    font.weight: Font.DemiBold
                }
                MarkButton {
                    id: other
                    objectName: "other"
                    visible: dialog.others
                    width: 18
                    height: 18
                    mark: "down"
                    label: qsTr("Somebody else")
                    pixels: frame.pixels
                    onClicked: dialog.personRequested()
                }
            }
            Row {
                visible: !dialog.instead
                width: parent.width
                spacing: 12

                TextBox {
                    id: box
                    objectName: "password"
                    width: parent.width - unlock.width - 15 - (layout.visible ? layout.width + 12 : 0)
                    height: unlock.height
                    label: dialog.asked
                    secret: dialog.secret
                    enabled: dialog.ready
                    pixels: frame.pixels
                    onEdited: dialog.edited(text)
                    onAccepted: dialog.accepted()
                    // Typing breaks a plain binding.
                    Binding on text { value: dialog.typed }
                    // In an empty box it is for whoever uses this.
                    Keys.onEscapePressed: event => {
                        event.accepted = text !== "";
                        dialog.edited("");
                    }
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
                    text: dialog.action
                    primary: true
                    enabled: dialog.ready
                    pixels: frame.pixels
                    onClicked: dialog.accepted()
                }
            }
            // Its place is kept, so that nothing moves when there is something to say.
            Label {
                objectName: "message"
                visible: !dialog.instead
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
            Rectangle {
                width: parent.width
                height: frame.pixels.line
                visible: dialog.foot !== null
                color: Theme.ink
                opacity: 0.25
            }
            Loader {
                objectName: "foot"
                width: parent.width
                active: dialog.foot !== null
                visible: active
                sourceComponent: dialog.foot
            }
        }
    }
}
