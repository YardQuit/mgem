// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    The fingerprints of the account that is logged in, through the programs of fprintd. It
    reads and stores them, and has polkit ask for the password before a change.
*/
Scope {
    id: fingers

    /*! Whether the reader is wanted. fprintd is not asked before, and adding ends with it. */
    property bool whole: false

    /*! Whether it has been found out what there is. */
    readonly property bool known: list.known
    /*! Whether there is a reader. */
    readonly property bool present: list.device !== ""
    /*! The fingers that are stored, by their names in FingerRules.all. */
    readonly property var stored: list.stored
    /*! Whether the system's sign-in takes fingers. */
    readonly property bool allowed: system.allowed

    /*! The finger that is being added, or empty. */
    property string adding
    /*! How many touches of it were read, and how many there are to be, or 0. */
    property int touches: 0
    property int wanted: 0
    /*! What came of the last touch or change, or empty. */
    property string message
    readonly property bool busy: adding !== "" || enrolment.running || removal.running

    /*! Asks fprintd again what there is, while \l whole. */
    function look() {
        if (whole)
            list.running = true;
    }

    /*! Reads a finger, one of FingerRules.all, and stores it. */
    function add(finger: string) {
        if (busy || !present || !FingerRules.all.includes(finger))
            return;
        touches = 0;
        wanted = 0;
        message = "";
        adding = finger;
        enrolment.said = "";
        enrolment.exec(["env", "LC_ALL=C", "fprintd-enroll", "-f", finger]);
    }

    /*! Stops adding a finger. Nothing of it is kept. */
    function stop() {
        enrolment.running = false;
        adding = "";
        message = "";
    }

    /*! Removes a stored finger. */
    function remove(finger: string) {
        if (busy || !stored.includes(finger))
            return;
        message = "";
        removal.exec(["sh", "-c", 'LC_ALL=C exec fprintd-delete "$(id -un)" -f "$1"', "sh", finger]);
    }

    function trouble(said: string): string {
        return said.includes("PermissionDenied") ? qsTr("That was not allowed.")
            // The programs of fprintd wait 25 seconds, also for the password.
            : said.includes("Timeout was reached") ? qsTr("The password took too long. Try again.")
            : said.includes("AlreadyInUse") ? qsTr("Another program is using the reader.")
            : qsTr("The reader cannot be used now.");
    }

    onWholeChanged: {
        if (whole)
            list.running = true;
        else
            stop();
    }

    Process {
        id: list
        property bool known: false
        property string device
        property var stored: []
        command: ["sh", "-c", 'LC_ALL=C exec fprintd-list "$(id -un)"']
        running: fingers.whole
        stderr: StdioCollector {}
        stdout: StdioCollector {
            onStreamFinished: {
                const report = FingerRules.report(text);
                list.device = report.device;
                list.stored = report.stored;
                list.known = true;
            }
        }
    }

    // Fedora has it here, and authselect's with-fingerprint puts it in or takes it out.
    Process {
        id: system
        property bool allowed: false
        command: ["grep", "-Eqs", "^auth.*pam_fprintd", "/etc/pam.d/fingerprint-auth"]
        running: fingers.whole
        onExited: code => allowed = code === 0
    }

    Process {
        id: enrolment
        property string said

        stderr: StdioCollector {}
        stdout: SplitParser {
            onRead: line => {
                enrolment.said += line + "\n";
                if (line.startsWith("Enrolling "))
                    stages.running = true;
                const result = FingerRules.result(line);
                if (fingers.adding === "" || result === "")
                    return;
                if (result === "enroll-stage-passed" || result === "enroll-completed")
                    fingers.touches++;
                fingers.message = ({
                    "enroll-stage-passed": qsTr("Good. Lift the finger and touch again."),
                    "enroll-completed": qsTr("The finger is stored."),
                    "enroll-swipe-too-short": qsTr("That was too short. Again."),
                    "enroll-finger-not-centered": qsTr("Put the finger in the middle. Again."),
                    "enroll-remove-and-retry": qsTr("Lift the finger and try again."),
                    "enroll-duplicate": qsTr("This finger is stored already."),
                    "enroll-data-full": qsTr("The reader has no room for more fingers."),
                    "enroll-disconnected": qsTr("The reader is gone."),
                    "enroll-failed": qsTr("The finger could not be stored.")
                })[result] ?? qsTr("That was not read. Again.");
            }
        }
        onExited: {
            if (fingers.adding === "")
                return;
            fingers.adding = "";
            // Without a word about a touch it never came to one.
            if (fingers.message === "")
                fingers.message = fingers.trouble(said);
            list.running = true;
        }
    }

    // It is known only while the reader is in use.
    Process {
        id: stages
        command: ["busctl", "--system", "--json=short", "get-property", "net.reactivated.Fprint", list.device,
            "net.reactivated.Fprint.Device", "num-enroll-stages"]
        stderr: StdioCollector {}
        stdout: StdioCollector {
            onStreamFinished: fingers.wanted = Math.max(0, Number(/"data":(\d+)/.exec(text)?.[1] ?? 0))
        }
    }

    Process {
        id: removal
        stderr: StdioCollector { id: removalErrors }
        stdout: StdioCollector { id: removalWords }
        onExited: code => {
            if (code !== 0)
                fingers.message = fingers.trouble(removalWords.text + removalErrors.text);
            list.running = true;
        }
    }
}
