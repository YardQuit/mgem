// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

/*!
    What happens when nobody uses the computer, in mgem-shell: the screens get dark, go off,
    and the computer sleeps, each after its own time. A program that shows a film can hold
    all of it off. It also keeps the lid and the power button from what the computer does
    with them, where the settings say so. logind does the sleeping, and waits with it until
    the screen is locked.
*/
Scope {
    id: idle

    /*! The settings, as Look.settings returns them. */
    required property var values
    property bool onBattery: false
    /*!
        Whether the computer stays awake though nobody uses it: the screens stay lit, and it
        neither locks nor sleeps by itself. The lid, the power button and Lock screen work as before.
    */
    property bool awake: false

    /*! Whether the screens are to be dark, as a sign that they go off soon. */
    readonly property bool dimmed: dim.isIdle || off.isIdle
    /*! Whether they are to be black, before they go off. */
    readonly property alias black: off.isIdle

    /*! The screens are to be switched \a on or off. */
    signal screensAsked(on: bool)
    /*! The screen could not be locked. */
    signal lockFailed

    readonly property string source: onBattery ? "battery" : "mains"
    // Tests cannot wait for minutes.
    readonly property real minute: Number(Quickshell.env("MGEM_MINUTE")) || 60
    property bool counting: true

    /*! Lets the times begin again. */
    function restart() {
        counting = false;
        Qt.callLater(() => counting = true);
    }

    /*!
        The screen was unlocked, perhaps by a finger, which Hyprland takes for no sign of life:
        without this the screens would stay off and nothing would lock again.
    */
    function wake() {
        restart();
        screensAsked(true);
        // A finger on the power button can have opened it on the way to sleep.
        if (sleeping && values.sleepLocks)
            lock();
    }

    /*! The power button was pressed. */
    function powerKey() {
        // The press that woke the computer is not meant to send it back.
        if (values.powerKey === "sleep" && !woken.running)
            sleepNow(false);
    }

    /*! Locks the screen. */
    function lock() {
        locker.running = true;
    }

    // Asks logind for sleep, once the screen is locked. With \a mild, what forbids sleep is heard.
    function sleepNow(mild: bool) {
        rest.mild = mild;
        if (!values.sleepLocks) {
            rest.running = true;
            return;
        }
        locker.sleepAfter = true;
        lock();
    }

    component Wait: IdleMonitor {
        property string what
        property int minutes: idle.values[idle.source + what]
        enabled: idle.counting && !idle.awake && minutes > 0
        timeout: Math.max(1, minutes) * idle.minute
        // Quickshell 0.3.2 never tells of being idle after the time has changed, unless it is made anew.
        onMinutesChanged: idle.restart()
    }

    Wait { id: dim; what: "Dim" }
    Wait {
        id: off
        what: "Off"
        onIsIdleChanged: {
            if (isIdle) {
                blacken.start();
            } else {
                blacken.stop();
                idle.screensAsked(true);
            }
        }
    }
    Wait { id: sleep; what: "Sleep" }

    Wait {
        minutes: idle.values.lockAfter
        onIsIdleChanged: if (isIdle) idle.lock()
    }

    // The black is drawn before the screens go off.
    Timer { id: blacken; interval: 300; onTriggered: idle.screensAsked(false) }

    // Looks again each minute while a program, such as an update, forbids it.
    Timer {
        running: sleep.isIdle
        triggeredOnStart: true
        interval: idle.minute * 1000
        repeat: true
        onTriggered: ask.running = true
    }

    // systemctl looks for those that forbid sleep, but not for those that forbid being idle.
    Process {
        id: ask
        command: ["sh", "-c", 'case $(busctl --system get-property org.freedesktop.login1 /org/freedesktop/login1 '
            + 'org.freedesktop.login1.Manager BlockInhibited) in *idle*|*sleep*) exit 1 ;; esac']
        onExited: code => { if (code === 0 && sleep.isIdle) idle.sleepNow(true); }
    }

    Process {
        id: rest
        property bool mild: true
        command: ["systemctl", "suspend", "--no-ask-password"].concat(mild ? ["--check-inhibitors=yes"] : [])
        stderr: StdioCollector { onStreamFinished: if (text !== "") console.info("Not asleep: " + text.trim()) }
    }

    // Ends as soon as the session is hidden. The lock screen itself goes on without mgem-shell.
    Process {
        id: locker
        property bool sleepAfter: false
        command: ["mgem-lock", "wait", "10"]
        onExited: code => {
            const next = sleepAfter;
            sleepAfter = false;
            if (code !== 0)
                idle.lockFailed();
            // Someone may have come back meanwhile.
            else if (next && (!rest.mild || sleep.isIdle))
                rest.running = true;
        }
    }

    // The object of this session, whose name D-Bus takes only with letters and digits.
    readonly property string session: "/org/freedesktop/login1/session/" + (Quickshell.env("XDG_SESSION_ID") ?? "")
        .replace(/^[0-9]|[^A-Za-z0-9]/g, sign => "_" + sign.charCodeAt(0).toString(16).padStart(2, "0"))
    /*! The computer is on its way to sleep. */
    property bool sleeping: false
    /*! It need not be held up any longer. */
    property bool leaving: false

    // The same before a sleep that others asked for, as the lid does. logind waits 5 seconds.
    Process {
        id: lockFirst
        command: ["mgem-lock", "wait", "4"]
        onExited: code => {
            idle.leaving = idle.sleeping;
            if (code !== 0)
                idle.lockFailed();
        }
    }

    // A process that is started again when it ends by itself, less often when it ends at once.
    component Kept: Process {
        id: kept
        property bool wanted: true
        readonly property Timer pause: Timer { interval: 500 }
        running: wanted && !pause.running
        property double since: 0
        onStarted: since = Date.now()
        onExited: {
            pause.interval = Date.now() - since > 10000 ? 1000 : Math.min(60000, pause.interval * 2);
            if (wanted)
                pause.start();
        }
    }

    Kept {
        command: ["gdbus", "monitor", "--system", "--dest", "org.freedesktop.login1"]
        // The end of a sleep may have been missed.
        onExited: {
            idle.sleeping = false;
            idle.leaving = false;
        }
        stdout: SplitParser {
            onRead: line => {
                if (line === idle.session + ": org.freedesktop.login1.Session.Lock ()")
                    idle.lock();
                if (line.includes(".PrepareForSleep (true")) {
                    idle.sleeping = true;
                    lockFirst.running = idle.values.sleepLocks;
                }
                if (!line.includes(".PrepareForSleep (false"))
                    return;
                // Woken by the lid or the power button, the screens are still off and nothing was touched.
                idle.sleeping = false;
                idle.leaving = false;
                woken.restart();
                idle.wake();
                // The one before the sleep may have come too late.
                if (idle.values.sleepLocks)
                    idle.lock();
            }
        }
    }

    Timer { id: woken; interval: 3000 }

    // logind leaves alone what is held here. It ends with mgem-shell, whose end closes the input of cat.
    component Hold: Kept {
        property string key
        property string mode: "block"
        command: ["systemd-inhibit", "--what=" + key, "--who=MGEM", "--why=Set in the Control Panel", "--mode=" + mode,
            "--no-ask-password", "cat"]
        stdinEnabled: true
    }

    Hold { key: "sleep"; mode: "delay"; wanted: idle.values.sleepLocks && !idle.leaving }
    Hold { key: "handle-lid-switch"; wanted: idle.values.lid === "none" }
    Hold { key: "handle-power-key"; wanted: idle.values.powerKey !== "" }
}
