// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import "KeyRules.js" as Rules

/*! The keys that may log in to this account from other computers. */
Scope {
    id: keys

    /*! The keys, the odd lines and whether there is more, as KeyRules.read returns them. */
    property var found: ({ keys: [], odd: 0, more: false, account: "" })
    /*! Whether they were read. */
    property bool known: false
    readonly property bool busy: change.running
    /*! Why something was not done, or empty. */
    property string trouble

    readonly property string script: Qt.resolvedUrl("keys.py").toString().replace("file://", "")

    function add(line: string) {
        if (Rules.looksRight(line))
            run(["add"], line);
    }

    function remove(key: string) {
        run(["remove", key], "");
    }

    /*! What look() or open() found, as keys.py tells of a key, or null while that is not known. */
    property var seen: null

    /*! Finds out which key a \a line has that is being typed or was pasted. What is none goes no further, as it can be
        a secret one. */
    function look(line: string) {
        examine(Rules.looksRight(line) ? { work: ["look"], line: line } : null);
        trouble = Rules.refusal(line);
    }

    /*! The same for a file. */
    function open(path: string) {
        examine({ work: ["open", path], line: "" });
    }

    // The last that was asked for counts, also when that is nothing.
    function examine(wanted: var) {
        seen = null;
        trouble = "";
        looker.next = wanted;
        looker.stale = looker.running;
        looker.begin();
    }

    // What was typed goes to the script as its input, since everybody here can read what a program is started with.
    function run(work: var, line: string) {
        if (busy)
            return;
        trouble = "";
        change.line = line;
        change.stdinEnabled = true;
        change.exec(["/usr/bin/python3", "-I", script, ...work]);
    }

    Process {
        id: reader
        command: ["/usr/bin/python3", "-I", keys.script, "list"]
        // Without Python nothing exits.
        onRunningChanged: if (!running && !keys.known && keys.trouble === "") lost.start()
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const found = Rules.read(text);
                keys.known = found !== null;
                keys.found = found ?? { keys: [], odd: 0, more: false, account: "" };
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text !== "") keys.trouble = text.trim().split("\n").pop() }
    }

    Timer { id: lost; interval: 1000; onTriggered: if (!keys.known && keys.trouble === "") keys.trouble = qsTr("The keys could not be read. It needs python3.") }

    Process {
        id: looker
        // What is to be looked at, with its "line", and whether what runs is no longer wanted.
        property var next: null
        property bool stale: false
        property string line
        function begin() {
            // Another look can have begun it since it was put off.
            if (next === null || running)
                return;
            const { work, line: typed } = next;
            next = null;
            line = typed;
            stdinEnabled = true;
            exec(["/usr/bin/python3", "-I", keys.script, ...work]);
        }
        onStarted: {
            write(line);
            stdinEnabled = false;
        }
        stdout: StdioCollector { id: told }
        stderr: StdioCollector { id: complaints }
        onExited: code => {
            if (stale) {
                stale = false;
                Qt.callLater(begin);
                return;
            }
            keys.seen = code === 0 ? JSON.parse(told.text) : null;
            keys.trouble = complaints.text.trim().split("\n").pop();
        }
    }

    Process {
        id: change
        property string line
        onStarted: {
            write(line);
            stdinEnabled = false;
        }
        stderr: StdioCollector { onStreamFinished: keys.trouble = text.trim().split("\n").pop() }
        onExited: reader.running = true
    }
}
