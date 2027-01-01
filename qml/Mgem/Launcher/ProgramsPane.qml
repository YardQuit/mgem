// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit
import "ProgramRules.js" as ProgramRules

/*!
    What ProgramsWindow shows: the programs as icons, the list of their groups and the search. What needs a menu or a
    question is asked of the window, so that this is an item like any other.
*/
Item {
    id: pane

    /*! The programs, as ProgramList has them. */
    property var programs: []
    /*! The settings: their \c values, and \c save, as Settings has them. */
    required property var settings
    /*! The pixels of the screen. */
    property PixelGrid pixels: PixelGrid {}
    /*! Whether one click opens, as in FileGrid. */
    property alias oneClick: grid.oneClick
    /*! What scrolls. */
    readonly property alias flickable: grid

    /*! The program with this id is to be started. */
    signal started(id: string)
    /*! The window is done with. */
    signal finished
    /*! The menu of these programs, or of a collection, is wanted at \a x, \a y in \a item. */
    signal programsMenuWanted(programs: var, item: Item, x: real, y: real)
    signal collectionMenuWanted(name: string, item: Item, x: real, y: real)
    /*! So many are to be started that it should be asked first, and then \l startAll called. */
    signal manyWanted(programs: var)
    /*! A name is wanted: another for the collection \a before, or one for a new one, and then \l named called. */
    signal nameWanted(before: string, suggestion: string, ids: var)
    /*! A collection is to be deleted, after a question, by \l remove. */
    signal deletionWanted(name: string)

    /*! Takes the keyboard to the search box. */
    function find() {
        search.find();
    }

    /*! Shows the menu of what the keyboard is on. */
    function askMenu() {
        if (side.activeFocus)
            side.askMenu();
        else
            menuAtChosen();
    }

    // How many programs are started without a question.
    readonly property int unasked: 8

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
    /*! The name of the collection that is shown, or empty for other programs, as in a search. */
    readonly property string collection: kind === "collection" && !search.open ? group : ""
    readonly property var within: (kind === "" ? null : groups[kind].get(group)) ?? programs
    // What a change of the settings could not do.
    property string note

    // Whether there is no room for both the list and the programs, and whether the list was asked for all the same.
    readonly property bool narrow: width > 0 && width < Theme.fontSize * 38
    property bool wanted: false
    onNarrowChanged: wanted = false
    readonly property bool listed: narrow ? wanted : values.programList
    onListedChanged: if (!listed && side.activeFocus) grid.takeKeyboard()

    /*! Shows the list, or hides it. */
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

    /*! Shows the group with this key, as ProgramSide has them, and ends a search. */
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

    /*! Starts these programs, or says that they are too many to start unasked. */
    function start(programs: var) {
        if (programs.length > unasked)
            manyWanted(programs);
        else
            startAll(programs);
    }

    /*! Starts these programs, however many. */
    function startAll(programs: var) {
        for (const program of programs)
            started(program.value);
    }

    // Saves what one of ProgramGroups makes of the settings, unless it is nothing, as more would be kept than can be.
    function change(make: var, full: string): bool {
        if (make(values) === null) {
            note = full;
            return false;
        }
        return save(values => make(values) ?? ({}));
    }

    readonly property string tooManyPrograms:
        qsTr("A collection holds up to %1 programs.").arg(ProgramGroups.mostPrograms)
    readonly property string tooManyCollections: qsTr("There can be up to %1 collections.").arg(ProgramGroups.most)

    /*! Puts programs in a collection, or takes them out with \a inside false. */
    function keep(name: string, ids: var, inside: bool) {
        if (change(values => (inside ? ProgramGroups.put : ProgramGroups.taken)(values, name, ids), tooManyPrograms)
                && inside)
            tellUnkept(ids);
    }

    /*! Puts programs in a category, or in their own with an empty text. */
    function categorize(programs: var, category: string) {
        if (change(values => ProgramGroups.categorized(values, programs, category),
                qsTr("Up to %1 programs can be in another category than their own.").arg(ProgramGroups.mostMoved)))
            tellUnkept(programs.map(one => one.value));
    }

    /*! Moves a collection a place up, with \a by -1, or down, with 1. */
    function shift(name: string, by: int) {
        save(values => ProgramGroups.moved(values, name, by));
    }

    /*! Asks for the name of a new collection with the programs of these ids, unless there are as many as can be. */
    function askNew(ids: var) {
        if (values.collections.length >= ProgramGroups.most)
            note = tooManyCollections;
        else
            nameWanted("", ProgramGroups.freeName(values, qsTr("Collection")), ids);
    }

    /*!
        Gives the collection \a before the name \a name, or with an empty \a before makes one with the programs of
        these ids, and shows it. Returns whether that could be saved; \l note says why not.
    */
    function named(before: string, name: string, ids: var): bool {
        if (!before) {
            if (!change(values => ProgramGroups.added(values, name, ids), tooManyPrograms))
                return false;
            choose("collection:" + name);
            tellUnkept(ids);
            return true;
        }
        const shown = chosen === "collection:" + before;
        const saved = save(values => ProgramGroups.renamed(values, before, name));
        if (saved && shown)
            picked = "collection:" + name;
        return saved;
    }

    // Says that some of these ids were left out of what was saved, if any were.
    function tellUnkept(ids: var) {
        if (!ids.every(ProgramGroups.readable))
            note = qsTr("A program whose file name has a tab or another control sign, or over 255 letters, is left out.");
    }

    /*! Deletes a collection. */
    function remove(name: string) {
        save(values => ProgramGroups.removed(values, name));
    }

    // The menu of the chosen programs, at the first of them.
    function menuAtChosen() {
        const item = grid.itemAtIndex(Math.max(0, grid.currentIndex));
        if (grid.chosen.length > 0 && item)
            programsMenuWanted(grid.chosen, item, item.width / 2, item.height / 2);
    }

    /*! What to say in the line under the window's title. */
    readonly property string info: note || grid.selected?.detail
        || (groupName && !search.open ? groupName + ", " : "")
            + qsTr("%1 programs").arg(search.open ? programs.length : within.length)
    onWithinChanged: search.show(within, [])

    // Before the search, so that Tab goes from the box on to the list.
    Button {
        id: listButton
        objectName: "listButton"
        x: 8
        y: 8
        z: 1
        width: pane.pixels.snap(height + 4)
        height: pane.pixels.snap(Theme.fontSize + 16)
        checked: pane.listed
        pixels: pane.pixels
        Accessible.name: qsTr("Show list")
        onClicked: pane.toggle()

        // A window with its left part marked.
        Item {
            readonly property color ink: listButton.inverted ? Theme.paper : Theme.ink
            anchors.centerIn: parent
            width: 18
            height: 14
            Rectangle { anchors.fill: parent; radius: 2; color: "transparent"; border.width: 1; border.color: parent.ink }
            Rectangle { width: 7; height: parent.height; topLeftRadius: 2; bottomLeftRadius: 2; color: parent.ink }
        }
    }

    FileSearch {
        id: search
        objectName: "search"
        width: parent.width
        height: implicitHeight
        grid: grid
        pixels: pane.pixels
        standing: true
        hint: qsTr("Search all programs")
        lead: listButton.width + 8
        match: (items, text) => ProgramRules.ranked(pane.programs, text)
    }

    ProgramSide {
        id: side
        objectName: "side"
        anchors { top: search.bottom; bottom: parent.bottom; left: parent.left }
        width: visible ? pane.pixels.snap(Math.min(Theme.fontSize * (pane.narrow ? 13 : 15), parent.width / 2)) : 0
        visible: pane.listed
        groups: pane.groups
        collections: pane.values.collections
        chosen: pane.chosen
        pixels: pane.pixels
        programType: grid.programType
        onPicked: key => pane.choose(key)
        onNewWanted: ids => pane.askNew(ids)
        onDropped: (name, ids) => pane.keep(name, ids, true)
        onMenuRequested: (name, item, x, y) => pane.collectionMenuWanted(name, item, x, y)
        onRenameWanted: name => pane.nameWanted(name, name, [])
        onDeleteWanted: name => pane.deletionWanted(name)
        onShifted: (name, by) => pane.shift(name, by)
        onTyped: text => search.type(text)
        onDone: grid.takeKeyboard()
    }

    FileGrid {
        id: grid
        objectName: "grid"
        readonly property string programType: "application/x-mgem-programs"
        anchors { top: search.bottom; bottom: parent.bottom; left: side.right; right: parent.right }
        pixels: pane.pixels
        movable: item => true
        carry: uris => ({ [programType]: uris.map(uri => uri.slice("program:".length)).join("\n") })
        onOpened: item => pane.started(item.value)
        opensSeveral: true
        onSeveralOpened: items => pane.start(items)
        onTrashRequested: items => {
            if (pane.collection === "")
                return;
            pane.keep(pane.collection, items.map(one => one.value), false);
            // Held down, the key takes out no more.
            grid.currentIndex = -1;
            grid.marks = ({});
        }
        onMenuRequested: (x, y) => {
            if (grid.chosen.length > 0)
                pane.programsMenuWanted(grid.chosen, grid, x, y);
        }

        Shortcut { sequences: [StandardKey.Close]; onActivated: pane.finished() }

        Label {
            x: 18
            y: 18
            width: parent.width - 36
            visible: pane.collection !== "" && pane.within.length === 0
            wrapMode: Text.Wrap
            text: qsTr("Drag programs to \"%1\" in the list, or use \"Add to collection\" in their menu.").arg(pane.groupName)
        }
    }

    Shortcut { sequence: "F9"; onActivated: pane.toggle() }
    Shortcut { sequences: ["Menu", "Shift+F10"]; onActivated: pane.askMenu() }
}
