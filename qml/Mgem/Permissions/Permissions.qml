// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import "PermissionRules.js" as Rules

/*! What the desktop portal keeps of what programs may do, and changing it. mgem-permissions reads and writes it. */
Scope {
    id: root

    /*! Whether it is read, and followed while this is true. */
    property bool whole: false
    /*!
        The programs of which something is kept, each with its \c id, which is empty for all that have none, and its
        \c leaves. Each of those has a \c kind, a \c value and the \c choices for that, as mgem-permissions has them.
        Null until they are read. While they are followed none of them moves, see PermissionRules.
    */
    property var found: null
    /*! Why it could not be read or changed, or empty. */
    readonly property string trouble: [unread, unchanged].filter(text => text !== "").join("\n")

    property string unread
    property string unchanged

    /*! Keeps a \a value of a \a kind for the program with this \a id. */
    function set(kind: string, value: string, id: string) {
        if (change.running)
            return;
        unchanged = "";
        change.exec(command(["set", kind, value, id]));
    }

    // Through a shell, which says that the program is not there where this is all that would be said.
    function command(words: var): var {
        const script = '[ -x "$0" ] || { echo "This needs the package mgem-helpers." >&2; exit 127; }; exec "$0" "$@"';
        return ["sh", "-c", script, "/usr/libexec/mgem-permissions", ...words];
    }

    onWholeChanged: {
        if (!whole)
            return;
        found = null;
        unread = unchanged = "";
        again.stop();
    }

    function problem(text: string): string {
        return text.trim() === "" ? ""
            : qsTr("What programs may do could not be read or changed: %1").arg(Listing.shown(text.trim()));
    }

    Process {
        command: root.command(["follow"])
        running: root.whole && !again.running
        // It ends with its input.
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                try {
                    root.found = Rules.steady(root.found, JSON.parse(line));
                    root.unread = "";
                } catch (error) {
                    console.warn("mgem-permissions: " + error);
                }
            }
        }
        stderr: StdioCollector { onStreamFinished: root.unread = root.problem(text) }
        // When nobody looks it is stopped, which is no exit of its own (0).
        onExited: (code, how) => {
            if (how === 0 && code !== 0)
                again.start();
        }
    }
    // The store can be there again later.
    Timer { id: again; interval: 5000 }

    Process {
        id: change
        stderr: StdioCollector { onStreamFinished: root.unchanged = root.problem(text) }
    }
}
