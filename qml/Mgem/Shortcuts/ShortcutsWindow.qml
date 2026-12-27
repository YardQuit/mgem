// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Wayland
import Mgem.Files
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Toolkit

/*!
    The keyboard shortcuts of the whole desktop. Other keys are given by pressing them, and one for a
    program or a command of one's own can be added. A change is made at once.
*/
ListWindow {
    id: win

    readonly property string fresh: "+"
    readonly property string typed: "+command"

    /*! What the window is at: "" for the list, "program" and "command" to add one, "keys" to press them, "taken" to answer. */
    property string step: ""
    /*! The command that is being added, or empty when keys are changed. */
    property string command: ""
    /*! The shortcut that is being changed, as it was when that began, or null. */
    property var target: null
    /*! The keys that were pressed and belong to another. */
    property string wanted: ""
    /*! What came of the last wish. */
    property string note: ""

    readonly property var chosen: list.items.find(one => one.value === panel.chosen) ?? null
    readonly property var other: wanted === "" ? null : ShortcutRules.holder(list.items, wanted, target?.value ?? "")

    readonly property var titles: ({
        terminal: qsTr("New terminal"), launch: qsTr("Start a program by its name"), programs: qsTr("All programs"),
        files: qsTr("New file window"), control: qsTr("Control Panel"), demo: qsTr("Demo of the buttons and menus"),
        close: qsTr("Close the window"), mode: qsTr("Next mode: desktop, strip, grid"), titles: qsTr("Show or hide title bars"),
        lock: qsTr("Lock the screen"), leave: qsTr("Leave the session at once"),
        louder: qsTr("Volume up"), quieter: qsTr("Volume down"), mute: qsTr("Sound off or on"),
        microphone: qsTr("Microphone off or on"), brighter: qsTr("Screen brighter"), darker: qsTr("Screen darker"),
        focus_left: qsTr("Go to the window on the left"), focus_right: qsTr("Go to the window on the right"),
        focus_up: qsTr("Go to the window above"), focus_down: qsTr("Go to the window below"),
        move_left: qsTr("Move the window left"), move_right: qsTr("Move the window right"),
        move_up: qsTr("Move the window up"), move_down: qsTr("Move the window down"),
        size_left: qsTr("Make the window narrower"), size_right: qsTr("Make the window wider"),
        size_up: qsTr("Make the window lower"), size_down: qsTr("Make the window higher"),
        power: qsTr("Power key"), drag: qsTr("Move a window with the mouse"), stretch: qsTr("Size a window with the mouse")
    })

    function titleOf(one: var): string {
        if (one.kind === "file")
            return Listing.shown(one.said) || qsTr("From your hyprland.lua");
        if (one.kind === "own")
            return nameOf(one.command);
        if (one.name.endsWith("_too"))
            return qsTr("%1, second keys").arg(titles[one.name.slice(0, -4)]);
        const [family, number] = one.name.split("_");
        return titles[one.name] ?? (family === "go" ? qsTr("Go to workspace %1") : qsTr("Send the window to workspace %1")).arg(number);
    }

    // A program is told by its name, any other command as it is.
    function nameOf(command: string): string {
        const id = /^mgem launch ([\w.-]+)$/.exec(command)?.[1];
        return programs.items.find(item => item.value === id)?.name ?? Listing.shown(command);
    }

    function back(): bool {
        if (panel.endSearch())
            return true;
        if (step === "")
            return false;
        stepBack();
        return true;
    }

    function stepBack() {
        const adding = command !== "" || step !== "keys" && step !== "taken";
        step = "";
        command = "";
        wanted = "";
        target = null;
        panel.endSearch();
        // Not the catcher any more, which would keep every key to itself.
        panel.takeFocus();
        if (adding)
            panel.chosen = "";
    }

    function press(again: string) {
        note = again;
        wanted = "";
        step = "keys";
        Qt.callLater(() => catcher.forceActiveFocus());
    }

    // Keys were pressed.
    function take(keys: string) {
        const other = ShortcutRules.holder(list.items, keys, target?.value ?? "");
        if (ShortcutRules.isTyping(keys)) {
            press(qsTr("%1 is needed for typing. Hold Super, Ctrl or Alt with it.").arg(ShortcutRules.spoken(keys)));
        } else if (other && (other.kind === "fixed" || other.kind === "file")) {
            press(qsTr("%1 stays with \"%2\". Press other keys.").arg(ShortcutRules.spoken(keys)).arg(titleOf(other)));
        } else if (other) {
            wanted = keys;
            note = "";
            step = "taken";
        } else {
            give(keys);
        }
    }

    // One's own are told by their place in the file, where something else can be by now.
    function isThere(): bool {
        list.refresh();
        if (command !== "" || target && list.items.some(one => one.value === target.value && one.command === target.command))
            return true;
        stepBack();
        panel.chosen = "";
        note = qsTr("The shortcuts were changed elsewhere. Choose again.");
        return false;
    }

    function give(keys: string) {
        if (!isThere())
            return;
        const adding = command !== "", place = list.saved.own.length, value = target?.value ?? "";
        const problem = list.save(adding ? ShortcutRules.added(list.saved, command, keys)
            : ShortcutRules.assigned(list.saved, value, keys));
        stepBack();
        panel.chosen = adding ? "own:" + place : value;
        Qt.callLater(panel.reveal);
        note = problem || (keys !== "" && ShortcutRules.isOfPrograms(keys)
            ? qsTr("Programs do not get %1 any more.").arg(ShortcutRules.spoken(keys)) : "");
    }

    title: step === "program" || step === "command" ? qsTr("Shortcuts/Add/") : qsTr("Shortcuts")

    ShortcutList { id: list }
    ProgramList { id: programs }

    // Hyprland keeps its shortcuts to itself meanwhile, so that they can be pressed here.
    ShortcutInhibitor {
        window: win
        enabled: win.step === "keys"
    }

    Item {
        id: catcher
        objectName: "catcher"
        // Someone who goes to another window does not want this any more.
        onActiveFocusChanged: if (!activeFocus && win.step === "keys") Qt.callLater(() => {
            if (!activeFocus && win.step === "keys")
                win.stepBack();
        })
        // No shortcut of this window is to come first.
        Keys.onShortcutOverride: event => event.accepted = win.step === "keys"
        Keys.onPressed: event => {
            event.accepted = win.step === "keys";
            if (!event.accepted || event.isAutoRepeat)
                return;
            const keys = ShortcutRules.pressed(event.key, event.modifiers, event.nativeScanCode);
            if (keys === "Escape")
                win.stepBack();
            else if (keys === null)
                win.press(qsTr("This key has no name. Press another."));
            else if (keys !== "")
                win.take(keys);
        }
    }

    panel {
        searchable: true
        items: step === "program" ? [{ name: qsTr("A command..."), value: typed, marked: false }]
                .concat(programs.items.filter(item => /^[\w.-]+$/.test(item.value))
                    .map(item => ({ name: item.name, value: item.value, words: item.words, detail: item.detail, marked: false })))
            : list.items.map(one => ({ name: titleOf(one), value: one.value, detail: ShortcutRules.spoken(one.keys) || qsTr("None"),
                    words: one.command ?? "", marked: one.changed ?? false }))
                .concat({ name: qsTr("Add a shortcut..."), value: fresh, marked: false })
        words: step === "keys" ? note || qsTr("Press the keys for \"%1\". Escape leaves it.").arg(command !== "" ? nameOf(command) : titleOf(chosen))
            : step === "taken" ? qsTr("%1 is used for \"%2\", which would then have none.").arg(ShortcutRules.spoken(wanted)).arg(other ? titleOf(other) : "")
            : step === "program" ? qsTr("Choose what the shortcut starts.")
            : step === "command" ? qsTr("Type the command as in a terminal.")
            : note || (!chosen ? qsTr("Choose a shortcut to change it. A star marks those that have not their usual keys.")
                : chosen.kind === "file" ? qsTr("It is in ~/.config/mgem/hyprland.lua, and is changed there.")
                : chosen.kind === "fixed" ? qsTr("It stays as it is.")
                : chosen.kind === "own" ? Listing.shown(chosen.command)
                : chosen.changed ? qsTr("Usually: %1").arg(ShortcutRules.spoken(ShortcutRules.usual[chosen.name])) : "")
        asked: step === "command" ? qsTr("Command") : ""
        actions: step === "keys" || step === "program" ? [{ id: "back", name: qsTr("Cancel") }]
            : step === "taken" ? [{ id: "back", name: qsTr("Cancel") }, { id: "give", name: qsTr("Use it here"), primary: true }]
            : step === "command" ? [{ id: "back", name: qsTr("Cancel") },
                { id: "command", name: qsTr("Next"), primary: true, off: !ShortcutRules.isCommand(panel.entry) }]
            : !chosen || chosen.kind === "file" || chosen.kind === "fixed" ? []
            : [chosen.kind === "own" ? { id: "remove", name: qsTr("Remove") } : { id: "usual", name: qsTr("Usual"), off: !chosen.changed },
                { id: "none", name: qsTr("None"), off: chosen.keys === "" }, { id: "change", name: qsTr("Change..."), primary: true }]
        // The search has hidden the one that was being changed.
        onChosenChanged: if (target && panel.chosen !== target.value) stepBack()
        onPicked: value => {
            note = "";
            if (step === "program") {
                panel.endSearch();
                if (value === typed) {
                    step = "command";
                } else {
                    command = "mgem launch " + value;
                    press("");
                }
            } else {
                if (step !== "")
                    stepBack();
                panel.chosen = value === fresh ? "" : value;
                if (value === fresh) {
                    panel.endSearch();
                    step = "program";
                }
            }
        }
        onActed: id => {
            note = "";
            if (id === "back") {
                stepBack();
            } else if (id === "command") {
                command = panel.entry;
                press("");
            } else if (id === "change") {
                target = chosen;
                press("");
            } else if (id === "give") {
                give(wanted);
            } else if (id === "none") {
                target = chosen;
                give("");
            } else if (id === "usual") {
                target = chosen;
                take(ShortcutRules.usual[chosen.name]);
            } else if (id === "remove") {
                target = chosen;
                if (!isThere())
                    return;
                const problem = list.save(ShortcutRules.removed(list.saved, target.value));
                stepBack();
                panel.chosen = "";
                note = problem;
            }
        }
    }
}
