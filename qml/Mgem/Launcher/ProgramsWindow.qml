// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Menus
import Mgem.Settings
import Mgem.Toolkit
import "ProgramRules.js" as ProgramRules

/*!
    A window with the installed programs as icons. One that is opened is started. A list beside them shows those of a
    category or of a collection alone, and has the collections. Typing searches all of them, as ProgramRules.ranked
    does.
*/
FrameWindow {
    id: win

    /*! The programs, as ProgramList has them. */
    property var programs: []
    /*! The settings: their \c values, and \c save, as Settings has them. */
    required property var settings
    /*! Whether one click opens, as in FileGrid. */
    property alias oneClick: grid.oneClick
    /*! How many programs are started without a question. */
    readonly property int unasked: 8

    /*! The program with this id is to be started. */
    signal started(id: string)
    /*! The window is done with. */
    signal finished

    /*! What the window adds to the menu bar. */
    readonly property var menus: [viewMenu]

    readonly property var values: settings.values
    readonly property var groups: ProgramGroups.groups(values, programs)
    // The key of what was chosen last, as ProgramSide has them, and of what is shown. A collection that is deleted or a
    // category that lost its last program shows all, until it is back: a file that another program writes can be read
    // half-written.
    property string picked
    readonly property string chosen: picked.startsWith("collection:") && groups.collection.has(picked.slice(11))
        || picked.startsWith("category:") && groups.category.get(picked.slice(9))?.length > 0 ? picked : ""
    readonly property string kind: chosen.slice(0, chosen.indexOf(":"))
    readonly property string group: chosen.slice(chosen.indexOf(":") + 1)
    readonly property string groupName: kind === "collection" ? Listing.shown(group)
        : kind === "category" ? ProgramGroups.label(group) : ""
    readonly property var within: (kind === "" ? null : groups[kind].get(group)) ?? programs
    // What a change of the settings could not do.
    property string note

    // Whether there is no room for both the list and the programs, and whether the list was asked for all the same.
    readonly property bool narrow: body.width > 0 && body.width < Theme.fontSize * 38
    property bool wanted: false
    onNarrowChanged: wanted = false
    readonly property bool listed: narrow ? wanted : values.programList
    onListedChanged: if (!listed && side.activeFocus) grid.takeKeyboard()

    function toggle() {
        if (narrow)
            wanted = !wanted;
        else
            save({ programList: !listed });
    }

    // Saves some settings, as Settings.save takes them. Returns whether they were.
    function save(changes: var): bool {
        note = settings.save(changes);
        return note === "";
    }

    function choose(key: string) {
        note = "";
        search.close();
        const before = chosen;
        picked = key;
        if (before === key)
            return;
        grid.currentIndex = -1;
        grid.marks = ({});
        grid.positionViewAtBeginning();
    }

    /*! Starts these programs, after a question when they are many. */
    function start(programs: var) {
        if (programs.length > unasked) {
            starting.programs = programs;
            starting.visible = true;
        } else
            for (const program of programs)
                started(program.value);
    }

    function startAll(name: string) {
        start(groups.collection.get(name) ?? []);
    }

    // Puts programs in a collection, or takes them out.
    function keep(name: string, ids: var, inside: bool) {
        save(values => (inside ? ProgramGroups.put : ProgramGroups.taken)(values, name, ids));
    }

    function categorize(programs: var, category: string) {
        save(values => ProgramGroups.categorized(values, programs, category));
    }

    function shift(name: string, by: int) {
        save(values => ProgramGroups.moved(values, name, by));
    }

    function askNew(ids: var) {
        if (values.collections.length >= ProgramGroups.most)
            return;
        naming.renaming = "";
        naming.ids = ids;
        naming.ask(ProgramGroups.freeName(values, qsTr("Collection")));
    }

    function askName(name: string) {
        naming.renaming = name;
        naming.ask(name);
    }

    function askDelete(name: string) {
        deleting.name = name;
        deleting.visible = true;
    }

    // Those of the dragged ids that are programs.
    function known(ids: var): var {
        const there = new Set(programs.map(one => one.value));
        return ids.filter(id => there.has(id));
    }

    // The menu of the chosen programs, at the first of them.
    function menuAtChosen() {
        const item = grid.itemAtIndex(Math.max(0, grid.currentIndex));
        if (grid.chosen.length > 0 && item)
            menu.openPrograms(grid.chosen, item, item.width / 2, item.height / 2);
    }

    title: qsTr("Programs")
    info: note || grid.selected?.detail
        || (groupName && !search.open ? groupName + ", " : "")
            + qsTr("%1 programs").arg(search.open ? programs.length : within.length)
    implicitWidth: Math.min(room.width, Theme.fontSize * 66)
    implicitHeight: Math.min(room.height, Theme.fontSize * 44)
    flickable: grid
    onCloseRequested: finished()
    onClosed: finished()
    onWithinChanged: search.show(within, [])

    Item {
        id: body
        anchors.fill: parent

        // Before the search, so that Tab goes from the box on to the list.
        Button {
            id: listButton
            objectName: "listButton"
            x: 8
            y: 8
            z: 1
            width: win.pixels.snap(height + 4)
            height: win.pixels.snap(Theme.fontSize + 16)
            checked: win.listed
            pixels: win.pixels
            Accessible.name: qsTr("Show list")
            onClicked: win.toggle()

            // A window with its left part marked.
            Item {
                readonly property color ink: listButton.inverted ? Theme.paper : Theme.ink
                anchors.centerIn: parent
                width: 18
                height: 14
                Rectangle { anchors.fill: parent; radius: 2; color: "transparent"; border.width: 1; border.color: parent.ink }
                Rectangle { width: 7; height: parent.height; topLeftRadius: 2; bottomLeftRadius: 2; color: parent.ink }
                // A button says by an underlined text that it has the keyboard, and this one has none.
                Rectangle { y: parent.height + 3; width: parent.width; height: 1; color: parent.ink; visible: listButton.activeFocus }
            }
        }

        FileSearch {
            id: search
            objectName: "search"
            width: parent.width
            height: implicitHeight
            grid: grid
            pixels: win.pixels
            standing: true
            hint: qsTr("Search all programs")
            lead: listButton.width + 8
            match: (items, text) => ProgramRules.ranked(win.programs, text)
        }

        ProgramSide {
            id: side
            objectName: "side"
            anchors { top: search.bottom; bottom: parent.bottom; left: parent.left }
            width: visible ? win.pixels.snap(Math.min(Theme.fontSize * (win.narrow ? 13 : 15), parent.width / 2)) : 0
            visible: win.listed
            groups: win.groups
            collections: win.values.collections
            chosen: win.chosen
            pixels: win.pixels
            programType: grid.programType
            onPicked: key => win.choose(key)
            onNewWanted: ids => win.askNew(win.known(ids))
            onDropped: (name, ids) => win.keep(name, win.known(ids), true)
            onMenuRequested: (name, item, x, y) => menu.openCollection(name, item, x, y)
            onRenameWanted: name => win.askName(name)
            onDeleteWanted: name => win.askDelete(name)
            onShifted: (name, by) => win.shift(name, by)
            onDone: grid.takeKeyboard()
        }

        FileGrid {
            id: grid
            objectName: "grid"
            readonly property string programType: "application/x-mgem-programs"
            anchors { top: search.bottom; bottom: parent.bottom; left: side.right; right: parent.right }
            pixels: win.pixels
            movable: item => true
            carry: uris => ({ [programType]: uris.map(uri => uri.slice("program:".length)).join("\n") })
            onOpened: item => win.started(item.value)
            onMenuRequested: (x, y) => {
                if (grid.chosen.length > 0)
                    menu.openPrograms(grid.chosen, grid, x, y);
            }

            Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }

            Label {
                x: 18
                y: 18
                width: parent.width - 36
                visible: win.kind === "collection" && !search.open && win.within.length === 0
                wrapMode: Text.Wrap
                text: qsTr("Drag programs to \"%1\" in the list, or use \"Add to collection\" in their menu.").arg(win.groupName)
            }
        }
    }

    Shortcut { sequence: "F9"; onActivated: win.toggle() }
    Shortcut {
        sequences: ["Menu", "Shift+F10"]
        onActivated: side.activeFocus ? side.askMenu() : win.menuAtChosen()
    }

    AppMenu {
        id: viewMenu
        title: qsTr("View")
        role: "view"

        MenuItem { text: qsTr("Find..."); keys: "^F"; onTriggered: search.find() }
        MenuItem { text: qsTr("Show list"); keys: "F9"; checked: win.listed; onTriggered: win.toggle() }
    }

    ProgramMenu {
        id: menu
        win: win
    }

    NameQuestion {
        id: naming
        // The collection that gets another name, or empty for a new one, and what a new one has.
        property string renaming
        property var ids: []
        title: renaming ? qsTr("Rename") : qsTr("New collection")
        words: renaming ? qsTr("Another name for \"%1\":").arg(Listing.shown(renaming)) : qsTr("A name for the collection:")
        answer: renaming ? qsTr("Rename") : qsTr("Make")
        refuses: name => name !== renaming && ProgramGroups.named(win.values, name)
            ? qsTr("There is a collection \"%1\" already.").arg(Listing.shown(name))
            : ProgramGroups.cut(name) === name ? ""
            : qsTr("A name has up to 60 letters, some of them to be seen.")
        onNamed: name => {
            if (!renaming) {
                if (win.save(values => ProgramGroups.added(values, name, ids)))
                    win.choose("collection:" + name);
                return;
            }
            const before = renaming, shown = win.chosen === "collection:" + before;
            // Chosen first, so that what is shown does not change meanwhile.
            if (shown)
                win.picked = "collection:" + name;
            if (!win.save(values => ProgramGroups.renamed(values, before, name)) && shown)
                win.picked = "collection:" + before;
        }
    }

    Question {
        id: deleting
        property string name
        title: qsTr("Delete")
        text: qsTr("Delete the collection \"%1\"? Its programs stay installed.").arg(Listing.shown(name))
        answer: qsTr("Delete")
        onAnswered: win.save(values => ProgramGroups.removed(values, name))
    }

    Question {
        id: starting
        property var programs: []
        title: qsTr("Start")
        text: qsTr("Start %1 programs?").arg(programs.length)
        answer: qsTr("Start")
        onAnswered: {
            for (const program of programs)
                win.started(program.value);
        }
    }
}
