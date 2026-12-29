// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtCore
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit
import "BackgroundRules.js" as Rules

/*!
    The programs that run in the background, for the menu bar. What they say of themselves is read by a helper in a
    process of its own, and their pictures in a sandbox.
*/
Scope {
    id: root

    /*! The settings, as Look.settings returns them. */
    required property var values

    /*!
        The programs, each as BackgroundRules.programs returns it, with its \c place as in the settings and its \c sign,
        as OneColour shows it. The name is that of its .desktop file where it has one.
    */
    readonly property var programs: (service.item?.found ?? []).map(program => {
        const entry = entryOf(program.program) ?? (Rules.runsOthers(program.program) ? entryOf(program.id) : null);
        return Object.assign({}, program, { name: Rules.text(entry?.name, Rules.longestName) || program.name,
            place: Look.placeOf(values, program.key), sign: signOf(program) });
    })
    /*! The menu that was asked for last, as BackgroundRules.menu returns it, or null until it is there. */
    readonly property var menu: service.item?.menu ?? null

    /*! The program with this \a number was to be activated and has only its menu. */
    signal menuWanted(number: int)

    // Without it no program finds a place for its icon. After three crashes in a row it is left out, as applets are.
    readonly property bool on: !Look.hides(values, "background") && Quickshell.env("MGEM_SHELL_PLAIN") !== "1"
    readonly property string folder: Listing.pathOf(
        StandardPaths.writableLocation(StandardPaths.GenericCacheLocation).toString()) + "/mgem/background"
    // The .desktop files that were found, by the name of a program. They are read after the start, and
    // again when one is new.
    readonly property var entries: DesktopEntries.applications.values.length > 0 ? new Map() : null

    /*! Asks a program for something, by what background.py knows, with \a more that this needs. */
    function ask(what: string, more: var) {
        service.item?.ask(what, more);
    }

    function entryOf(name: string): var {
        return !entries || name === "" ? null
            : Rules.remembered(entries, name, () => DesktopEntries.heuristicLookup(name));
    }

    function signOf(program: var): var {
        const drawing = Rules.drawingFor(program.program, Drawings);
        const shown = drawing === "" && program.picture !== "" && !Rules.isOurs(program.icon, Drawings);
        return { drawing: drawing, picture: shown ? Listing.uriOf(folder + "/" + program.picture) : "" };
    }

    onProgramsChanged: if (entries) seen.add(programs)

    SeenPrograms { id: seen }

    LazyLoader { id: service; active: root.on; ProgramItems { folder: root.folder } }

    Connections {
        target: service.item
        function onMenuWanted(number: int) { root.menuWanted(number); }
    }
}
