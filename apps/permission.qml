//@ pragma AppId mgem-permission
// SPDX-License-Identifier: GPL-3.0-or-later
// Shows the question in MGEM_QUESTION, which mgem-access-portal has written and waits for. What is said back goes to
// file descriptor 3: a number on a line every second, as a sign that this does not hang, and the answer as a line of
// JSON with "answer", which is "allow" or "deny", and "chosen". Without an answer it ends with none.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Hyprland
import Mgem.Permissions
import Mgem.Settings

ShellRoot {
    id: root

    readonly property var asked: JSON.parse(Quickshell.env("MGEM_QUESTION") ?? "")
    property bool done: false

    function end(answer: var) {
        // Closing the window tells that it was closed.
        if (done)
            return;
        done = true;
        if (answer)
            back.setText(JSON.stringify(answer) + "\n");
        Qt.quit();
    }

    // Dresses the window as the settings say.
    Settings { id: settings }

    FileView {
        id: back
        path: "/proc/self/fd/3"
        blockWrites: true
        atomicWrites: false
        preload: false
        onSaveFailed: Qt.exit(1)
    }
    Timer {
        // FileView writes nothing when the text is that of the last time.
        property int count: 0
        interval: 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: back.setText(++count + "\n")
    }

    // Nothing is asked under the lock, while a password is asked for or as the screens go off.
    ScreenFacts {
        id: facts
        onTold: place.place(root.asked.over ? root.asked.asker : "")
        onClosed: root.end(null)
        Component.onCompleted: ask()
    }

    OverWindow { id: place; onReady: question.visible = true }

    PermissionQuestion {
        id: question
        asked: root.asked
        keyboardFollows: !settings.values.clickFocus
        onAnswered: allowed => root.end({ answer: allowed ? "allow" : "deny", chosen: allowed ? chosen : [] })
        onAbandoned: root.end(null)
    }
}
