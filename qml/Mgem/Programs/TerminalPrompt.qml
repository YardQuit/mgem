// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    The prompt of the terminal: how mgem-prompt draws it with these settings, and whether it is loaded in toolboxes,
    which is a line in ~/.bashrc and not among the settings. Nothing is asked before \l whole.
*/
Scope {
    id: root

    /*! Whether it is wanted. */
    property bool whole: false
    /*! The settings, as Look.settings returns them. */
    property var values: ({})
    /*! The lines of a prompt in a made-up place, each a list of parts with \c text, \c colour and \c bold. */
    property var lines: null
    /*! What "mgem-prompt toolboxes" tells: \c on, the \c file that is written and the \c line, or null. */
    property var toolboxes: null
    /*! Whether the program is there. */
    property bool present: true
    /*! Why ~/.bashrc was not changed, or empty. */
    property string trouble

    // The program reads those of the prompt alone.
    readonly property string asked: JSON.stringify(values, Object.keys(values).filter(name => name.startsWith("prompt")))
    onAskedChanged: show()
    onWholeChanged: {
        show();
        if (whole)
            ask([]);
    }

    function show() {
        // One that is running is followed by another when what it was given is old.
        if (!whole || preview.running)
            return;
        preview.given = asked;
        preview.running = true;
    }

    function setToolboxes(on: bool) {
        ask([on ? "on" : "off"]);
    }

    function ask(words: var) {
        if (bashrc.running)
            return;
        trouble = "";
        bashrc.exec(["sh", "-c", 'exec /usr/libexec/mgem-prompt toolboxes "$@"', "sh", ...words]);
    }

    Process {
        id: preview
        property string given
        command: ["sh", "-c", 'printf %s "$1" | /usr/libexec/mgem-prompt preview', "sh", given]
        stdout: StdioCollector {
            onStreamFinished: {
                root.present = text !== "";
                root.lines = text === "" ? null : JSON.parse(text).lines;
            }
        }
        onExited: if (given !== root.asked) Qt.callLater(root.show)
    }

    Process {
        id: bashrc
        stdout: StdioCollector {
            onStreamFinished: if (text !== "") root.toolboxes = JSON.parse(text)
        }
        stderr: StdioCollector {
            onStreamFinished: root.trouble = text.trim()
        }
    }
}
