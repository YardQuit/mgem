//@ pragma AppId mgem-greeter
// SPDX-License-Identifier: GPL-3.0-or-later
// The login screen. greeter/window starts it, in a Hyprland with nothing else. It is a session lock as the
// lock screen is, so each screen has its window and nothing can lie over it. It ends with 10 when a session is to
// begin, and with anything else when a new one is to take its place, such as after it has lost the keyboard.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Mgem.Hyprland
import Mgem.Lock
import Mgem.Login
import Mgem.Power
import Mgem.Region
import Mgem.Settings
import Mgem.Toolkit

ShellRoot {
    id: root

    property string typed
    property double typedAt: 0
    onTypedChanged: typedAt = Date.now()

    property string step: "person"
    property int person: 0
    // In the colours of who is chosen. Whoever types a login name gets the usual ones, or they would tell that there is
    // such an account. Until the first are known the screen is black, and so comes in no other colours before.
    readonly property var colours: LoginColours.read(login.colours.find(one => one.id === person)?.numbers)
    onColoursChanged: Theme.wear(colours)
    property bool coloured: false
    // A login name that was typed.
    property string account
    property string session
    // What came of the last thing that was asked for, until something else is.
    property string message
    property string wanted
    // What is said while the computer goes down, from the yes on.
    property string ending
    // Started by "mgem-greeter try" on somebody's desktop: nothing that is chosen is done.
    readonly property bool trial: Quickshell.env("MGEM_GREETER_TRY") === "1"
    readonly property string onlyTrial: qsTr("This is a trial. Nothing is done here.")

    readonly property string unended: qsTr("The last check has not ended yet. Ctrl+Alt+F3 has a text login.")

    function ask(next: string) {
        typed = "";
        message = "";
        step = next;
    }

    function pick(id: int) {
        person = id;
        account = "";
        ask(id === 0 ? "login" : "password");
    }

    // The box for a name is never where a password was asked for: whoever types that again would have it on the screen.
    function back() {
        const typedName = step === "password" && person === 0;
        account = "";
        ask(typedName ? "login" : "person");
    }

    function submit() {
        const text = typed;
        // Return alone would count as a wrong password.
        if (text === "")
            return;
        // What is typed waits in the box.
        if (step === "password" && login.waiting) {
            message = unended;
            return;
        }
        typed = "";
        message = "";
        if (step === "password" && trial) {
            message = onlyTrial;
        } else if (step === "password") {
            login.begin(person || account, session, text);
        } else {
            account = text;
            step = "password";
        }
    }

    Login {
        id: login
        folder: Quickshell.env("MGEM_GREETER_STATE")
        onReady: {
            if (!sessions.some(one => one.id === root.session))
                root.session = session;
            // One person alone need not be chosen.
            if (root.person === 0 && root.account === "")
                root.pick(person || (people.length === 1 ? people[0].id : 0));
            if (root.person === 0 && root.account === "" && people.length > 1)
                root.ask("person");
            root.coloured = true;
        }
        onTroubleChanged: {
            const said = Trouble.words(trouble, root.person > 0);
            if (said)
                root.message = said;
        }
        onWaitingChanged: if (!waiting && root.message === root.unended) root.message = ""
        onStartedChanged: if (started) Qt.exit(10)
    }

    Layouts { id: layouts }
    SystemClock { id: clock; precision: SystemClock.Minutes }

    Computer {
        id: computer
        named: false
        onRefused: (what, why) => root.message = why.replace(/\n+/g, " ")
        onClear: what => root.wanted = what
        onPlanned: what => root.ending = what === "reboot" ? qsTr("The computer restarts...")
            : qsTr("The computer shuts down...")
        onSuspendable: sleep.running = true
    }

    // Nobody is here to give an administrator's password.
    Process {
        id: sleep
        command: ["systemctl", "suspend", "--no-ask-password"]
        onExited: code => {
            if (code !== 0)
                root.message = qsTr("The computer is not suspended.");
        }
    }

    // greeter/start takes the text login when this does not come.
    FileView {
        id: sign
        path: Quickshell.env("MGEM_GREETER_RUN") + "/shown"
        printErrors: false
    }
    readonly property bool shown: lock.secure && login.known
    onShownChanged: if (shown) sign.setText("shown\n")

    WlSessionLock {
        id: lock
        locked: true

        WlSessionLockSurface {
            id: surface
            color: root.coloured ? root.colours.desk : "#000000"

            LoginDialog {
                anchors.fill: parent
                ratio: surface.screen?.devicePixelRatio ?? 1
                time: Format.time(clock.date)
                date: Format.day(clock.date, "dddd d MMMM")
                layout: layouts.text
                step: root.step
                people: login.people
                faces: login.faces
                person: root.person
                sessions: login.sessions
                session: root.session
                can: computer.can
                wanted: root.wanted
                message: root.ending || (login.checking ? qsTr("Checking...") : root.message || (login.waiting ? root.unended : ""))
                wrong: !root.ending && !login.checking && root.message !== "" && root.message !== root.unended
                typed: root.typed
                ready: lock.secure && login.known && !login.checking && !login.started && !root.ending
                onEdited: text => root.typed = text
                onAccepted: root.submit()
                onLayoutRequested: layouts.next()
                onPersonPicked: id => root.pick(id)
                onBackRequested: root.back()
                onStopped: login.stop()
                checking: login.checking && !root.ending
                onSessionPicked: id => {
                    root.session = id;
                    root.message = "";
                }
                onPowerPicked: what => {
                    root.message = root.trial ? root.onlyTrial : "";
                    if (root.trial)
                        return;
                    if (what === "suspend")
                        computer.suspend();
                    else
                        computer.check(what);
                }
                onAnswered: yes => {
                    if (yes)
                        computer.plan(root.wanted);
                    root.wanted = "";
                }
            }

            Rectangle {
                anchors.fill: parent
                visible: !root.coloured
                color: surface.color
            }
        }
    }

    // What someone typed and left is not there for the next one.
    Timer {
        interval: 1000
        repeat: true
        running: root.typed !== ""
        onTriggered: if (Date.now() - root.typedAt > 30000) root.typed = ""
    }

    KeyboardLoss {
        free: lock.secure && !login.checking && !login.started
        onTriggered: Qt.exit(20)
    }

    // The window of the trial was closed. Hyprland has a screen by another name then, which nobody sees.
    Timer {
        interval: 1000
        running: root.trial && !Quickshell.screens.some(screen => screen.name.startsWith("WAYLAND"))
        onTriggered: Qt.exit(10)
    }

    // Hyprland does not answer.
    Timer {
        interval: 10000
        running: !lock.secure
        onTriggered: Qt.exit(11)
    }
}
