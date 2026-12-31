//@ pragma AppId mgem-lock
// SPDX-License-Identifier: GPL-3.0-or-later
// The lock screen. bin/mgem-lock starts it, apart from mgem-shell, so that nothing there can
// take it down. Hyprland keeps the session hidden and its input away from every program until
// this one unlocks, also when it crashes. It ends with 10 when the password was right, with
// 11 when Hyprland does not answer, and with 12 when it refuses the lock or takes it away.
// From 20 on it wants a new one in its place, which is to know how many rounds of wrong
// fingers there have been: 20 for none, 21 for one.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Mgem.Fingers
import Mgem.Hyprland
import Mgem.Lock
import Mgem.Region
import Mgem.Settings
import Mgem.Shell
import Mgem.System
import Mgem.Toolkit

ShellRoot {
    id: root

    property string typed
    property bool unlocking: false
    // After a crash it is done without the picture, which may be the reason.
    readonly property bool plain: Quickshell.env("MGEM_LOCK_PLAIN") === "1"

    property double typedAt: 0
    onTypedChanged: typedAt = Date.now()

    function submit() {
        const text = typed;
        typed = "";
        auth.submit(text);
    }

    Settings { id: config }
    Layouts { id: layouts }
    SystemClock {
        id: clock
        precision: SystemClock.Minutes
        onMinutesChanged: {
            finger.nudge();
            if (fingers.stored.length === 0)
                fingers.look();
        }
    }

    function open() {
        if (unlocking)
            return;
        unlocking = true;
        // Whoever locks again from now on has to wait for a new one.
        sign.setText("");
        lock.locked = false;
        leave.start();
    }

    LockAuth { id: auth; onSucceeded: root.open() }

    // An unlock before Hyprland has confirmed the lock is an error.
    FingerAuth {
        id: finger
        lost: Number(Quickshell.env("MGEM_LOCK_FINGERS") ?? 0)
        wanted: lock.secure && !root.unlocking && config.values.fingerUnlock && fingers.stored.length > 0
        onSucceeded: root.fingerAt = Date.now()
    }

    // Whoever is typing a password as the finger is read must not type the rest of it into a window.
    property double fingerAt: 0
    property double keyAt: 0
    Timer {
        interval: 100
        repeat: true
        triggeredOnStart: true
        running: root.fingerAt > 0 && !root.unlocking
        onTriggered: {
            const now = Date.now();
            root.typed = "";
            if (now - root.keyAt > 1500 && now - root.fingerAt < 10000) {
                root.open();
            } else if (now - root.fingerAt >= 10000) {
                root.fingerAt = 0;
                finger.nudge();
            }
        }
    }

    Fingers { id: fingers; whole: true }

    // The reader or fprintd may not answer yet, as after a sleep. Later it is asked once a minute.
    Timer {
        property int left: 5
        interval: 3000
        repeat: true
        running: left > 0 && fingers.known && !fingers.present && config.values.fingerUnlock && !root.unlocking
        onTriggered: {
            left--;
            fingers.look();
        }
    }

    WlSessionLock {
        id: lock
        locked: true

        // Hyprland says that the session is hidden. bin/mgem-lock waits for this file.
        onSecureChanged: {
            if (secure)
                sign.setText("locked\n");
            else if (root.unlocking)
                Qt.exit(10);
            else
                Qt.exit(12);
        }
        onLockedChanged: if (!locked && !root.unlocking) Qt.exit(11)

        WlSessionLockSurface {
            id: surface
            color: config.colours.desk

            Wallpaper {
                anchors.fill: parent
                path: root.plain ? "" : config.values.wallpaper
                toned: config.values.wallpaperToned
                colours: config.colours
                ratio: surface.screen?.devicePixelRatio ?? 1
            }

            LockDialog {
                x: Math.round((parent.width - width) / 2)
                y: Math.round((parent.height - height) / 2)
                width: implicitWidth
                height: implicitHeight
                ratio: surface.screen?.devicePixelRatio ?? 1
                time: Format.time(clock.date)
                date: Format.day(clock.date, "dddd d MMMM")
                name: person.name
                // More than the password can be asked for, such as a code. The message says what.
                asked: auth.asking ? qsTr("Answer") : qsTr("Password")
                face: person.login === "" ? null : Faces.icon(root.plain ? null : pictures.faces[person.login], person.name)
                most: parent.height - 24
                layout: layouts.text
                message: auth.message || finger.message
                wrong: auth.message ? auth.failed : finger.wrong || finger.given
                typed: root.typed
                secret: !auth.answerVisible
                ready: lock.secure && !root.unlocking && (!auth.busy || auth.asking)
                onEdited: text => {
                    root.keyAt = Date.now();
                    root.typed = text;
                }
                onAccepted: {
                    if (root.fingerAt > 0)
                        root.keyAt = Date.now();
                    else
                        root.submit();
                }
                onLayoutRequested: layouts.next()
            }
        }
    }

    Process {
        id: person
        property string login
        // The full name, or the login name of who has none.
        property string name
        command: ["sh", "-c", 'getent passwd "$(id -u)"']
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split(":");
                person.login = parts[0];
                person.name = parts[4]?.split(",")[0].trim() || parts[0];
                if (!root.plain)
                    pictures.read([person.login]);
            }
        }
    }

    // It comes when it comes: the screen is locked with the letters until then.
    FaceReader { id: pictures }

    FileView {
        id: sign
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-locked"
        printErrors: false
        blockWrites: true
    }

    // What someone typed and left is not there for the next one, nor after a sleep.
    Timer {
        interval: 1000
        repeat: true
        running: root.typed !== ""
        onTriggered: if (Date.now() - root.typedAt > 30000) root.typed = ""
    }

    // What was typed goes with this process, and the session stays hidden meanwhile.
    KeyboardLoss {
        free: lock.secure && !root.unlocking && root.fingerAt === 0 && (!auth.busy || auth.asking)
        onTriggered: Qt.exit(20 + finger.used)
    }

    // Hyprland has the unlock, but says nothing more.
    Timer { id: leave; interval: 1000; onTriggered: Qt.exit(10) }

    // Hyprland says nothing about the lock at all.
    Timer {
        interval: 10000
        running: !lock.secure && !root.unlocking
        onTriggered: Qt.exit(11)
    }
}
