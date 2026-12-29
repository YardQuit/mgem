// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files

/*!
    Asks one of the scripts that look after a kind of key, one thing at a time. keeping.py says what can be asked. The
    script is started by the first question, and remembers what it has shown until it is stopped.
*/
Scope {
    id: keeper

    /*! The name of the script, a file beside this one. */
    required property string script
    /*! Whether something is being done. */
    readonly property bool busy: job !== null
    /*! Whether the script is there, which it is for a while after it was told to end. */
    readonly property bool running: process.running

    // { request, then } of what is being done.
    property var job: null
    // Whether the script was told to end and has not yet.
    property bool ending: false

    /*! Asks for something, and calls \a then with the answer. Nothing is asked while it is busy. */
    function ask(request: var, then: var) {
        if (busy)
            return;
        job = { request: request, then: then };
        if (!process.running)
            process.running = true;
        else if (!ending)
            send();
    }

    /*! Ends the script, and with it what it is doing, which is answered with the problem "stopped". */
    function stop() {
        const left = job;
        job = null;
        ending = process.running;
        process.running = false;
        left?.then({ problem: "stopped" });
    }

    function send() {
        process.write(JSON.stringify(job.request) + "\n");
    }

    function finish(answer: var) {
        const done = job;
        job = null;
        done?.then(answer);
    }

    Process {
        id: process
        // Whatever the language of the session is, the script and this speak UTF-8.
        command: ["/usr/bin/python3", "-I", "-X", "utf8", Listing.pathOf(Qt.resolvedUrl(keeper.script).toString())]
        stdinEnabled: true
        onStarted: if (keeper.job) keeper.send()
        // Without Python nothing starts, and nothing exits either.
        onRunningChanged: {
            if (running)
                return;
            const again = keeper.ending && keeper.busy;
            keeper.ending = false;
            if (again)
                running = true;
            else
                keeper.finish({ problem: "broken" });
        }
        // What it still says while it ends is no answer to what was asked since.
        stdout: SplitParser { onRead: line => { if (!keeper.ending) keeper.finish(JSON.parse(line)); } }
        stderr: SplitParser { onRead: line => console.warn(line) }
    }
}
