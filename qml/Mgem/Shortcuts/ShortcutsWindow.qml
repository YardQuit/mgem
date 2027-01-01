// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Wayland
import Mgem.Files
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Settings
import Mgem.Toolkit

/*!
    The keyboard shortcuts of the whole desktop. A line has all keys that do one thing; one of them is
    marked, to be changed or deleted, and more are added by pressing them. A shortcut for a program or a
    command of one's own can be added. A change is made at once.
*/
ListWindow {
    id: win

    /*! The saved layouts of Strip, as the settings have them, to give one a key. */
    property var layouts: []

    readonly property string fresh: "+"
    readonly property string typed: "+command"
    readonly property string every: "+usual"

    /*!
        What the window is at: "" for the list, "program" and "command" to add one, "keys" to press them,
        "taken" and "usual" to answer.
    */
    property string step: ""
    /*! The command that is being added, or empty when keys are changed. */
    property string command: ""
    /*! The shortcut that is being changed, as it was when that began, or null. */
    property var target: null
    /*! The place of the key that is being changed, or -1 for one more. */
    property int place: -1
    /*! The keys that were pressed and belong to another. */
    property string wanted: ""
    /*! The names of the shortcuts that are to get their usual keys, while that is asked about. */
    property var names: []
    /*! What came of the last wish. */
    property string note: ""

    readonly property var chosen: list.items.find(one => one.value === panel.chosen) ?? null
    readonly property var other: wanted === "" ? null : ShortcutRules.holder(list.items, wanted, target?.value ?? "")
    readonly property var restoring: step === "usual" ? ShortcutRules.restored(list.saved, list.items, names) : null

    readonly property var titles: ({
        terminal: qsTr("New terminal"), launch: qsTr("Start a program by its name"), programs: qsTr("All programs"),
        menus: qsTr("Open the menus"),
        files: qsTr("New file window"), control: qsTr("Control Panel"), notices: qsTr("Notices"),
        close: qsTr("Close the window"), mode: qsTr("Next mode: desktop, strip, grid"), titles: qsTr("Show or hide title bars"),
        share: qsTr("Same width in Strip, or those of the layout"),
        dark: qsTr("Light or dark mode"),
        float: qsTr("Float the window in Strip and Grid"), window_size: qsTr("Give the window an exact size"),
        window_next: qsTr("Next window, the last used first"), window_previous: qsTr("Window before in that order"),
        window_hide: qsTr("Hide the window"), window_show_hidden: qsTr("Show all hidden windows"),
        whole_screen: qsTr("Full screen"), in_window: qsTr("Full screen in window"),
        page_down: qsTr("Page down"), page_up: qsTr("Page up"),
        stack: qsTr("Make a stack or take it apart"),
        stack_previous: qsTr("Window before in the stack"), stack_next: qsTr("Next window in the stack"),
        screenshot: qsTr("Screenshot window"),
        picture_part: qsTr("Picture of a part of the screen"), picture_window: qsTr("Picture of the window"),
        picture_screen: qsTr("Picture of the screen"), pick_colour: qsTr("Pick a colour from the screen"),
        record_part: qsTr("Record a part of the screen, or stop"), record_window: qsTr("Record the window, or stop"),
        record_screen: qsTr("Record the screen, or stop"),
        lock: qsTr("Lock the screen"), leave: qsTr("Leave the session at once"),
        suspend: qsTr("Suspend the computer"), restart: qsTr("Restart the computer"),
        shut_down: qsTr("Shut down the computer"),
        louder: qsTr("Volume up"), quieter: qsTr("Volume down"), mute: qsTr("Sound off or on"),
        microphone: qsTr("Microphone off or on"), brighter: qsTr("Screen brighter"), darker: qsTr("Screen darker"),
        focus_left: qsTr("Go to the window on the left"), focus_right: qsTr("Go to the window on the right"),
        focus_up: qsTr("Go to the window above"), focus_down: qsTr("Go to the window below"),
        move_left: qsTr("Move the window left"), move_right: qsTr("Move the window right"),
        move_up: qsTr("Move the window up"), move_down: qsTr("Move the window down"),
        stack_left: qsTr("Stack the window to the left"), stack_right: qsTr("Stack the window to the right"),
        stack_up: qsTr("Stack the window upwards"), stack_down: qsTr("Stack the window downwards"),
        size_left: qsTr("Make the window narrower"), size_right: qsTr("Make the window wider"),
        size_up: qsTr("Make the window lower"), size_down: qsTr("Make the window higher"),
        power: qsTr("Power key"), drag: qsTr("Move a window with the mouse"), stretch: qsTr("Size a window with the mouse"),
        usual: qsTr("Put back usual settings")
    })

    function titleOf(one: var): string {
        if (one.kind === "file")
            return Listing.shown(one.said) || qsTr("From your hyprland.lua");
        if (one.kind === "own")
            return nameOf(one.command);
        const [family, number] = one.name.split("_");
        return titles[one.name] ?? (family === "go" ? qsTr("Go to workspace %1") : qsTr("Send the window to workspace %1")).arg(number);
    }

    // A program and a layout are told by their names, any other command as it is.
    function nameOf(command: string): string {
        const layout = layouts.find(one => StripLayouts.command(one.name) === command);
        if (layout)
            return layoutName(layout);
        const id = /^mgem launch ([\w.-]+)$/.exec(command)?.[1];
        return programs.items.find(item => item.value === id)?.name ?? Listing.shown(command);
    }

    // The layout that a key is waited for, which can be renamed or deleted meanwhile, or an empty text.
    property string layoutAsked
    onLayoutsChanged: if (layoutAsked !== "" && !layouts.some(one => one.name === layoutAsked)) loseLayout(layoutAsked)

    function loseLayout(name: string) {
        stepBack();
        panel.chosen = "";
        note = qsTr("There is no layout \"%1\".").arg(Listing.shown(name));
    }

    /*! Comes to the front at the key of the layout with this name, or waits for one to be pressed if it has none. */
    function showLayout(name: string) {
        if (step !== "")
            stepBack();
        panel.endSearch();
        list.refresh();
        const wanted = StripLayouts.command(name), own = list.items.find(one => one.command === wanted) ?? null;
        panel.chosen = own?.value ?? "";
        note = "";
        if (!layouts.some(one => one.name === name)) {
            loseLayout(name);
        } else if (own?.keys.length > 0) {
            Qt.callLater(panel.reveal);
        } else {
            target = own;
            place = -1;
            command = own ? "" : wanted;
            layoutAsked = name;
            press("");
        }
        panel.Window.window?.requestActivate();
    }

    function layoutName(layout: var): string {
        return qsTr("Layout %1").arg(Listing.shown(layout.name));
    }

    function spokenAll(keys: var): string {
        return keys.map(one => ShortcutRules.spoken(one)).join("   ");
    }

    // What giving the usual keys would take from others and leave with them.
    function toll(lost: var, kept: var): string {
        const told = words => one => words.arg(ShortcutRules.spoken(one.keys)).arg(titleOf(one.from));
        return lost.map(told(qsTr("%1 goes from \"%2\".")))
            .concat(kept.map(told(qsTr("%1 stays with \"%2\".")))).join(" ");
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
        const adding = command !== "" || step === "program" || step === "command";
        step = "";
        command = "";
        layoutAsked = "";
        wanted = "";
        names = [];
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
        catcher.since = 0;
        step = "keys";
        Qt.callLater(() => catcher.forceActiveFocus());
    }

    // Keys were pressed, or Super was tapped.
    function take(keys: string) {
        const other = ShortcutRules.holder(list.items, keys, target?.value ?? "");
        const had = target?.keys.findIndex(one => ShortcutRules.same(one, keys)) ?? -1;
        if (ShortcutRules.isTyping(keys)) {
            press(qsTr("%1 is needed for typing. Hold Super, Ctrl or Alt with it.").arg(ShortcutRules.spoken(keys)));
        } else if (had >= 0) {
            const value = target.value;
            stepBack();
            panel.chosen = value;
            panel.choice = had;
            note = qsTr("%1 is there already.").arg(ShortcutRules.spoken(keys));
        } else if (other && ShortcutRules.isFixed(other)) {
            press(qsTr("%1 stays with \"%2\". Press other keys.").arg(ShortcutRules.spoken(keys)).arg(titleOf(other)));
        } else if (other) {
            wanted = keys;
            note = "";
            step = "taken";
        } else {
            give(keys);
        }
    }

    // One's own are told by their place in the file, where something else can be by now, and a key by its place.
    function isThere(): bool {
        list.refresh();
        const unchanged = one => one.value === target.value && one.command === target.command
            && String(one.keys) === String(target.keys);
        if (command !== "" || target && list.items.some(unchanged))
            return true;
        stepBack();
        panel.chosen = "";
        note = qsTr("The shortcuts were changed elsewhere. Choose again.");
        return false;
    }

    // Saves, goes back to the list and shows the shortcut `value` with the key at `mark`. Returns why it
    // could not be saved, or an empty text.
    function keep(saved: var, value: string, mark: int): string {
        const problem = list.save(saved);
        stepBack();
        panel.chosen = value;
        panel.choice = mark;
        Qt.callLater(panel.reveal);
        return problem;
    }

    // The keys take the place of the one that is being changed, or come after the others.
    function give(keys: string) {
        if (!isThere())
            return;
        let problem = "";
        if (command !== "") {
            problem = keep(ShortcutRules.added(list.saved, command, keys), "own:" + list.saved.own.length, 0);
        } else {
            const wanted = target.keys.slice(), mark = place < 0 ? wanted.length : place;
            wanted[mark] = keys;
            problem = keep(ShortcutRules.assigned(list.saved, target.value, wanted), target.value, mark);
        }
        note = problem || (ShortcutRules.isOfPrograms(keys)
            ? qsTr("Programs do not get %1 any more.").arg(ShortcutRules.spoken(keys)) : "");
    }

    // Deletes the marked key.
    function remove() {
        const mark = panel.choice;
        target = chosen;
        if (!isThere())
            return;
        const left = target.keys.filter((_, index) => index !== mark);
        note = keep(ShortcutRules.assigned(list.saved, target.value, left), target.value, Math.max(0, mark - 1));
    }

    // Gives the shortcuts of `names` their usual keys.
    function restore() {
        list.refresh();
        const wish = ShortcutRules.restored(list.saved, list.items, names), left = toll([], wish.kept);
        note = keep(wish.saved, target?.value ?? "", 0) || left;
    }

    title: step === "program" || step === "command" ? qsTr("Shortcuts/Add/") : qsTr("Shortcuts")

    ShortcutList { id: list }
    ProgramList { id: programs; pictured: false }

    // Hyprland keeps its shortcuts to itself meanwhile, so that they can be pressed here.
    ShortcutInhibitor {
        window: win
        enabled: win.step === "keys"
    }

    Item {
        id: catcher
        objectName: "catcher"
        /*! When Super was pressed that is still held alone, or 0. */
        property real since: 0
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
            since = since === 0 && ShortcutRules.isSuperAlone(event.key, event.modifiers) ? Date.now() : 0;
            const keys = ShortcutRules.pressed(event.key, event.modifiers, event.nativeScanCode);
            if (keys === "Escape")
                win.stepBack();
            else if (keys === null)
                win.press(qsTr("This key has no name. Press another."));
            else if (keys !== "")
                win.take(keys);
        }
        Keys.onReleased: event => {
            event.accepted = win.step === "keys";
            if (!event.accepted || event.isAutoRepeat || since === 0
                    || !ShortcutRules.isSuperAlone(event.key, event.modifiers))
                return;
            const quick = Date.now() - since <= ShortcutRules.tapTime;
            since = 0;
            if (quick)
                win.take(ShortcutRules.tap);
            else
                win.press(qsTr("For Super alone, tap it. Or hold it and press another key."));
        }
    }

    implicitWidth: Theme.fontSize * 44

    panel {
        searchable: true
        choiceLines: 2
        choices: step === "program" || step === "command" || !chosen ? []
            : chosen.keys.map(one => ShortcutRules.spoken(one))
        items: step === "program" ? [{ name: qsTr("A command..."), value: typed, marked: false }]
                .concat(programs.items.filter(item => /^[\w.-]+$/.test(item.value))
                    .map(item => ({ name: item.name, value: item.value, words: item.words, detail: item.detail, marked: false })))
                .concat(layouts.map(one => ({ name: layoutName(one), value: StripLayouts.command(one.name),
                    detail: one.widths.join("/") + "%", words: qsTr("strip widths"), marked: false })))
            : list.items.map(one => ({ name: titleOf(one), value: one.value, detail: spokenAll(one.keys) || qsTr("None"),
                    words: one.command ?? "", marked: one.changed ?? false, bold: false }))
        deeds: step === "program" ? [] : [{ name: qsTr("Add a shortcut..."), value: fresh, marked: false },
            { name: qsTr("The usual keys for all..."), value: every, marked: false }]
        words: step === "keys" ? note || qsTr("Press the keys for \"%1\", or tap Super alone. Escape leaves it.")
                .arg(command !== "" ? nameOf(command) : titleOf(target))
            : step === "taken" ? qsTr("%1 is used for \"%2\". Used here, it goes from there.")
                .arg(ShortcutRules.spoken(wanted)).arg(other ? titleOf(other) : "")
            : step === "usual" ? (target ? "" : qsTr("Every shortcut of MGEM gets its usual keys.") + " ")
                + toll(restoring?.lost ?? [], restoring?.kept ?? [])
            : step === "program" ? qsTr("Choose what the shortcut starts.")
            : step === "command" ? qsTr("Type the command as in a terminal.")
            : note || (!chosen ? qsTr("Choose a shortcut to change it. A star marks those that have not their usual keys.")
                : chosen.kind === "file" ? qsTr("It is in ~/.config/mgem/hyprland.lua, and is changed there.")
                : chosen.kind === "fixed" ? qsTr("It stays as it is.")
                : chosen.kind === "own" ? Listing.shown(chosen.command)
                : chosen.changed ? qsTr("Usually: %1").arg(spokenAll(ShortcutRules.usual[chosen.name]) || qsTr("None"))
                : chosen.keys.length > 1 ? qsTr("Click a key, or press Left or Right, to mark it.") : "")
        asked: step === "command" ? qsTr("Command") : ""
        actions: step === "keys" || step === "program" ? [{ id: "back", name: qsTr("Cancel") }]
            : step === "taken" ? [{ id: "back", name: qsTr("Cancel") }, { id: "give", name: qsTr("Use it here"), primary: true }]
            : step === "usual" ? [{ id: "back", name: qsTr("Cancel") },
                { id: "restore", name: qsTr("Use the usual keys"), primary: true }]
            : step === "command" ? [{ id: "back", name: qsTr("Cancel") },
                { id: "command", name: qsTr("Next"), primary: true, off: !ShortcutRules.isCommand(panel.entry) }]
            : !chosen || ShortcutRules.isFixed(chosen) ? []
            : [chosen.kind === "own" ? { id: "remove", name: qsTr("Remove command") }
                    : { id: "usual", name: qsTr("Usual keys"), off: !chosen.changed },
                { id: "delete", name: qsTr("Delete key"), off: chosen.keys.length === 0 },
                { id: "add", name: qsTr("Add a key..."), primary: chosen.keys.length === 0,
                    off: chosen.keys.length >= ShortcutRules.limit },
                { id: "change", name: qsTr("Change..."), primary: chosen.keys.length > 0,
                    off: chosen.keys.length === 0 }]
        // The search has hidden the one that was being changed.
        onChosenChanged: if (target && panel.chosen !== target.value) stepBack()
        // Another key was marked while one was being changed.
        onChoiceChanged: if (step === "keys" && place >= 0 && panel.choice !== place) stepBack()
        onPicked: value => {
            note = "";
            if (step === "program") {
                panel.endSearch();
                if (value === typed) {
                    step = "command";
                } else {
                    command = layouts.some(one => StripLayouts.command(one.name) === value) ? value
                        : "mgem launch " + value;
                    press("");
                }
            } else {
                if (step !== "")
                    stepBack();
                const own = value === fresh || value === every;
                panel.chosen = own ? "" : value;
                if (own)
                    panel.endSearch();
                if (value === fresh) {
                    step = "program";
                } else if (value === every) {
                    names = Object.keys(ShortcutRules.usual);
                    step = "usual";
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
            } else if (id === "change" || id === "add") {
                target = chosen;
                place = id === "add" ? -1 : panel.choice;
                press("");
            } else if (id === "give") {
                give(wanted);
            } else if (id === "delete") {
                remove();
            } else if (id === "usual") {
                target = chosen;
                names = [chosen.name];
                if (ShortcutRules.restored(list.saved, list.items, names).lost.length > 0)
                    step = "usual";
                else
                    restore();
            } else if (id === "restore") {
                restore();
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
