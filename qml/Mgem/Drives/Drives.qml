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
    /*! Something is to be said, under \a title. */
    signal told(title: string, text: string)

    readonly property string unanswered: "The disk service does not answer. Try again in a moment."
    // The last answer, or empty when there was none.
    property string seen: ""
    // The drives that something is being done with, by path. One thing at a time, also
    // when a drive has several file systems.
    property var busy: ({})
    property bool reading: false
    property bool failed: false
    property var waiting: []

    /*! Opens a drive, one of \l items, and mounts it when it is not. */
    function open(item: var) {
        const path = item.drive.path;
        if (!begin(path, true))
            return;
        // The disk may have been changed since. Whether looking works does not matter, only what is there after it.
        work(item.drive.looks && item.drive.mount === "" ? [Rules.lookCommand(item.drive)] : [], () => read(worked => {
            const now = worked && (items.find(other => other.uri === item.uri && other.drive.path === path)
                ?? items.find(other => other.drive.path === path));
            if (now) {
                mount(now);
                return;
            }
            delete busy[path];
            told("Not opened", worked ? `"${item.name}" is no longer there.` : unanswered);
        }));
    }

    function mount(item: var) {
        const drive = item.drive;
        const end = () => delete busy[drive.path];
        const refuse = text => {
            end();
            told("Not opened", text);
        };
        if (drive.mount !== "") {
            end();
            opened(drive.mount);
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
                    opened(uri);
            }, message => refuse(Rules.reasonFor(message, item.name)));
    }

    /*! Writes what is left, unmounts a drive and lets it go, so that it can be taken out. */
    function release(item: var) {
        const path = item.drive.path;
        if (!begin(path, true))
            return;
        const end = (title, text) => {
            delete busy[path];
            if (text !== "")
                told(title, text);
        };
        // What is mounted is asked again just before, and again before saying that it is safe.
        read(worked => {
            const now = items.find(other => other.uri === item.uri && other.drive.path === path);
            if (!worked || !now) {
                end("Not released", worked ? `"${item.name}" is no longer there.` : unanswered);
                return;
            }
            work(Rules.releaseCommands(now.drive), () => read(() => {
                if (!now.drive.stays && !Rules.isFree(seen, path))
                    end("Not released", `Something on "${now.name}" may still be in use. Do not take it out yet.`);
                else
                    end("Released", Rules.releasedText(now));
            }), message => end("Not released", Rules.reasonFor(message, now.name)));
        });
    }

    /*! Reads the drives again, and has those look that do not tell of a new disk by themselves. */
    function refresh() {
        for (const item of items) {
            const drive = item.drive;
            if (drive.looks && drive.mounted.length === 0 && begin(drive.path, false))
                work([Rules.lookCommand(drive)], () => {
                    delete busy[drive.path];
                    read(null);
                });
        }
        read(null);
    }

    function begin(path: string, asked: bool): bool {
        if (busy[path]) {
            if (asked)
                told("Not yet", "Something is still being done with this drive. Do not take it out yet.");
            return false;
        }
        busy[path] = true;
        return true;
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
