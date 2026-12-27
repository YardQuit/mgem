// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.System

/*!
    What polkit wants to have allowed, one request after the other. A finger or the password
    allows it, whichever comes first. agent.py speaks with polkit; when it ends, what was asked
    is refused.
*/
Scope {
    id: requests

    /*! The request that is shown, as agent.py describes it, or null. */
    property var current: null

    /*! Whether the screens are off. No finger is taken then, since it may be meant to light them. */
    property bool dark: false
    onDarkChanged: tellDark()

    /*! Passes on an answer to what is asked. */
    function answer(text: string) {
        tell({ answer: text, question: current?.question ?? "" });
    }

    /*! Has another of the people asked, by the place in the list. */
    function choose(person: int) {
        tell({ person: person });
    }

    /*! Refuses the request. */
    function refuse() {
        tell({ refuse: true });
        refused = current?.id ?? 0;
        late.restart();
    }

    function tellDark() {
        if (agent.running)
            agent.write(JSON.stringify({ dark: dark }) + "\n");
    }

    function tell(what: var) {
        if (current)
            agent.write(JSON.stringify(Object.assign({ id: current.id }, what)) + "\n");
    }

    // A script that hangs must not keep the prompt, which has the keyboard, on the screen.
    property int refused: 0
    Timer {
        id: late
        interval: 2000
        onTriggered: if (requests.current?.id === requests.refused) agent.signal(9)
    }

    Kept {
        id: agent
        onStarted: requests.tellDark()
        command: ["/usr/bin/python3", "-I", Qt.resolvedUrl("agent.py").toString().replace("file://", "")]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                const said = JSON.parse(line);
                requests.current = said.id > 0 ? said : null;
            }
        }
        stderr: SplitParser { onRead: line => console.warn("Password prompt: " + line) }
        onRunningChanged: if (!running) requests.current = null
    }
}
