// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import "Rules.js" as Rules

/*!
    The drives of the computer, asked from UDisks, the system's disk service. UDisks
    mounts and releases them; nothing here needs more rights than the person has.
*/
Scope {
    id: root

    /*! The drives, in the form of Listing.parse. */
    property var items: []

    /*! A drive has been mounted and its folder is to be shown. */
    signal opened(uri: string)
    /*!
        Something is to be said, under \a title. It takes the place of what was said before about the same drive,
        which \a about names.
    */
    signal told(title: string, text: string, about: string)

    readonly property string unanswered: "The disk service does not answer. Try again in a moment."
    function notYet(name: string): string {
        return `Something is still being done with "${name}". Do not take it out yet.`;
    }
    // The last answer, or empty when there was none.
    property string seen: ""
    // The drives that something is being done with, by path. One thing at a time, also
    // when a drive has several file systems.
    property var busy: ({})
    property int held: 0
    /*! Whether something is being done with a drive. */
    readonly property bool working: held > 0
    // How many users each drive has that called for it with use(), by path.
    property var used: ({})
    property bool reading: false
    property bool failed: false
    property var waiting: []

    /*! Opens a drive, one of \l items, and mounts it when it is not. */
    function open(item: var) {
        reach(item, "Not opened", false, uri => opened(uri));
    }

    /*!
        Mounts a drive, one of \l items, when it is not, and calls \a work with the URI of its
        folder, the drive as it is now, and a function. The drive is not released before
        that function has been called. When the drive cannot be used, or has another disk in
        it than \a item, the reason is told under \a title.
    */
    function use(item: var, title: string, work: var) {
        const path = item.drive.path;
        reach(item, title, true, (uri, now) => {
            used[path] = (used[path] ?? 0) + 1;
            let over = false;
            work(uri, now, () => {
                if (!over)
                    used[path]--;
                over = true;
            });
        });
    }

    // Calls \a done with the URI of the folder and the drive. With \a exact another file system
    // on the same drive will not do.
    function reach(item: var, title: string, exact: bool, done: var) {
        const path = item.drive.path;
        if (!begin(path, item.name))
            return;
        // The disk may have been changed since. Whether looking works does not matter, only what is there after it.
        work(item.drive.looks && item.drive.mount === "" ? [Rules.lookCommand(item.drive)] : [], () => read(worked => {
            const here = items.filter(other => other.drive.path === path);
            const now = worked && (exact ? here.find(other => Rules.isSame(item, other))
                : here.find(other => other.uri === item.uri) ?? here[0]);
            if (now) {
                mount(now, title, done);
                return;
            }
            free(path);
            told(title, worked ? `"${item.name}" is no longer there.` : unanswered, path);
        }));
    }

    function mount(item: var, title: string, done: var) {
        const drive = item.drive;
        const end = () => free(drive.path);
        const refuse = text => {
            end();
            told(title, text, drive.path);
        };
        if (drive.mount !== "") {
            end();
            done(drive.mount, item);
        } else if (drive.locked)
            refuse(`"${item.name}" is encrypted. MGEM cannot unlock it yet.`);
        else if (!drive.usable)
            refuse(drive.looks ? "There is no disk in the drive, or it cannot be read."
                : "There are no files on it that can be shown. It may be new or not formatted.");
        else
            work([Rules.mountCommand(drive)], answer => {
                end();
                const uri = Rules.mountedAt(answer);
                if (uri !== "")
                    done(uri, item);
                else
                    told(title, unanswered, drive.path);
            }, message => refuse(Rules.reasonFor(message, item.name)));
    }

    /*!
        Writes what is left on the drives, some of \l items, unmounts them and lets them go, so that they can be
        taken out. Each is told of as soon as it is done.
    */
    function eject(drives: var) {
        for (const item of drives)
            letGo(item);
    }

    function letGo(item: var) {
        const path = item.drive.path;
        if (used[path] > 0) {
            told("Not yet", notYet(item.name), path);
            return;
        }
        if (!begin(path, item.name))
            return;
        const end = (title, text) => {
            free(path);
            if (text !== "")
                told(title, text, path);
        };
        // What is mounted is asked again just before, and again before saying that it is safe.
        read(worked => {
            const now = items.find(other => other.uri === item.uri && other.drive.path === path);
            if (!worked || !now) {
                end("Not ejected", worked ? `"${item.name}" is no longer there.`
                    : `"${item.name}": ${unanswered} Do not take it out yet.`);
                return;
            }
            work(Rules.ejectCommands(now.drive), () => read(() => {
                if (!now.drive.stays && !Rules.isFree(seen, path))
                    end("Not ejected", `Something on "${now.name}" may still be in use. Do not take it out yet.`);
                else
                    end("Ejected", Rules.ejectedText(now));
            }), message => end("Not ejected", Rules.reasonFor(message, now.name)));
        });
    }

    /*! Reads the drives again, and has those look that do not tell of a new disk by themselves. */
    function refresh() {
        for (const item of items) {
            const drive = item.drive;
            if (drive.looks && drive.mounted.length === 0 && begin(drive.path, ""))
                work([Rules.lookCommand(drive)], () => {
                    free(drive.path);
                    read(null);
                });
        }
        read(null);
    }

    // Takes hold of a drive, unless something is being done with it. That is told when it has a name.
    function begin(path: string, name: string): bool {
        if (busy[path]) {
            if (name !== "")
                told("Not yet", notYet(name), path);
            return false;
        }
        busy[path] = true;
        held++;
        return true;
    }

    // Lets go of what begin() took.
    function free(path: string) {
        if (busy[path])
            held--;
        delete busy[path];
    }

    // Runs commands one after the other, then `done` with the last answer. The first that
    // fails ends it with `failed`; without that, failures are passed over.
    function work(commands: var, done: var, failed: var) {
        const next = (index, answer) => {
            if (index === commands.length)
                done(answer);
            else
                run(commands[index], (code, output, message) => {
                    if (code === 0 || !failed)
                        next(index + 1, output);
                    else
                        failed(message);
                });
        };
        next(0, "");
    }

    function run(command: var, done: var) {
        const job = caller.createObject(root, { command: command, done: done });
        job.running = true;
    }

    // Reads what UDisks knows, then calls `done` with whether it answered. There is one reading at a time, and who
    // asks during one waits for the next, since the present one may have missed something.
    function read(done: var) {
        waiting.push(done);
        if (!reading)
            startReading();
    }

    function startReading() {
        const served = waiting;
        waiting = [];
        reading = true;
        run(Rules.listCommand, (code, output) => {
            const found = code === 0 ? output : "", changed = found !== seen;
            const now = changed ? Rules.parse(found) : null;
            seen = found;
            failed = found === "" || (changed ? !now : failed);
            // Without an answer the icons stay as they were, and it is asked again soon.
            if (now)
                items = now;
            const worked = !failed;
            reading = false;
            for (const done of served)
                done?.(worked);
            if (waiting.length > 0 && !reading)
                startReading();
        });
    }

    Component.onCompleted: read(null)

    Component {
        id: caller

        Process {
            id: job
            required property var done
            property int left: 3
            property int code: 0
            property bool ended: false
            property bool over: false

            function part() {
                if (--left <= 0)
                    finish();
            }

            function finish() {
                if (over)
                    return;
                over = true;
                done(code, out.text, err.text);
                destroy();
            }

            // The messages are read, so they have to be in one language.
            environment: ({ LC_ALL: "C.UTF-8", LANGUAGE: "" })
            stdout: StdioCollector { id: out; onStreamFinished: job.part() }
            stderr: StdioCollector { id: err; onStreamFinished: job.part() }
            onExited: code => {
                job.code = code;
                ended = true;
                part();
            }
            // A command that could not be started does not exit, it only stops running.
            onRunningChanged: {
                if (!running && !ended) {
                    code = -1;
                    finish();
                }
            }
        }
    }

    Watcher {
        id: watch
        watching: Rules.watchCommand
        running: true
        onNoticed: settle.start()
    }

    // A drive that is put in tells of many changes at once.
    Timer { id: settle; interval: 300; onTriggered: root.read(null) }

    // Without the watching or an answer, look now and then, and try to start the watching again.
    Timer {
        interval: 5000
        repeat: true
        running: !watch.running || root.failed
        onTriggered: {
            watch.running = true;
            root.read(null);
        }
    }
}
