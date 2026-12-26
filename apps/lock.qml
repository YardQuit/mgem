//@ pragma AppId mgem-lock
// SPDX-License-Identifier: GPL-3.0-or-later
// The lock screen. bin/mgem-lock starts it, apart from mgem-shell, so that nothing there can
// take it down. Hyprland keeps the session hidden and its input away from every program until
// this one unlocks, also when it crashes. It ends with 10 when the password was right, with
// 11 when Hyprland does not answer, and with 12 when it refuses the lock or takes it away.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Mgem.Hyprland
import Mgem.Lock
import Mgem.Settings
import Mgem.Shell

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
    SystemClock { id: clock; precision: SystemClock.Minutes }

    LockAuth {
        id: auth
        onSucceeded: {
            root.unlocking = true;
            // Whoever locks again from now on has to wait for a new one.
            sign.setText("");
            lock.locked = false;
            leave.start();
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
                time: clock.date.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                date: clock.date.toLocaleDateString(Qt.locale(), "dddd d MMMM")
                name: person.name
                layout: layouts.text
                message: auth.message
                typed: root.typed
                secret: !auth.answerVisible
                // An unlock before Hyprland has confirmed the lock is an error.
                ready: lock.secure && !root.unlocking && (!auth.busy || auth.asking)
                onEdited: text => root.typed = text
                onAccepted: root.submit()
                onLayoutRequested: layouts.next()
            }
        }
    }

    Process {
        id: person
        property string name
        command: ["id", "-un"]
        running: true
        stdout: StdioCollector { onStreamFinished: person.name = text.trim() }
    }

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

    // Hyprland has the unlock, but says nothing more.
    Timer { id: leave; interval: 1000; onTriggered: Qt.exit(10) }

    // Hyprland says nothing about the lock at all.
    Timer {
        interval: 10000
        running: !lock.secure && !root.unlocking
        onTriggered: Qt.exit(11)
    }
}
