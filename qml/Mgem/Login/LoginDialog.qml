// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Lock
import Mgem.Power
import Mgem.Toolkit

/*!
    What the login screen shows on one screen, which it fills: the window of the lock screen, with a list of people or
    a question in place of the box when that is called for, and the desktops and the power below. It only says what was
    asked for.
*/
Item {
    id: login

    /*! What is asked for now: "person", from the list, "login", a login name that is typed, or "password". */
    property string step: "person"
    /*! Who can be chosen, each with an \c id and a \c name, which is the full one. */
    property var people: []
    /*! The pictures of some of them, each with an \c id and as Faces.icon takes them. */
    property var faces: []
    /*! The id of who is chosen, or 0. */
    property int person: 0
    /*! The desktops, each with an \c id and a \c name, and the id of the one that is chosen. */
    property var sessions: []
    property string session
    /*! What logind says can be done, as Computer has it in \c can. */
    property var can: ({})
    /*! "reboot" or "poweroff" while the person is asked whether that is meant, or empty. */
    property string wanted

    property string time
    property string date
    /*! The keyboard layout in use, or empty when there is only one. */
    property string layout
    property string message
    property bool wrong: false
    /*! What is typed. The dialogs of several screens share it. */
    property string typed
    /*! Whether something can be typed or chosen now. */
    property bool ready: true
    /*! Whether a password is being checked. The computer can be shut down meanwhile. */
    property bool checking: false
    /*! After how many milliseconds a check can be given up. PAM's own pause after a wrong password is over by then. */
    property int patience: 6000
    property bool slow: false
    onCheckingChanged: slow = false
    Timer {
        interval: login.patience
        running: login.checking
        onTriggered: login.slow = true
    }
    property real ratio: 1

    signal edited(text: string)
    /*! What is typed is to be taken. */
    signal accepted
    signal layoutRequested
    /*! A person was chosen, or 0 for somebody who is not in the list. */
    signal personPicked(id: int)
    /*! Whoever was chosen is not meant: the list is wanted again, or the box for a login name. */
    signal backRequested
    /*! The check is to be given up. */
    signal stopped
    signal sessionPicked(id: string)
    /*! "suspend", "reboot" or "poweroff" was chosen. */
    signal powerPicked(what: string)
    /*! The question about \l wanted was answered. */
    signal answered(yes: bool)

    // Which menu is open: "session", "power" or none.
    property string open
    readonly property string somebody: qsTr("Someone else")
    // Without anyone whose name is that of the last line. Such a person types the login name.
    readonly property var listed: people.filter(one => bare(one.name) !== bare(somebody))

    function bare(name: string): string {
        return name.toLowerCase().replace(/[\s.…()0-9]/g, "");
    }

    function pictureOf(one: var): var {
        return Faces.icon(faces.find(face => face.id === one.id), one.name);
    }

    function takeFocus() {
        if (open)
            menu.forceActiveFocus();
        else
            dialog.takeFocus();
    }

    // Once what is there now has been made.
    onStepChanged: Qt.callLater(takeFocus)
    onWantedChanged: Qt.callLater(takeFocus)
    onPeopleChanged: Qt.callLater(takeFocus)
    onReadyChanged: if (ready) Qt.callLater(takeFocus); else if (!checking) open = ""
    onOpenChanged: {
        menu.reset();
        Qt.callLater(takeFocus);
    }

    // A click beside a menu closes it.
    MouseArea {
        anchors.fill: parent
        z: 1
        enabled: login.open !== ""
        visible: enabled
        onPressed: login.open = ""
    }

    LockDialog {
        id: dialog
        objectName: "dialog"
        x: Math.round((login.width - width) / 2)
        y: Math.round((login.height - height) / 2)
        width: implicitWidth
        height: implicitHeight
        ratio: login.ratio
        title: qsTr("Log in")
        action: stoppable ? qsTr("Cancel") : login.step === "login" ? qsTr("Next") : qsTr("Log in")
        stoppable: login.checking && login.slow
        purpose: login.step + login.person
        asked: login.step === "login" ? qsTr("Username") : qsTr("Password")
        time: login.time
        date: login.date
        layout: login.layout
        readonly property var chosen: login.people.find(one => one.id === login.person) ?? null
        name: chosen?.name ?? login.somebody
        // Of a login name that was typed nothing is told, not even that there is such an account.
        face: chosen ? login.pictureOf(chosen) : null
        most: login.height - 24
        others: login.ready && (login.listed.length > 0 || login.step === "password" && login.person === 0)
        message: login.message || (login.step === "login" ? qsTr("The password comes next.") : "")
        wrong: login.wrong
        secret: login.step !== "login"
        typed: login.typed
        ready: login.ready && login.step !== "person" && !login.wanted
        instead: login.wanted ? question : login.step === "person" ? list : null
        foot: choices
        onEdited: text => login.edited(text)
        onAccepted: login.accepted()
        onLayoutRequested: login.layoutRequested()
        onPersonRequested: login.backRequested()
        onStopped: login.stopped()
        // The box empties itself with it first.
        Keys.onEscapePressed: {
            if (login.wanted)
                login.answered(false);
            else if (stoppable)
                login.stopped();
            else if (others && login.step !== "person")
                login.backRequested();
        }
    }

    Component {
        id: list
        FocusScope {
            height: rows.height + 2 * edge
            readonly property real edge: dialog.pixels.line
            Rectangle {
                anchors.fill: parent
                color: Theme.paper
                border.width: parent.edge
                border.color: Theme.ink
            }
            PickList {
                id: rows
                objectName: "people"
                x: parent.edge
                y: parent.edge
                width: parent.width - 2 * parent.edge
                readonly property int fitting: (dialog.room(login.height - 24) - 2 * parent.edge) / rowHeight
                height: Math.min(count, 7, Math.max(2, fitting)) * rowHeight
                clip: true
                focus: true
                pixels: dialog.pixels
                parting: login.listed.length
                iconSize: 32
                items: login.listed.map(one => Object.assign({ name: one.name, value: String(one.id) }, login.pictureOf(one)))
                    .concat({ name: login.somebody + "...", value: "0", icon: "" })
                enabled: login.ready
                onChosen: value => login.personPicked(Number(value))
                Component.onCompleted: {
                    current = String(login.person || login.listed[0]?.id || 0);
                    showCurrent();
                    // No mark: nobody is logged in here.
                    current = "";
                }
            }
            ScrollBar {
                anchors { right: rows.right; top: rows.top; bottom: rows.bottom }
                overlay: true
                flickable: rows
                pixels: dialog.pixels
            }
        }
    }

    Component {
        id: question
        FocusScope {
            height: buttons.y + buttons.height
            Label {
                id: words
                objectName: "question"
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: login.wanted === "reboot" ? qsTr("Restart the computer now?")
                    : qsTr("Shut down the computer now?")
            }
            Row {
                id: buttons
                y: words.height + 14
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 14
                Button {
                    objectName: "no"
                    text: qsTr("Cancel")
                    pixels: dialog.pixels
                    onClicked: login.answered(false)
                }
                Button {
                    objectName: "yes"
                    text: ComputerRules.title(login.wanted)
                    primary: true
                    focus: true
                    pixels: dialog.pixels
                    onClicked: login.answered(true)
                }
            }
        }
    }

    // A button that opens a menu above or below itself.
    component Opener: Button {
        id: opener
        required property string opens
        required property string title
        objectName: opens
        implicitWidth: pixels.snap(words.implicitWidth + 44)
        checked: login.open === opens
        enabled: login.ready || login.checking && opens === "power"
        pixels: dialog.pixels
        Accessible.name: title
        onClicked: {
            const at = mapToItem(login, 0, 0);
            menu.place = Qt.rect(at.x, at.y, width, height);
            login.open = opens;
        }
        Label {
            id: words
            x: 13
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, opener.width - 40)
            elide: Text.ElideRight
            text: opener.title
            color: opener.checked ? Theme.paper : Theme.ink
            font.underline: opener.activeFocus
        }
        MarkButton {
            anchors { right: parent.right; rightMargin: 7; verticalCenter: parent.verticalCenter }
            width: 18
            height: 18
            mark: "down"
            label: ""
            enabled: false
            pixels: dialog.pixels
            ink: words.color
        }
    }

    Component {
        id: choices
        Item {
            height: power.height
            Opener {
                opens: "session"
                title: qsTr("Session: %1")
                    .arg(login.sessions.find(one => one.id === login.session)?.name ?? qsTr("none"))
                width: Math.min(implicitWidth, parent.width - power.width - 12)
                visible: login.sessions.length > 0
            }
            Opener {
                id: power
                anchors.right: parent.right
                opens: "power"
                title: qsTr("Power")
            }
        }
    }

    Menu {
        id: menu
        objectName: "menu"
        property rect place
        z: 2
        visible: login.open !== ""
        readonly property real wantedX: login.open === "power" ? place.x + place.width - width : place.x
        readonly property real below: place.y + place.height + 4
        x: dialog.pixels.snap(Math.max(8, Math.min(wantedX, login.width - width - 8)))
        // Above when there is no room below.
        y: dialog.pixels.snap(below + height > login.height ? Math.max(8, place.y - 4 - height) : below)
        width: implicitWidth
        height: Math.min(implicitHeight, login.height - 16)
        maximumWidth: login.width - 16
        pixels: dialog.pixels
        items: login.open === "power" ? powers : desktops.made
        onCloseRequested: login.open = ""
    }

    readonly property list<MenuItem> powers: [
        MenuItem {
            text: qsTr("Suspend")
            enabled: ComputerRules.possible(login.can.suspend)
            onTriggered: login.powerPicked("suspend")
        },
        MenuItem {
            text: qsTr("Restart...")
            enabled: ComputerRules.possible(login.can.reboot)
            onTriggered: login.powerPicked("reboot")
        },
        MenuItem {
            text: qsTr("Shut down...")
            enabled: ComputerRules.possible(login.can.poweroff)
            onTriggered: login.powerPicked("poweroff")
        }
    ]

    Instantiator {
        id: desktops
        property list<MenuItem> made
        model: login.sessions
        function collect() {
            made = Array.from({ length: count }, (_, place) => objectAt(place)).filter(item => item);
        }
        onObjectAdded: collect()
        onObjectRemoved: Qt.callLater(collect)
        delegate: MenuItem {
            required property var modelData
            text: modelData.name
            checked: modelData.id === login.session
            onTriggered: login.sessionPicked(modelData.id)
        }
    }
}
