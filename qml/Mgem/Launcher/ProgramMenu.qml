// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit

/*!
    The menu of the chosen programs, or of a collection. That of the programs has two that take its place: the
    collections and the categories.
*/
LineMenu {
    id: popup

    /*! The settings' values, for the collections and the programs that were moved. */
    required property var values
    /*! The programs of each group, as ProgramGroups.groups has them. */
    required property var groups
    /*! The collection that the programs are shown in, or empty. */
    property string shown

    /*! These programs are to be started. */
    signal startWanted(programs: var)
    /*! The programs of these ids are to be in a collection, or no longer with \a inside false. */
    signal keepWanted(name: string, ids: var, inside: bool)
    /*! These programs are to be in a category, or in their own with an empty text. */
    signal categoryWanted(programs: var, category: string)
    /*! A new collection is wanted, with the programs of these ids. */
    signal newWanted(ids: var)
    /*! A collection is to be renamed, or deleted. */
    signal renameWanted(name: string)
    signal deleteWanted(name: string)
    /*! A collection is to go one place up, with \a by -1, or down, with 1. */
    signal shiftWanted(name: string, by: int)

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
        settle();
    }

    // What a line does, unless it has only just come under the pointer.
    function unlessNew(run: var): var {
        return () => {
            if (!settling)
                run();
        };
    }

    // A line that shows another menu in place of this one.
    function leads(text: string, next: string): var {
        return { text: text, more: true, stays: true, run: () => turn(next), ask: () => turn(next) };
    }

    function collectionLines(): var {
        const name = collection, place = values.collections.findIndex(one => one.name === name);
        return [
            { text: qsTr("Start all"), off: !groups.collection.get(name)?.length,
                run: () => startWanted(groups.collection.get(name) ?? []) },
            { line: true },
            { text: qsTr("Rename..."), keys: "F2", run: () => renameWanted(name) },
            { text: qsTr("Delete..."), keys: "^Delete", run: () => deleteWanted(name) },
            { line: true },
            { text: qsTr("Move up"), keys: "^Up", off: place <= 0, run: () => shiftWanted(name, -1) },
            { text: qsTr("Move down"), keys: "^Down", off: place >= values.collections.length - 1,
                run: () => shiftWanted(name, 1) }
        ];
    }

    function programLines(): var {
        const chosen = programs, ids = popup.ids, name = shown;
        return [
            { text: qsTr("Start"), keys: "Return", run: () => startWanted(chosen) },
            { line: true },
            leads(qsTr("Add to collection"), "add"),
            leads(qsTr("Move to category"), "move"),
            ...(name === "" ? [] : [{ line: true }, { text: qsTr("Remove from \"%1\"").arg(Listing.shown(name)), keys: "Del",
                run: () => keepWanted(name, ids, false) }])
        ];
    }

    function addLines(): var {
        const ids = popup.ids, found = back(qsTr("Add to collection"), () => turn(""));
        for (const one of values.collections) {
            const name = one.name, held = ProgramGroups.holds(values, name, ids);
            found.push({ text: Listing.shown(name), checked: held, run: unlessNew(() => keepWanted(name, ids, !held)) });
        }
        if (values.collections.length > 0)
            found.push({ line: true });
        found.push({ text: qsTr("New collection..."), off: values.collections.length >= ProgramGroups.most,
            run: unlessNew(() => newWanted(ids)) });
        return found;
    }

    function moveLines(): var {
        const hand = ProgramGroups.byHand(values), chosen = programs;
        const now = chosen.map(one => hand.get(one.value) ?? one.category);
        const found = back(qsTr("Move to category"), () => turn(""));
        for (const id of ProgramGroups.categories)
            found.push({ text: ProgramGroups.label(id), checked: now.every(one => one === id),
                run: unlessNew(() => categoryWanted(chosen, id)) });
        if (chosen.some(one => hand.has(one.value)))
            found.push({ line: true }, { text: qsTr("Back to its own"), run: unlessNew(() => categoryWanted(chosen, "")) });
        return found;
    }

    lines: collection !== "" ? collectionLines() : page === "add" ? addLines() : page === "move" ? moveLines()
        : programLines()
}
