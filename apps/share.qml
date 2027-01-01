//@ pragma AppId mgem-share
// SPDX-License-Identifier: GPL-3.0-or-later
// Has the person choose what a program may see of the screen. mgem-share-portal starts it and waits for it. The
// question is in file descriptor 4, and what is said back goes to 3, as helpers/internal/portal/window.go says: a
// number on a line every second, as a sign that this does not hang, and the answer as a line of JSON, as question.go
// has it. It ends without one when the screen is locked or a password is asked for.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Settings
import Mgem.Sharing

ShellRoot {
    id: root

    readonly property var asked: JSON.parse(given.text())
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
        id: given
        path: "/proc/self/fd/4"
        blockLoading: true
        onLoadFailed: Qt.exit(1)
    }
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
        onTold: place.place(root.asked.class)
        onClosed: root.end(null)
        Component.onCompleted: ask()
    }

    OverWindow { id: place; onReady: question.visible = true }

    // For the icons and names of the programs whose windows are shown.
    ProgramList { id: programs }

    ShareQuestion {
        id: question
        asked: root.asked
        programOf: windowClass => programs.loaded ? programs.known(programs.idOf(windowClass)) : null
        keyboardFollows: !settings.values.clickFocus
        onShared: (choice, again) => root.end(Object.assign({ answer: "share", again: again }, choice))
        onAbandoned: root.end({ answer: "cancel" })
        onPartWanted: {
            // It is not to be in the picture, which is taken once Hyprland has let it go.
            visible = false;
            gone.start();
        }
    }
    Timer { id: gone; interval: 250; onTriggered: part.active = true }

    PartToShare {
        id: part
        asker: root.asked.named ? root.asked.asker : qsTr("the program")
        keyboardFollows: question.keyboardFollows
        onChosen: (screenName, place) => question.part = { screen: screenName, part: place }
        onActiveChanged: if (!active) facts.ask()
    }
}
