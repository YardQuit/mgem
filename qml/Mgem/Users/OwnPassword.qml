// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import "UserRules.js" as Rules

/*!
    Changes the password of whoever uses the window, by mgem-password of the package mgem-helpers. That has passwd do it,
    which wants the present password first. Nothing is changed before the new one was given twice.
*/
Scope {
    id: own

    /*! Whether an answer is being looked at. */
    readonly property bool busy: program.running && !stopped && !waiting

    /*! Now \a what is to be typed: "present", "new" or "again". With \a trouble the last answer led to nothing. */
    signal asked(what: string, trouble: string)
    /*! It is over. Without \a trouble the password is changed. */
    signal ended(trouble: string)

    property bool waiting: false
    property bool stopped: true

    function begin() {
        stopped = waiting = false;
        // One that was given up may take a moment to end, and is followed by this one then.
        if (!program.running)
            start();
    }

    function answer(text: string) {
        waiting = false;
        program.write(JSON.stringify({ answer: text }) + "\n");
    }

    /*! Gives it up, with the password as it was. */
    function stop() {
        stopped = true;
        program.stdinEnabled = false;
    }

    function start() {
        program.stdinEnabled = true;
        program.running = true;
    }

    Process {
        id: program
        command: ["/usr/libexec/mgem-password"]
        // Go would write its registers into the journal in a crash.
        environment: ({ GOTRACEBACK: "none" })
        stdout: SplitParser {
            onRead: line => {
                if (own.stopped || !program.stdinEnabled)
                    return;
                const said = JSON.parse(line);
                const trouble = Rules.passwordTrouble(said);
                if (said.asks !== "") {
                    own.waiting = true;
                    own.asked(said.asks, trouble);
                } else if (said.changed || trouble !== "") {
                    own.stop();
                    own.ended(trouble);
                }
            }
        }
        stderr: SplitParser { onRead: line => console.warn("Change of password: " + line) }
        onRunningChanged: {
            if (running || own.stopped)
                return;
            if (!stdinEnabled) {
                own.start();
                return;
            }
            // It is missing, or has crashed.
            own.stopped = true;
            own.ended(Rules.passwordTrouble({ trouble: "unable", detail: "" }));
        }
    }
}
