// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files

/*!
    Puts a key or the prompt on another computer through mgem-put-key, which says what can come of it. Passwords do not
    come here: askssh.py asks for them and gives them to ssh.
*/
Scope {
    id: putter

    /*! What it has come to and waits with, as the program tells it, or null while it works. "broken" is the state when
        the program is not there or has ended by itself. */
    property var told: null
    /*! Whether something is running, which it is for a moment after stop(). */
    readonly property bool running: process.running

    /*! The login for the prompt is done, and it is still at work. */
    signal reached

    // What is to be done, or null when nothing is.
    property var job: null

    /*! Begins with a \a job, which ssh.py gives for "aim". */
    function put(job: var) {
        putter.job = job;
        told = null;
        // One that is still ending is waited for.
        if (!process.running)
            process.running = true;
    }

    /*! Answers what it waits with, by a word that the state has. */
    function answer(word: string) {
        const turn = told.turn;
        told = null;
        process.write(turn + " " + word + "\n");
    }

    /*! Ends what is being done, and ssh with it. */
    function stop() {
        job = null;
        told = null;
        process.running = false;
    }

    Process {
        id: process
        // The job that it was started with. What it says of an earlier one is no longer wanted.
        property var own: null
        command: ["/usr/libexec/mgem-put-key", Listing.pathOf(Qt.resolvedUrl("askssh.py").toString())]
        stdinEnabled: true
        onStarted: {
            own = putter.job;
            if (own)
                write(JSON.stringify(own) + "\n");
            else
                running = false;
        }
        stdout: SplitParser {
            onRead: line => {
                if (!putter.job || process.own !== putter.job)
                    return;
                const told = JSON.parse(line);
                if (told.state === "reached")
                    putter.reached();
                else
                    putter.told = told;
            }
        }
        // The program can be missing, and then nothing exits.
        onRunningChanged: {
            if (running || !putter.job)
                return;
            if (own !== putter.job && own !== null)
                Qt.callLater(() => { own = null; running = putter.job !== null; });
            else if (!["there", "done"].includes(putter.told?.state))
                putter.told = { state: "broken" };
        }
    }
}
