// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Mgem.Settings
import "ScreenRules.js" as Rules

/*!
    Sets up the screens, in mgem-shell. A change is on trial until \l keep: without it the
    screens go back to what they were, so that nobody is left with a dark one. What was
    there before is in a file, and a trial that was cut off is undone at the next start.
    On battery the computer's own panel takes the lower rate that was chosen for it, without
    asking.
*/
Scope {
    id: screens

    /*! Whether a change waits for an answer. */
    property bool trial: false
    /*! How long it still waits. */
    property int seconds: 0
    /*! The name of the main screen, which has the desktop icons. */
    readonly property string main: Rules.mainOf(Quickshell.screens.map(screen => screen.name), list.saved)

    /*! The name of a screen that must stay on for now, since something on it is still working, or empty. */
    property string needed: ""

    /*! Whether the computer runs on its battery now. */
    property bool unplugged: false

    /*! Tries what \a text says, in the form of screens.json. Returns why it cannot, or an empty text. */
    function attempt(text: string): string {
        const values = Rules.checked(text);
        if (trial)
            return "The last change of the screens has not been answered yet.";
        if (!values)
            return "This is nothing that a screen can be set to.";
        if (!Rules.leavesOne(values, list.screens.map(screen => screen.name)))
            return "One screen has to stay on.";
        if (values[needed]?.on === false)
            return "Something is still being done from the desktop on that screen. Try again when it is done.";
        before.setText(JSON.stringify({ text: list.text() }));
        seconds = 15;
        trial = true;
        // Screens that are not connected now keep what they had.
        list.save(JSON.stringify(Rules.merged(list.saved, values), null, 4) + "\n");
        return "";
    }

    /*! Keeps the change. */
    function keep() {
        trial = false;
        before.setText("");
    }

    /*! Goes back to what was there before the change. */
    function undo() {
        let old = "";
        try {
            old = JSON.parse(before.text()).text;
        } catch (error) {
            console.warn("What the screens were like is not known. They are set by themselves.");
        }
        trial = false;
        list.save(old || "{}\n");
        before.setText("");
    }

    /*! Switches all screens on, or off until they are used again. Nothing about them is changed. */
    function light(on: bool) {
        Hyprland.dispatch(`hl.dsp.dpms({ action = "${on ? "on" : "off"}" })`);
    }

    Component.onCompleted: if (before.text() !== "") undo()

    ScreenList { id: list }

    Settled { id: plug; now: screens.unplugged }

    // In a virtual machine the screen is as large as its window. Elsewhere this ends at once.
    Process {
        running: true
        command: ["/usr/bin/bash", Qt.resolvedUrl("guest.sh").toString().replace("file://", "")]
    }

    FileView {
        id: before
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
            + "/mgem/screens-before.json"
        blockAllReads: true
        blockWrites: true
        printErrors: false
    }

    GeneratedFile {
        name: "hyprland-screens.lua"
        text: Rules.lua(Rules.onPower(list.saved ?? {}, list.screens, plug.value))
        // At a start, what is known of the plug and the panel comes a moment later. Writing before that would set the
        // screen twice.
        held: Object.values(list.saved ?? {}).some(screen => screen.battery) && !(plug.known && list.screens.length > 0)
        onWritten: apply.running = true
    }

    // Only a whole reload sets up the screens again.
    Process { id: apply; command: ["hyprctl", "reload"] }

    Timer {
        running: screens.trial
        interval: 1000
        repeat: true
        onTriggered: if (--screens.seconds <= 0) screens.undo()
    }
}
