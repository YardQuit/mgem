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
*/
Scope {
    id: computer

    /*!
        What logind answers to CanSuspend, CanReboot and CanPowerOff, by "suspend", "reboot" and
        "poweroff", as it was at the last \l look. Empty until it has answered.
    */
    property var can: ({})

    /*! Nothing stands in the way of \a what, which is "reboot" or "poweroff". */
    signal clear(what: string)
    /*! logind has taken \a what on, and does it within seconds: the session is to end now. */
    signal planned(what: string)
    /*! \a what cannot be done, and \a why says so to the person. Nothing is to be closed. */
    signal refused(what: string, why: string)

    /*! Whether there is anything to choose for "suspend", "reboot" or "poweroff". */
    function allows(what: string): bool {
        return Rules.possible(can[what]);
    }

    /*! Asks logind anew what can be done, without waiting for it. */
    function look() {
        asker.running = true;
    }

    /*! Looks for what stands in the way of \a what, and tells by \l clear or \l refused. */
    function check(what: string) {
        search(what, false);
    }

    /*! Looks once more, then has logind do \a what. Tells by \l planned or \l refused. */
    function plan(what: string) {
        search(what, true);
    }

    function search(what: string, forGood: bool) {
        if (seeker.running || planner.running)
            return;
        seeker.what = what;
        seeker.forGood = forGood;
        seeker.running = true;
    }

    function refuse(what: string, reasons: string) {
        refused(what, (what === "reboot" ? qsTr("The computer is not restarted, and nothing was closed.")
            : qsTr("The computer is not shut down, and nothing was closed.")) + "\n\n" + reasons);
    }

    readonly property string manager: "org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager"

    Component.onCompleted: look()

    Process {
        id: asker
        command: ["sh", "-c", 'for one in suspend:CanSuspend reboot:CanReboot poweroff:CanPowerOff; do '
            + 'echo "${one%:*} $(busctl --system --json=short call ' + computer.manager + ' "${one#*:}")"; done']
        stdout: StdioCollector { onStreamFinished: computer.can = Rules.answers(text) }
    }

    Process {
        id: seeker
        property string what
        property bool forGood
        command: ["sh", "-c", 'id -u && busctl --system --json=short call ' + computer.manager + ' ListInhibitors '
            + '&& all=$(loginctl list-sessions --no-legend) && echo "$all" | while read -r one rest; do '
            + '[ -z "$one" ] || { loginctl show-session "$one" -p User -p Name -p Class -p State; echo; }; done']
        stdout: StdioCollector { id: seen }
        onExited: code => {
            const found = code === 0 ? Rules.obstacles(seen.text) : null;
            if (!found) {
                computer.refuse(what, qsTr("logind does not answer."));
                return;
            }
            const reasons = found.blockers.map(one => qsTr("%1 holds it off: %2").arg(one.who).arg(one.why));
            if (found.others.length > 0)
                reasons.unshift(qsTr("Others are logged in: %1").arg(found.others.join(", ")));
            if (reasons.length > 0)
                computer.refuse(what, reasons.join("\n"));
            else if (!forGood)
                computer.clear(what);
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
        // Five seconds are enough for the session to end as at a logout. What still saves then is waited for by
        // systemd as it shuts down. polkit may ask for a password first, so busctl waits.
        command: ["sh", "-c", 'exec busctl --system --timeout=120 call ' + computer.manager
            + ' ScheduleShutdown st "$1" "$(date -d "+5 seconds" +%s%6N)"', "sh", what]
        stderr: StdioCollector { id: said }
        onExited: code => {
            if (code === 0)
                computer.planned(what);
            else
                computer.refuse(what, qsTr("logind refuses: %1").arg(said.text.trim().replace(/^Call failed: /, "")));
        }
    }
}
