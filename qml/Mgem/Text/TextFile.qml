// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files

/*!
    One text file, read and saved beside the window. A file that another program has changed
    in the meantime is not written over unless that is asked for.
*/
Scope {
    id: file

    /*! The file, as a URI, or empty for a text that has none yet. */
    property string uri: ""
    /*! Why the text is not to be changed, a sentence, or empty. */
    property string locked: ""
    /*! Whether saving it would lose something that the file has. */
    property bool lossy: false
    /*! Whether something is being read or saved. */
    readonly property bool busy: job !== null

    /*! The file was read. For a new one the \a text is empty. */
    signal opened(text: string)
    /*! It was saved. */
    signal saved
    /*! It could not be read or saved. \a reason is a sentence. */
    signal failed(reason: string)
    /*! It was not saved, since another program has changed it or taken it away. \l save with \c force does it all the same. */
    signal changedOutside
    /*! It was not saved as \a uri, since there is a file with that name. */
    signal taken(uri: string)

    // How long a drive may take, in milliseconds.
    readonly property int patience: 60000

    // The state of the file that the text belongs to, as file.py has it.
    property string tag: "new"
    property bool crlf: false
    property Process job: null

    readonly property var reasons: ({
        kind: qsTr("This is not a text."),
        large: qsTr("This text is too large to be edited here. The most is 2 MB."),
        lines: qsTr("This text has lines too long to be edited here."),
        encoding: qsTr("This text is not in UTF-8, so its letters cannot be told."),
        denied: qsTr("You have no permission for this."),
        slow: qsTr("The drive does not answer. Save the text in another place."),
        full: qsTr("The drive is full. The text is not saved."),
        failed: qsTr("The file cannot be read or saved.")
    })
    readonly property var locks: ({
        ends: qsTr("Only for reading: its lines end in more than one way."),
        signs: qsTr("Only for reading: it has signs that would be lost."),
        denied: qsTr("Only for reading: you have no permission to change it.")
    })

    /*! Reads a file, by its path or URI. One that is not there is made when it is saved. */
    function open(name: string) {
        run(["read", name], "", answer => {
            if (answer.problem && answer.problem !== "missing") {
                failed(reasons[answer.problem] ?? reasons.failed);
                return;
            }
            uri = answer.uri;
            tag = answer.tag ?? "new";
            crlf = answer.crlf ?? false;
            locked = locks[answer.locked] ?? "";
            lossy = answer.locked === "ends" || answer.locked === "signs";
            opened(answer.text ?? "");
        });
    }

    /*! Saves \a text. With \a force it takes the place of what another program wrote. */
    function save(text: string, force: bool) {
        write(uri, force ? "any" : tag, text);
    }

    /*! Saves \a text as another file, which it is from then on. */
    function saveAs(name: string, text: string, force: bool) {
        write(name, force ? "any" : "new", text);
    }

    function write(name: string, against: string, text: string) {
        run(["save", name, against], JSON.stringify({ text: text, crlf: crlf }), answer => {
            if (answer.problem === "exists")
                taken(answer.uri);
            else if (name === uri && against !== "new" && ["changed", "missing"].includes(answer.problem))
                changedOutside();
            else if (answer.problem)
                failed(reasons[answer.problem] ?? reasons.failed);
            else {
                uri = answer.uri;
                tag = answer.tag;
                locked = "";
                lossy = false;
                saved();
            }
        });
    }

    function run(words: var, input: string, then: var) {
        if (busy)
            return;
        job = script.createObject(file, { words: words, input: input, then: then });
    }

    Component {
        id: script

        Process {
            id: process
            required property var words
            required property string input
            required property var then
            property int left: 2

            function part() {
                if (--left > 0 || file.job !== process)
                    return;
                let answer = { problem: "failed" };
                try {
                    answer = JSON.parse(out.text);
                } catch (error) {
                    console.warn("file.py gave no answer.");
                }
                end(answer);
            }

            function end(answer: var) {
                const then = process.then;
                file.job = null;
                then(answer);
                process.destroy();
            }

            readonly property Timer limit: Timer {
                interval: file.patience
                running: true
                onTriggered: {
                    // It is not to write an old text later on.
                    process.signal(9);
                    process.end({ problem: "slow" });
                }
            }

            command: ["/usr/bin/python3", "-I", Listing.pathOf(Qt.resolvedUrl("file.py").toString()), ...words]
            environment: ({ PYTHONIOENCODING: "utf-8" })
            stdinEnabled: true
            running: true
            onStarted: {
                write(input);
                stdinEnabled = false;
            }
            stdout: StdioCollector { id: out; onStreamFinished: process.part() }
            onExited: part()
        }
    }
}
