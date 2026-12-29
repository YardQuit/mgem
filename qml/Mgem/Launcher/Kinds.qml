// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import "ProgramRules.js" as ProgramRules

/*! The programs that kinds of files are opened with, as the system keeps them. Nothing is read before \l read. */
Scope {
    id: root

    /*! What was read, as ProgramRules.kindsIn returns it, or null. */
    property var known: null
    /*! Whether a choice is being saved. */
    readonly property bool busy: keeping > 0

    /*! A choice was not saved, or does not count. \a reason is a sentence. */
    signal refused(reason: string)

    property int keeping: 0
    property var types: []
    // Goes up with whatever makes the answer to an earlier reading an old one.
    property int turn: 0

    /*! Reads what is known of some kinds, in place of what was read before. */
    function read(types: var) {
        root.types = types;
        turn++;
        job.createObject(root, { words: ["of", ...types], turn: turn });
    }

    /*! Makes a program, by its id, the usual one for some kinds. It is written also when this is gone before the end. */
    function keep(program: string, types: var) {
        keeping++;
        job.createObject(root, { words: ["keep", program, ...types], program: program });
    }

    function kept(found: var, program: string) {
        keeping--;
        known = Object.assign({}, known, found);
        // What was being read may be from before the choice.
        if (types.length > 0)
            read(types);
        const kinds = Object.values(found), other = kinds.find(kind => kind.usual !== program);
        const terminal = "terminal" in found;
        if (kinds.some(kind => kind.failed))
            refused(qsTr("The choice of the usual program could not be saved in ~/.config/%1.")
                .arg(terminal ? "xdg-terminals.list" : "mimeapps.list"));
        else if (other)
            refused([qsTr("The choice was saved, but the usual program is still another one."),
                other.before !== "" ? qsTr("%1 in ~/.config goes before it.").arg(other.before)
                    : terminal ? qsTr("xdg-terminal-exec, which starts the chosen one, is missing or cannot start it.") : ""]
                .join(" ").trim());
    }

    Component {
        id: job

        Process {
            id: asking
            required property var words
            property string program
            property int turn
            command: ["bash", Listing.pathOf(Qt.resolvedUrl("kinds.sh").toString()), ...words]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    const found = ProgramRules.kindsIn(text);
                    if (asking.program !== "")
                        root.kept(found, asking.program);
                    else if (asking.turn === root.turn)
                        root.known = found;
                    asking.destroy();
                }
            }
        }
    }
}
