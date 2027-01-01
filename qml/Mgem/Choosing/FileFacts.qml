// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files

/*! Says what is at some addresses, beside the window, as a drive can take its time. */
Scope {
    id: facts

    /*! Whether an answer is waited for. */
    readonly property bool busy: job !== null
    property Process job: null

    /*!
        Calls \a done with a list of what is at each of the \a uris. \c found is "folder", "file", "link" for one that
        leads to a file or nowhere, "other" for what is neither file nor folder, such as a device, "free" for nothing,
        or "nowhere" when its folder is not there and "closed" when nothing can be written there. \c link is whether it
        is a link, also to a folder, and \c away whether it or a folder on the way is one. \c real is the address it has
        in the end, without any link, and \c place the same to be shown. A link that the whole home folder is reached by
        is the usual way there: it makes nothing \c away, and \c place goes by it. Only the last ones asked for are
        answered.
    */
    function ask(uris: var, done: var) {
        drop();
        job = look.createObject(facts, { uris: uris, done: done });
    }

    /*! Waits for no answer any longer. */
    function drop() {
        job?.destroy();
        job = null;
    }

    Component {
        id: look

        Process {
            id: looking
            required property var uris
            required property var done
            property int left: 2

            function part() {
                if (--left > 0 || facts.job !== looking)
                    return;
                const nothing = { found: "nowhere", link: false, away: false, real: "", place: "" };
                const list = answer.text === "" ? uris.map(() => nothing) : JSON.parse(answer.text);
                facts.drop();
                done(list);
            }

            command: ["/usr/bin/python3", "-I", "-S", Listing.pathOf(Qt.resolvedUrl("facts.py").toString())]
            stdinEnabled: true
            running: true
            stdout: StdioCollector { id: answer; onStreamFinished: looking.part() }
            onStarted: {
                write(uris.join("\n") + "\n");
                stdinEnabled = false;
            }
            onExited: part()
        }
    }
}
