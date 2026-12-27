// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files

/*!
    Asks read.py about one PDF, one thing at a time. For the file as it is later on, another one is made. The pages that are wanted as pictures are drawn when
    nothing else is asked, and a picture that is not wanted any more is taken away.
*/
Scope {
    id: reader

    /*! The path of the file. */
    required property string path
    /*! The path of a folder for the pictures, for this reader alone. */
    required property string folder
    /*! The pages to draw, the most urgent first: { page, width, height }, in pixels. */
    property var wanted: []
    /*! The pages that are drawn, a URI for each by its keyOf. An empty one could not be drawn. */
    property var drawn: ({})

    property var questions: []
    // What is asked now: { then } with what to do with the answer.
    property var job: null

    function keyOf(want: var): string {
        return [want.page, want.width, want.height].join(" ");
    }

    /*! Asks something, as in read.py, and calls \a then with the answer. */
    function ask(request: var, then: var) {
        questions.push({ request: request, then: then });
        next();
    }

    /*! Forgets the questions of a kind that have not been asked yet. */
    function forget(kind: string) {
        questions = questions.filter(question => question.request.do !== kind);
    }

    function next() {
        if (job || !process.running)
            return;
        const keys = wanted.map(keyOf), old = Object.keys(drawn).find(key => !keys.includes(key));
        const question = questions.shift();
        if (question) {
            send(question.request, question.then);
        } else if (old !== undefined) {
            const picture = drawn[old].picture;
            keep(old, null);
            if (picture)
                send({ do: "drop", picture: picture }, () => {});
            else
                next();
        } else {
            const want = wanted.find(entry => !(keyOf(entry) in drawn));
            if (want)
                send(Object.assign({ do: "draw" }, want), answer => keep(keyOf(want),
                    { picture: answer.picture ?? 0, file: answer.file ? Listing.uriOf(answer.file) : "" }));
        }
    }

    function keep(key: string, entry: var) {
        const all = Object.assign({}, drawn);
        if (entry)
            all[key] = entry;
        else
            delete all[key];
        drawn = all;
    }

    function send(request: var, then: var) {
        job = { then: then };
        process.write(JSON.stringify(request) + "\n");
    }

    onWantedChanged: Qt.callLater(next)

    Process {
        id: process
        command: ["/usr/bin/python3", "-I", Listing.pathOf(Qt.resolvedUrl("read.py").toString()), reader.path, reader.folder]
        environment: ({ PYTHONIOENCODING: "utf-8" })
        stdinEnabled: true
        running: true
        onStarted: reader.next()
        stdout: SplitParser {
            onRead: line => {
                const answer = JSON.parse(line), job = reader.job;
                reader.job = null;
                job.then(answer);
                reader.next();
            }
        }
        onExited: {
            const job = reader.job;
            reader.job = null;
            job?.then({ problem: "broken" });
        }
    }
}
