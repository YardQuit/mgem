// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files

/*!
    Reads pictures of every kind that glycin knows, each in a sandbox, and has them as PNGs that
    an Image can show. They are read beside the window. A PNG stays in \l folder, so the
    same picture is there at once the next time.
*/
Scope {
    id: reader

    /*! The path of the folder for the PNGs, which holds nothing else. It is made when it is not there. */
    required property string folder
    /*!
        The pictures to read, the most urgent first. Each has a \c uri, the \c width and
        \c height to fit in, in screen pixels, and \c cover when it is to cover them instead. One
        that is no longer wanted is given up.
    */
    property var wanted: []

    /*! How many are read at a time. */
    property int atOnce: 1
    /*! Whether it is remembered what became of those that are no longer wanted, for many small ones. */
    property bool remembers: false

    property var found: ({})
    // The processes at work, by the key of what they read.
    property var jobs: ({})

    /*!
        Returns what became of one of the \l wanted: \c file, the PNG as a URI, with the picture's own
        \c width and \c height, or \c problem, a sentence. It is null until the picture is read.
    */
    function result(want: var): var {
        return want ? found[keyOf(want)] ?? null : null;
    }

    /*! Reads again what has changed since. */
    function refresh() {
        found = {};
        next();
    }

    /*! Reads one of the \l wanted again, whose PNG is gone. */
    function repeat(want: var) {
        found = Object.assign({}, found, { [keyOf(want)]: undefined });
        next();
    }

    function keyOf(want: var): string {
        return [want.uri, want.width, want.height, want.cover ? "cover" : "fit"].join("\n");
    }

    function next() {
        const keys = wanted.map(keyOf);
        if (!remembers && Object.keys(found).some(key => !keys.includes(key)))
            found = keys.reduce((left, key) => found[key] ? Object.assign(left, { [key]: found[key] }) : left, {});
        const now = keys.filter(key => !found[key]).slice(0, atOnce);
        for (const key of Object.keys(jobs).filter(key => !now.includes(key)))
            end(key);
        for (const key of now.filter(key => !jobs[key]))
            jobs[key] = reading.createObject(reader, { key: key });
    }

    function end(key: string) {
        const job = jobs[key];
        delete jobs[key];
        job.destroy();
    }

    function take(key: string, code: int, output: string) {
        end(key);
        const path = output.replace(/\n$/, ""), size = /-(\d+)x(\d+)\.png$/.exec(path);
        const answer = code === 0 && size ? { file: Listing.uriOf(path), width: Number(size[1]), height: Number(size[2]) }
            : { problem: code === 3 ? qsTr("Pictures are read by glycin, which is not installed.")
                : code === 4 ? qsTr("This picture is too large to be shown.")
                : code === 5 ? (folder.startsWith(Quickshell.env("XDG_RUNTIME_DIR") + "/")
                    ? qsTr("There is no room left in memory to show this picture.")
                    : qsTr("There is no room left on the disk to show this picture."))
                : qsTr("This picture cannot be shown. It may be damaged or of an unknown kind.") };
        found = Object.assign({}, found, { [key]: answer });
        next();
    }

    onWantedChanged: Qt.callLater(next)

    Component {
        id: reading

        Process {
            id: process
            required property string key
            property int left: 2
            property int code: 1

            function part() {
                if (--left === 0 && reader.jobs[key] === process)
                    reader.take(key, code, out.text);
            }

            command: {
                const [uri, width, height, way] = key.split("\n");
                return ["/usr/bin/python3", "-I", Listing.pathOf(Qt.resolvedUrl("read.py").toString()), uri, reader.folder,
                        width, height, way];
            }
            running: true
            stdout: StdioCollector { id: out; onStreamFinished: process.part() }
            onExited: code => {
                process.code = code;
                part();
            }
        }
    }
}
