// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Mgem.Notices
import Mgem.Settings
import "MistakeRules.js" as Rules

/*!
    The mistakes in Hyprland's settings, in mgem-shell. Hyprland forgets them at the first command that it gets from
    outside, so they are read right after each reload, and by bin/mgem-shell before the shell starts. While there is
    one, a change of the person's file has Hyprland read its settings again.
*/
Scope {
    id: mistakes

    /*!
        What there is to tell, with a \c title, a \c text and the text of the \c button that calls \l open, which is
        empty where there is no file to open. Null where all is well.
    */
    property var told: null

    /*!
        Opens the person's file with the mistake, or their file of settings, in the editor of MGEM. Where it is open
        there already, that window comes to the front.
    */
    function open() {
        if (find.running || start.running || appearing.running)
            return;
        start.file = opened;
        const editor = editors[opened];
        if (editor === undefined) {
            start.running = true;
            return;
        }
        find.command = ["hyprctl", "repl", `return (function() for _, w in ipairs(hl.get_windows()) do `
            + `if w.pid == ${editor} and w.class == "mgem-text" then mgem.switching.go(w.address) return "there" end `
            + `end return "none" end)()`];
        find.running = true;
    }

    // The process of the editor that was last started for each file.
    property var editors: ({})

    Process {
        id: find
        stdout: StdioCollector { onStreamFinished: if (text.trim() !== "there") start.running = true }
    }

    // It goes on when the shell ends.
    Process {
        id: start
        property string file
        command: ["sh", "-c", 'mgem-text "$1" > /dev/null 2>&1 & echo $!', "sh", file]
        stdout: StdioCollector {
            onStreamFinished: {
                mistakes.editors[start.file] = Number(text) || undefined;
                appearing.restart();
            }
        }
    }

    // Until its window is there a second click does nothing.
    Timer {
        id: appearing
        interval: 3000
    }

    // The person's file, and the one that open() opens.
    readonly property string own: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config")
        + "/mgem/hyprland.lua"
    property string opened: own
    // Those that it says it cannot open.
    property var missing: []

    function take(text: string) {
        noted.setText(text);
        const found = Rules.found(text);
        missing = found?.missing ?? [];
        if (!found) {
            rounds = 0;
            told = null;
            return;
        }
        // MGEM's files, and those that it writes. The person's can be the cause all the same.
        const ours = found.file.startsWith("/usr/share/mgem/") || found.file.startsWith(folders.state + "/");
        opened = found.file === "" || ours ? own : found.file;
        const lines = [];
        if (found.file !== "") {
            const home = Quickshell.env("HOME") + "/";
            // Of MGEM's files the name says enough.
            const file = ours ? found.file.slice(found.file.lastIndexOf("/") + 1)
                : found.file.startsWith(home) ? "~/" + found.file.slice(home.length) : found.file;
            lines.push(qsTr("%1, line %2").arg(NoticeRules.cut(file, 28, true)).arg(found.line));
        }
        if (found.message !== "")
            lines.push(NoticeRules.cut(found.message, 68));
        else if (found.file === "")
            lines.push(qsTr("Hyprland does not say what it is."));
        if (found.more > 0)
            lines.push(qsTr("and %1 more").arg(found.more));
        told = {
            title: ours ? qsTr("Mistake in MGEM's settings of Hyprland") : qsTr("Mistake in your settings of Hyprland"),
            text: lines.join("\n"),
            button: !ours ? qsTr("Open the file") : ownFile.text() !== "" ? qsTr("Open your file") : ""
        };
    }

    // What was read last. bin/mgem-shell writes it before the shell starts.
    FileView {
        id: noted
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-mistakes"
        blockAllReads: true
        blockWrites: true
        printErrors: false
    }

    Folders { id: folders }

    FileView {
        id: ownFile
        path: mistakes.own
        blockAllReads: true
        printErrors: false
    }

    Component.onCompleted: take(noted.text())

    // Whether there was another reload while one was being read.
    property bool again: false
    // Whether a file was saved while Hyprland read its settings, and is still to be looked at.
    property bool late: false

    Process {
        id: ask
        command: ["hyprctl", "configerrors"]
        stdout: StdioCollector { id: answer }
        onExited: code => {
            if (mistakes.again) {
                mistakes.again = false;
                running = true;
            } else if (code === 0) {
                mistakes.take(answer.text);
                // A file saved meanwhile may hold what Hyprland has not read. Only once, as the settings can write a
                // new text each time that they are read.
                mistakes.late = saved.running && !mistakes.late;
                if (!mistakes.late) {
                    for (const one of watched.instances)
                        one.seen = one.look();
                }
            }
        }
    }

    // Reloads that a change of a file has asked for, one soon after the other. A file that is written anew each time
    // that it is read, by a program that the settings start, must not go round for ever. A person who looks for the
    // mistake saves as often, but not as fast.
    property int rounds: 0
    readonly property int mostRounds: 20
    // Whether the next reload is one of those.
    property bool mine: false

    Timer {
        id: calm
        interval: 10000
        onTriggered: mistakes.rounds = 0
    }

    Process {
        id: reread
        command: ["hyprctl", "reload", "config-only"]
    }

    Connections {
        target: Hyprland
        function onRawEvent(event: HyprlandEvent) {
            if (event.name !== "configreloaded")
                return;
            if (mistakes.mine)
                mistakes.mine = false;
            else
                mistakes.rounds = 0;
            if (ask.running)
                mistakes.again = true;
            else
                ask.running = true;
        }
    }

    // Hyprland does not notice by itself that the file has been changed, since MGEM's file reads it.
    Variants {
        id: watched
        model: !mistakes.told ? [] : [...new Set([mistakes.own, mistakes.opened].concat(mistakes.missing))]

        WatchedFile {
            required property string modelData
            // What it held when Hyprland last read its settings.
            property string seen
            function look(): string {
                reload();
                return text();
            }
            place: modelData
            onChanged: saved.restart()
            Component.onCompleted: seen = look()
        }
    }

    // An editor can write a file in several steps. A file that the settings write as they are read has changed too,
    // but holds what it did.
    Timer {
        id: saved
        interval: 300
        onTriggered: {
            if (reread.running || ask.running) {
                restart();
            } else if (mistakes.rounds < mistakes.mostRounds && watched.instances.some(one => one.look() !== one.seen)) {
                mistakes.rounds++;
                calm.restart();
                mistakes.mine = true;
                reread.running = true;
            }
        }
    }
}
