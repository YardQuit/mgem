// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import "ComputerRules.js" as Rules

/*!
    Restarting the computer and shutting it down, which logind does, and what logind says can be done.
    Both are asked of logind while the session is there: what stands in the way is then told before
    anything is closed, and polkit can ask for a password. logind does it some seconds later by
    itself, so the session can end in between.

    What the person chose last is what is answered. logind gets 5 seconds, and \l waiting tells that it is
    slow.
*/
Scope {
    id: computer

    /*!
        What logind answers to CanSuspend, CanReboot and CanPowerOff, by "suspend", "reboot" and
        "poweroff", as it was asked last. Empty until it has answered.
    */
    property var can: ({})

    /*! What was chosen and is still being asked about, or empty. */
    property string wanted
    /*! Whether that has taken so long that the person is to be told. */
    property bool waiting: false

    /*!
        Nothing stands in the way of \a what, which is "reboot" or "poweroff". It ends the person's other
        sessions too, which \a own names.
    */
    signal clear(what: string, own: var)
    /*! logind has taken \a what on, and does it within seconds: the session is to end now. */
    signal planned(what: string)
    /*! \a what cannot be done, and \a why says so to the person. Nothing is to be closed. */
    signal refused(what: string, why: string)
    /*! The computer is to be suspended, and \a may is what logind answers to CanSuspend now, if it did. */
    signal suspendable(may: var)

    /*! Whether there is anything to choose for "suspend", "reboot" or "poweroff". */
    function allows(what: string): bool {
        return Rules.possible(can[what]);
    }

    /*! Asks logind anew what can be done, without waiting for it. */
    function look() {
        ask(asker);
    }

    // Set on one that runs, Quickshell would run it once more afterwards, and a choice made meanwhile would get
    // the end of that one in place of its own.
    function ask(process: Process) {
        if (!process.running)
            process.running = true;
    }

    /*! Looks for what stands in the way of \a what, and tells by \l clear or \l refused. */
    function check(what: string) {
        search(what, false);
    }

    /*! Looks once more, then has logind do \a what. Tells by \l planned or \l refused. */
    function plan(what: string) {
        search(what, true);
    }

    /*! Asks logind whether it may be suspended as it is now, and tells by \l suspendable. */
    function suspend() {
        if (planner.running)
            return;
        wanted = "suspend";
        look();
    }

    /*! Lets go of what is being asked about. */
    function drop() {
        wanted = "";
        waiting = false;
    }

    // What one search finds holds for both, so one that is under way answers the last choice.
    function search(what: string, forGood: bool) {
        if (planner.running)
            return;
        wanted = what;
        seeker.forGood = forGood;
        ask(seeker);
    }

    readonly property string manager: "org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager"
    readonly property string call: "busctl --system --timeout=5 --json=short call " + manager

    Component.onCompleted: look()

    // A logind that hangs is not waited for longer than this, all of its questions together.
    component Limited: Process {
        property string script
        command: ["timeout", "5", "sh", "-c", script]
        stderr: StdioCollector {}
    }

    Timer {
        interval: 500
        running: computer.wanted !== ""
        onTriggered: computer.waiting = true
    }

    Limited {
        id: asker
        script: 'for one in suspend:CanSuspend reboot:CanReboot poweroff:CanPowerOff; do '
            + 'echo "${one%:*} $(' + computer.call + ' "${one#*:}")"; done'
        stdout: StdioCollector { id: answered }
        onExited: {
            computer.can = Rules.answers(answered.text);
            if (computer.wanted !== "suspend")
                return;
            computer.drop();
            computer.suspendable(computer.can.suspend);
        }
    }

    Limited {
        id: seeker
        property bool forGood
        script: 'id -u && ' + computer.call + ' ListInhibitors '
            + '&& all=$(loginctl list-sessions --no-legend) && echo "$all" | while read -r one rest; do '
            + '[ -z "$one" ] || { loginctl show-session "$one" '
            + '-p Id -p User -p Name -p Class -p State -p TTY -p Remote -p RemoteHost -p Service; echo; }; done'
        stdout: StdioCollector { id: seen }
        onExited: code => {
            const what = computer.wanted;
            if (what !== "reboot" && what !== "poweroff")
                return;
            computer.drop();
            const found = code === 0 ? Rules.obstacles(seen.text, Quickshell.env("XDG_SESSION_ID") ?? "") : null;
            const why = Rules.inTheWay(what, found);
            if (why)
                computer.refused(what, why);
            else if (!forGood)
                computer.clear(what, found.own);
            else
                planner.ask(what);
        }
    }

    Process {
        id: planner
        property string what
        function ask(wanted: string) {
            what = wanted;
            running = true;
        }
        // The permission first, for a password can take long and the time is reckoned from the yes. polkit
        // remembers it for the process that asked, which busctl then takes the place of, so it asks once.
        // Five seconds are enough for the session to end as at a logout. What still saves then is waited for by
        // systemd as it shuts down.
        command: ["sh", "-c", 'timeout 120 pkcheck --action-id "org.freedesktop.login1.$2" --process $$ '
            + '--allow-user-interaction > /dev/null && exec busctl --system --timeout=120 call ' + computer.manager
            + ' ScheduleShutdown st "$1" "$(date -d "+5 seconds" +%s%6N)"',
            "sh", what, what === "reboot" ? "reboot" : "power-off"]
        stderr: StdioCollector { id: said }
        onExited: code => {
            if (code === 0)
                computer.planned(what);
            else
                computer.refused(what, Rules.refusedBy(what, said.text));
        }
    }
}
