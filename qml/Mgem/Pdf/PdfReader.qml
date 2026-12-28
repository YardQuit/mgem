// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files

/*!
    Asks read.py about one PDF, one thing at a time. For the file as it is later on, another one is made.
    First come the questions, then the pages that are wanted as pictures, and then what can wait. A
    picture that is not wanted any more is taken away.
*/
Scope {
    id: reader

    /*! The path of the file. */
    required property string path
    /*! The path of a folder for the pictures. */
    required property string folder
    /*! The pages to draw, the most urgent first: { page, width, height }, in pixels. */
    property var wanted: []
    /*! The pages that are drawn, a \c file for each by its keyOf. An empty one could not be drawn. */
    property var drawn: ({})

    /*! Counts what was changed on the pages. After another change they are drawn anew. */
    property int version: 0

    /*! Why the document that was open before cannot be gone on with, a problem of read.py's, or empty. */
    property string refusal: ""

    /*! How much of what is worked on is done, up to 1, or -1 when that is not told. */
    property real done: -1

    /*! read.py has ended by itself. All questions are answered with a problem from then on. */
    signal broken

    // Whether the document could be opened, so that there are pages to draw.
    property bool opened: false
    property bool ended: false
    property bool retired: false
    // { request, then, later } each.
    property var questions: []
    // What to do with the answer that is waited for.
    property var job: null

    /*! Returns the name of a page at a size, as in \l wanted. */
    function keyOf(want: var): string {
        return [version, want.page, want.width, want.height].join(" ");
    }

    /*! Asks something, as in read.py, and calls \a then with the answer. With \a later it can wait. */
    function ask(request: var, then: var, later: bool) {
        if (ended) {
            then({ problem: "broken" });
            return;
        }
        questions.push({ request: request, then: then, later: later });
        next();
    }

    /*! Forgets the questions of a kind that have not been asked yet. */
    function forget(kind: string) {
        questions = questions.filter(question => question.request.do !== kind);
    }

    /*! Gives up the signing that is worked on. It is answered with the problem "stopped", if it was not done yet. */
    function giveUp() {
        if (job && done < 1)
            process.write(JSON.stringify({ do: "stop" }) + "\n");
    }

    /*! Ends it. No question is answered any more. */
    function retire() {
        retired = true;
        destroy();
    }

    // Sends the next thing, when nothing is being answered.
    function next() {
        if (job || retired || ended || !process.running)
            return;
        const urgent = questions.findIndex(question => !question.later);
        if (urgent >= 0) {
            put(questions.splice(urgent, 1)[0]);
            return;
        }
        const keys = wanted.map(keyOf), old = Object.keys(drawn).find(key => !keys.includes(key));
        if (old !== undefined) {
            const picture = drawn[old].picture;
            keep(old, null);
            if (picture)
                put({ request: { do: "drop", picture: picture }, then: () => {} });
            else
                next();
            return;
        }
        const want = opened ? wanted.find(entry => !(keyOf(entry) in drawn)) : undefined;
        if (want) {
            const key = keyOf(want);
            put({ request: Object.assign({ do: "draw" }, want), then: answer => keep(key,
                { picture: answer.picture ?? 0, file: answer.file ? Listing.uriOf(answer.file) : "" }) });
        } else if (questions.length)
            put(questions.shift());
    }

    // Notes that a page is drawn, or forgets it.
    function keep(key: string, entry: var) {
        const all = Object.assign({}, drawn);
        if (entry)
            all[key] = entry;
        else
            delete all[key];
        drawn = all;
    }

    // Sends a question.
    function put(question: var) {
        job = answer => {
            if (question.request.do === "open")
                opened = !answer.problem;
            question.then(answer);
        };
        process.write(JSON.stringify(question.request) + "\n");
    }

    onWantedChanged: Qt.callLater(next)
    onVersionChanged: Qt.callLater(next)

    Process {
        id: process
        command: ["/usr/bin/python3", "-I", Listing.pathOf(Qt.resolvedUrl("read.py").toString()), reader.path,
                  reader.folder]
        environment: ({ PYTHONIOENCODING: "utf-8" })
        stdinEnabled: true
        running: true
        onStarted: reader.next()
        stdout: SplitParser {
            onRead: line => {
                if (reader.retired)
                    return;
                const answer = JSON.parse(line);
                reader.done = answer.done ?? -1;
                if (answer.done !== undefined)
                    return;
                const then = reader.job;
                reader.job = null;
                then?.(answer);
                reader.next();
            }
        }
        onExited: {
            if (reader.retired)
                return;
            const left = [reader.job, ...reader.questions.map(question => question.then)];
            reader.ended = true;
            reader.job = null;
            reader.questions = [];
            left.forEach(then => then?.({ problem: "broken" }));
            reader.broken();
        }
    }
}
