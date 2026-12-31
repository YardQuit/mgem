// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit

/*!
    The menu of the chosen programs, or of a collection. That of the programs has two that take its place, with a line
    at the top that leads back: the collections and the categories.
*/
MenuPopup {
    id: popup

    /*! The window, which does what is chosen. */
    required property var win

    // The programs that the menu is about, or the name of the collection when it is that of one.
    property var programs: []
    property string collection
    // "" for the first menu of the programs, "add" or "move".
    property string page
    readonly property var ids: programs.map(one => one.value)

    /*! Opens the menu of some programs at \a x, \a y in \a item. */
    function openPrograms(programs: var, item: Item, x: real, y: real) {
        popup.programs = programs;
        collection = "";
        page = "";
        openAt(item, x, y);
    }

    /*! Opens the menu of a collection at \a x, \a y in \a item. */
    function openCollection(name: string, item: Item, x: real, y: real) {
        programs = [];
        collection = name;
        page = "";
        openAt(item, x, y);
    }

    function turn(next: string) {
        page = next;
        settling.restart();
    }

    // What a line does, unless it has only just come under the pointer.
    function unlessNew(run: var): var {
        return () => {
            if (!settling.running)
                run();
        };
    }

    // A line that shows another menu in place of this one.
    function leads(text: string, next: string): var {
        return { text: text, more: true, stays: true, run: () => turn(next), ask: () => turn(next) };
    }

    function collectionLines(): var {
        const values = win.values, place = values.collections.findIndex(one => one.name === collection);
        const name = collection;
        return [
            { text: qsTr("Start all"), off: !win.groups.collection.get(name)?.length, run: () => win.startAll(name) },
            { line: true },
            { text: qsTr("Rename..."), keys: "F2", run: () => win.askName(name) },
            { text: qsTr("Delete..."), keys: "^Delete", run: () => win.askDelete(name) },
            { line: true },
            { text: qsTr("Move up"), keys: "^Up", off: place <= 0, run: () => win.shift(name, -1) },
            { text: qsTr("Move down"), keys: "^Down", off: place >= values.collections.length - 1,
                run: () => win.shift(name, 1) }
        ];
    }

    function programLines(): var {
        return [
            { text: qsTr("Start"), keys: "Return", run: () => win.start(programs) },
            { line: true },
            leads(qsTr("Add to collection"), "add"),
            leads(qsTr("Move to category"), "move")
        ];
    }

    function addLines(): var {
        const values = win.values, ids = popup.ids;
        const found = [{ text: "< " + qsTr("Add to collection"), stays: true, run: () => turn("") }, { line: true }];
        for (const one of values.collections) {
            const name = one.name, held = ProgramGroups.holds(values, name, ids);
            found.push({ text: Listing.shown(name), checked: held, run: unlessNew(() => win.keep(name, ids, !held)) });
        }
        if (values.collections.length > 0)
            found.push({ line: true });
        found.push({ text: qsTr("New collection..."), off: values.collections.length >= ProgramGroups.most,
            run: unlessNew(() => win.askNew(ids)) });
        return found;
    }

    function moveLines(): var {
        const hand = ProgramGroups.byHand(win.values), programs = popup.programs;
        const now = programs.map(one => hand.get(one.value) ?? one.category);
        const found = [{ text: "< " + qsTr("Move to category"), stays: true, run: () => turn("") }, { line: true }];
        for (const id of ProgramGroups.categories)
            found.push({ text: ProgramGroups.label(id), checked: now.every(one => one === id),
                run: unlessNew(() => win.categorize(programs, id)) });
        if (programs.some(one => hand.has(one.value)))
            found.push({ line: true }, { text: qsTr("Back to its own"), run: unlessNew(() => win.categorize(programs, "")) });
        return found;
    }

    readonly property var lines: collection !== "" ? collectionLines() : page === "add" ? addLines()
        : page === "move" ? moveLines() : programLines()

    // A second click must not go to the line that has just come under the pointer.
    readonly property Timer settling: Timer { interval: 250 }

    // The menu takes only its lines as children.
    readonly property Instantiator rows: Instantiator {
        model: popup.lines.length

        function collect() {
            popup.items = Array.from({ length: count }, (_, place) => objectAt(place)).filter(item => item);
        }
        onObjectAdded: collect()
        onObjectRemoved: Qt.callLater(collect)

        delegate: MenuLine {
            required property int index
            told: popup.lines[index] ?? null
        }
    }
}
