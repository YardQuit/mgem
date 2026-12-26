// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

/*!
    What happens when nobody uses the computer, in mgem-shell: the screens get dark, go off,
    and the computer sleeps, each after its own time. A program that shows a film can hold
    all of it off. It also keeps the lid and the power button from what the computer does
    with them, where the settings say so. logind does the sleeping.
*/
Scope {
    id: idle

    /*! The settings, as Look.settings returns them. */
    required property var values
    property bool onBattery: false

    /*! Whether the screens are to be dark, as a sign that they go off soon. */
    readonly property bool dimmed: dim.isIdle && !off.isIdle

    /*! The screens are to be switched \a on or off. */
    signal screensAsked(on: bool)

    readonly property string source: onBattery ? "battery" : "mains"
    // Tests cannot wait for minutes.
    readonly property real minute: Number(Quickshell.env("MGEM_MINUTE")) || 60
    property bool counting: true

    /*! Lets the times begin again. */
    function restart() {
        counting = false;
        Qt.callLater(() => counting = true);
    }

    /*! The power button was pressed. */
    function powerKey() {
        // The press that woke the computer is not meant to send it back.
        if (values.powerKey === "sleep" && !woken.running)
            suspend.running = true;
    }

    component Wait: IdleMonitor {
        property string what
        readonly property int minutes: idle.values[idle.source + what]
        enabled: idle.counting && minutes > 0
        timeout: Math.max(1, minutes) * idle.minute
        // Quickshell 0.3.2 never tells of being idle after the time has changed, unless it is made anew.
        onMinutesChanged: idle.restart()
    }

    Wait { id: dim; what: "Dim" }
    Wait {
        id: off
        what: "Off"
        onIsIdleChanged: idle.screensAsked(!isIdle)
    }
    Wait { id: sleep; what: "Sleep" }

    // Asks again each minute while a program, such as an update, forbids it.
    Timer {
        running: sleep.isIdle
        triggeredOnStart: true
        interval: idle.minute * 1000
        repeat: true
        onTriggered: rest.running = true
    }

    // systemctl looks for those that forbid sleep, but not for those that forbid being idle.
    Process {
        id: rest
        command: ["sh", "-c", 'case $(busctl --system get-property org.freedesktop.login1 /org/freedesktop/login1 '
            + 'org.freedesktop.login1.Manager BlockInhibited) in *idle*) exit 0 ;; esac; '
            + 'exec systemctl suspend --check-inhibitors=yes --no-ask-password']
        stderr: StdioCollector { onStreamFinished: if (text !== "") console.info("Not asleep: " + text.trim()) }
    }

    Process {
        id: suspend
        command: ["systemctl", "suspend", "--no-ask-password"]
    }

    // Woken by the lid or the power button, the screens are still off and nothing was touched.
    Process {
        command: ["gdbus", "monitor", "--system", "--dest", "org.freedesktop.login1",
            "--object-path", "/org/freedesktop/login1"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                if (!line.includes(".PrepareForSleep (false"))
                    return;
                woken.restart();
                idle.restart();
                idle.screensAsked(true);
            }
        }
    }

    Timer { id: woken; interval: 3000 }

    // logind leaves alone what is held here. It ends with mgem-shell, whose end closes the input of cat.
    component Hold: Process {
        property string key
        command: ["systemd-inhibit", "--what=" + key, "--who=MGEM", "--why=Set in the Control Panel", "--mode=block",
            "--no-ask-password", "cat"]
        stdinEnabled: true
    }

    Hold { key: "handle-lid-switch"; running: idle.values.lid === "none" }
    Hold { key: "handle-power-key"; running: idle.values.powerKey !== "" }
}
