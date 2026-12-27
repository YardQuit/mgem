// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import "KeyRules.js" as Rules

/*! The keys that may log in to this account from other computers. */
Scope {
    id: keys

    /*! The keys, the odd lines and whether there is more, as KeyRules.read returns them. */
    property var found: ({ keys: [], odd: 0, more: false })
    /*! Whether they were read. */
    property bool known: false
    readonly property bool busy: change.running
    /*! Why something was not done, or empty. */
    property string trouble

    readonly property string script: Qt.resolvedUrl("keys.py").toString().replace("file://", "")

    function add(line: string) {
        run(["add", line]);
    }

    function remove(key: string) {
        run(["remove", key]);
    }

    function run(work: var) {
        if (busy)
            return;
        trouble = "";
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
                keys.found = found ?? { keys: [], odd: 0, more: false };
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text !== "") keys.trouble = text.trim().split("\n").pop() }
    }

    Timer { id: lost; interval: 1000; onTriggered: if (!keys.known && keys.trouble === "") keys.trouble = qsTr("The keys could not be read. It needs python3.") }

    Process {
        id: change
        stderr: StdioCollector { onStreamFinished: keys.trouble = text.trim().split("\n").pop() }
        onExited: reader.running = true
    }
}
