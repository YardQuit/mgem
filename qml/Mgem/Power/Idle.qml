// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Mgem.Files
import Mgem.System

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
    property bool unplugged: false
    /*!
        Whether the computer stays awake though nobody uses it: the screens stay lit, and it
        neither locks nor sleeps by itself. The lid, the power button and Lock screen work as before.
        It outlasts mgem-shell, but not the session.
    */
    property bool awake: awakeFile.text() === login
    onAwakeChanged: awakeFile.setText(awake ? login : "")

    /*! Whether the screens are to be dark, as a sign that they go off soon. */
    readonly property bool dimmed: dim.isIdle || black
    /*! Whether they are to be black: before they go off, and until the lock hides the session. */
    readonly property bool black: off.isIdle || hiding
    /*!
        Whether the screen is to be locked while nobody is there, and Hyprland does not hide the session yet.
        Whoever comes back meanwhile is not to see it, nor to type into it. Only a lock that holds and an unlock
        end this: a mgem-shell that starts anew goes on with it.
    */
    property bool hiding: hidingFile.text() === login
    onHidingChanged: {
        hidingFile.setText(hiding ? login : "");
        again.tried = false;
    }
    Component.onCompleted: if (hiding) lock()
    /*! Whether that lock has failed. It is tried again until it holds. */
    readonly property bool stuck: hiding && again.tried

    /*! Whether the screen is being locked, or the computer is on its way to sleep. */
    readonly property bool locking: hiding || locker.running || lockFirst.running || rest.running || sleeping
    /*! Whether logind is listened to, and all that is to be held is held. */
    readonly property bool watching: listening && [beforeSleep, lidSwitch, powerButton].every(hold => !hold.wanted || hold.taken)

    /*! The screens are to be switched \a on or off. */
    signal screensAsked(on: bool)
    /*! The screen could not be locked. */
    signal lockFailed
    /*! The computer did not take a sleep that the person asked for, and \a why is what systemctl said. */
    signal sleepRefused(why: string)

    readonly property string source: unplugged ? "battery" : "mains"
    // Tests cannot wait for minutes.
    readonly property real minute: Number(Quickshell.env("MGEM_MINUTE")) || 60
    property bool counting: true
    // It tells this session from an earlier one, whose file can still be there.
    readonly property string login: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "none"
    property bool listening: false

    component KeptFile: FileView {
        blockAllReads: true
        blockWrites: true
        printErrors: false
    }

    KeptFile { id: awakeFile; path: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-awake" }
    // bin/mgem-lock takes it away at an unlock, which can come while there is no mgem-shell.
    KeptFile { id: hidingFile; path: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-hiding" }

    /*! Lets the times begin again. */
    function restart() {
        counting = false;
        Qt.callLater(() => counting = true);
    }

    // Lights the screens and lets the times begin again, for what Hyprland takes for no sign of life.
    function wake() {
        restart();
        screensAsked(true);
    }

    /*!
        The screen was unlocked, perhaps by a finger: without this the screens would stay off and
        nothing would lock again.
    */
    function unlocked() {
        hiding = false;
        wake();
        // A finger on the power button can have opened it on the way to sleep.
        if (sleeping && values.sleepLocks)
            hide();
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

    // Locks the screen while nobody is there, all black until that is done.
    function hide() {
        hiding = true;
        lock();
    }

    // Locks the screen and ends as soon as the session is hidden. The lock screen itself goes on without mgem-shell.
    component Locker: Process {
        id: attempt
        // Stays so when it cannot even be started, which is told of only by \l running.
        property int code: 1
        /*! Whether the session is hidden now. */
        signal over(held: bool)
        onExited: code => attempt.code = code
        onRunningChanged: {
            if (running)
                return;
            const held = code === 0;
            code = 1;
            if (held)
                idle.hiding = false;
            else if (!idle.stuck)
                idle.lockFailed();
            over(held);
        }
    }

    // Waits after each lock that did not hold.
    Timer {
        id: again
        property bool tried: false
        interval: 3000
        running: idle.hiding && !locker.running && !lockFirst.running
        onTriggered: {
            tried = true;
            idle.lock();
        }
    }

    /*!
        Suspends the computer because the person says so, with what logind answered to CanSuspend, which
        may be nothing yet. Where polkit has to ask first, the screen is locked only when logind says that
        the computer goes to sleep, as for the lid: the question could not be answered under the lock.
    */
    function suspend(may: var) {
        if (may === undefined || may === "yes") {
            sleepNow(false);
            return;
        }
        rest.mild = false;
        rest.asks = true;
        rest.running = true;
    }

    // Asks logind for sleep, once the screen is locked. With \a mild, what forbids sleep is heard.
    function sleepNow(mild: bool) {
        rest.mild = mild;
        rest.asks = false;
        if (!values.sleepLocks) {
            rest.running = true;
            return;
        }
        locker.sleepAfter = true;
        if (mild)
            hide();
        else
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
        onIsIdleChanged: if (isIdle) idle.hide()
    }

    // The black is drawn before the screens go off. A busy virtual machine has been seen to take 250 ms for it.
    Timer { id: blacken; interval: 1000; onTriggered: idle.screensAsked(false) }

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
        property bool asks: false
        command: ["systemctl", "suspend"].concat(asks ? [] : ["--no-ask-password"],
            mild ? ["--check-inhibitors=yes"] : [])
        stderr: StdioCollector { id: restSaid }
        onExited: code => {
            if (restSaid.text !== "")
                console.info("Not asleep: " + restSaid.text.trim());
            if (code !== 0 && !mild)
                idle.sleepRefused(restSaid.text.trim());
        }
    }

    Locker {
        id: locker
        property bool sleepAfter: false
        command: ["mgem-lock", "wait", "10"]
        onOver: held => {
            const next = sleepAfter;
            sleepAfter = false;
            // Someone may have come back meanwhile.
            if (held && next && (!rest.mild || sleep.isIdle))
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
    Locker {
        id: lockFirst
        command: ["mgem-lock", "wait", "4"]
        onOver: idle.leaving = idle.sleeping
    }

    Kept {
        command: Listing.tied(["gdbus", "monitor", "--system", "--dest", "org.freedesktop.login1"])
        stdinEnabled: true
        // The end of a sleep may have been missed.
        onExited: {
            idle.listening = false;
            idle.sleeping = false;
            idle.leaving = false;
        }
        stdout: SplitParser {
            onRead: line => {
                if (line.includes(" is owned by "))
                    idle.listening = true;
                if (line === idle.session + ": org.freedesktop.login1.Session.Lock ()")
                    idle.lock();
                // Another person, or a console without a desktop, has the screen now.
                if (line.startsWith(idle.session + ": org.freedesktop.DBus.Properties.PropertiesChanged ")
                        && line.includes("'Active': <false>"))
                    Quickshell.execDetached(["/usr/libexec/mgem-share-portal", "end"]);
                if (line.includes(".PrepareForSleep (true")) {
                    idle.sleeping = true;
                    // Without it a lock that is under way goes on.
                    if (idle.values.sleepLocks) {
                        idle.hiding = true;
                        lockFirst.running = true;
                    }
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
                    idle.hide();
            }
        }
    }

    Timer { id: woken; interval: 3000 }

    // logind leaves alone what is held here. It ends with mgem-shell, whose end closes the input of cat.
    component Hold: Kept {
        id: hold
        property string key
        property string mode: "block"
        /*! Whether logind has granted it. */
        property bool taken: false
        command: ["systemd-inhibit", "--what=" + key, "--who=MGEM", "--why=Set in the Control Panel", "--mode=" + mode,
            "--no-ask-password", "sh", "-c", "echo held; exec cat"]
        stdinEnabled: true
        stdout: SplitParser { onRead: hold.taken = true }
        onRunningChanged: if (!running) taken = false
    }

    Hold { id: beforeSleep; key: "sleep"; mode: "delay"; wanted: idle.values.sleepLocks && !idle.leaving }
    Hold { id: lidSwitch; key: "handle-lid-switch"; wanted: idle.values.lid === "none" }
    Hold { id: powerButton; key: "handle-power-key"; wanted: idle.values.powerKey !== "" }
}
