// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Mgem.Toolkit
import "BackgroundRules.js" as Rules

/*!
    The menu of a program in the background, or a list of such programs, hanging from the menu bar. A menu in a
    menu takes its place, with a line at the top that leads back. One that is too long for the screen is shown in parts.
*/
MenuPopup {
    id: popup

    /*! The programs, and what can be asked of them. */
    required property BackgroundPrograms background
    /*! How many lines there is room for on the screen. */
    property int most: 20
    /*! The number of the program whose menu it is, or 0 for the list. */
    property int from: 0

    /*! The left button, or Return, was used on a \a program in the list. */
    signal activated(program: var)

    // The programs in the list, as they were when it was opened: another one must not come under the pointer.
    property var listed: []
    // The program whose menu is seen, or null in the list.
    property var program: null
    // The lines that lead to the menu that is seen, each with its id and its text.
    property var path: []
    // The place of the first line that is seen, in a menu that is shown in parts.
    property int start: 0
    // The lines of the menu, null as long as they are not there, and whether the program does not answer.
    property var entries: null
    property bool silent: false

    /*! Opens the menu of a \a program, one of BackgroundPrograms.programs, under \a item. */
    function openMenu(program: var, item: Item) {
        listed = [];
        from = program.number;
        enter(program);
        openUnder(item);
    }

    /*!
        Opens a list of \a programs under \a item. There the left button does what the program does, and the right one
        opens its menu.
    */
    function openList(programs: var, item: Item) {
        listed = programs;
        from = 0;
        enter(null);
        openUnder(item);
    }

    function enter(one: var) {
        program = one;
        go([]);
    }

    function go(way: var) {
        path = way;
        start = 0;
        entries = null;
        silent = false;
        if (program)
            background.ask("menu", { number: program.number, line: level });
    }

    function back() {
        if (start > 0)
            start = Math.max(0, start - part);
        else if (path.length > 0)
            go(path.slice(0, -1));
        else if (listed.length > 0)
            enter(null);
        if (!program)
            background.ask("leave", {});
    }

    // Takes over how the menu is now, unless a line could change that is about to be chosen. The menu is closed before
    // it says which one was.
    function take() {
        const menu = background.menu;
        if (!program || menu?.number !== program.number || menu.line !== level
            || (entries !== null && (touched || !visible)))
            return;
        if (entries === null)
            settling.restart();
        silent = menu.lines === null;
        entries = menu.lines ?? [];
    }

    function choose(entry: var) {
        if (!settling.running)
            background.ask("choose", { number: program.number, line: level, entry: entry.id, text: entry.text });
    }

    // The id of the line whose menu is seen, or 0.
    readonly property int level: path[path.length - 1]?.id ?? 0
    readonly property bool leadsBack: start > 0 || path.length > 0 || (program !== null && listed.length > 0)
    // The lines that are left beside the ones that lead on and back.
    readonly property int part: Math.max(3, most - 2)
    readonly property var running: background.programs.map(one => one.number)
    readonly property var lines: {
        const found = [];
        if (leadsBack)
            found.push({ text: "< " + (path[path.length - 1]?.text ?? (program ? program.name : qsTr("Programs"))),
                stays: true, run: () => back() }, { line: true });
        const seen = program ? Rules.page(entries ?? [], start, part) : { lines: listed.slice(start, start + part),
            next: start + part < listed.length ? start + part : 0 };
        found.push(...seen.lines.map(program ? lineOf : lineFor));
        if (program && !entries?.length)
            found.push({ text: !entries ? "..." : silent ? qsTr("No answer") : qsTr("Nothing in it"), off: true });
        if (seen.next > 0)
            found.push({ text: qsTr("More..."), stays: true, run: () => start = seen.next });
        return found;
    }

    // The line for an entry of a program's menu.
    function lineOf(entry: var): var {
        const open = () => go(path.concat({ id: entry.id, text: entry.text }));
        return entry.divides ? { line: true } : { text: entry.text, off: entry.off, more: entry.more,
            checked: entry.ticked, stays: entry.more, ask: open, run: entry.more ? open : () => choose(entry) };
    }

    // The line for a program in the list.
    function lineFor(one: var): var {
        return { text: one.attention ? qsTr("%1 wants attention").arg(one.name) : one.name, program: one,
            off: !running.includes(one.number), more: one.menu, stays: one.only, ask: () => enter(one),
            run: () => one.only ? enter(one) : activated(one) };
    }

    grabs: false
    fontFamily: Theme.barFontFamily
    fontSize: Theme.barFontSize
    onSideRequested: by => { if (by < 0) back(); }
    onVisibleChanged: {
        if (visible)
            return;
        // At once: the menu of another screen's bar may open next.
        if (program)
            background.ask("leave", {});
        // What is chosen comes after this and still needs to know the program.
        Qt.callLater(() => { if (!visible) { listed = []; enter(null); } });
    }
    onRunningChanged: if (program && !running.includes(program.number)) close()
    onTouchedChanged: take()

    // The menu takes only its lines as children.
    readonly property Connections changes: Connections {
        target: popup.background
        function onMenuChanged() { popup.take(); }
    }
    // A second click must not go to the line that has just come under the pointer.
    readonly property Timer settling: Timer { interval: 250 }

    readonly property Instantiator rows: Instantiator {
        model: popup.lines.length

        function collect() {
            popup.items = Array.from({ length: count }, (_, place) => objectAt(place)).filter(item => item);
        }
        onObjectAdded: collect()
        onObjectRemoved: Qt.callLater(collect)

        delegate: MenuItem {
            id: row
            required property int index
            readonly property var told: popup.lines[index] ?? null
            readonly property var program: told?.program ?? null
            readonly property Component picture: Component {
                OneColour { name: row.program?.name ?? ""; sign: row.program?.sign ?? { drawing: "", picture: "" } }
            }
            text: told?.text ?? ""
            checked: told?.checked ?? false
            enabled: told !== null && !told.off
            line: told?.line ?? false
            more: told?.more ?? false
            stays: told?.stays ?? false
            sign: program ? picture : null
            onTriggered: told?.run()
            onMoreRequested: told?.ask()
        }
    }
}
