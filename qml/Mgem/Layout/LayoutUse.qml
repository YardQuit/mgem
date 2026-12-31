// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Settings

/*!
    Puts saved layouts to use on workspaces. On one without windows it also starts the programs of the layout, and
    hyprland/places.lua sees that each comes to its place.
*/
Scope {
    id: putting

    required property Settings settings
    required property StripWidths strips
    required property Modes modes
    required property ProgramList programs
    /*! Whether a workspace with windows that is not in Strip gets a layout too, for when it is. */
    property bool ahead: false

    /*!
        What came of \l use: why it was not done, or not all of it, or an empty text. \a started says whether programs
        were started, and \a missing names those that are not installed.
    */
    signal done(problem: string, started: bool, missing: var)

    // What is being asked for while Hyprland looks at the workspace, or null.
    property var asked: null
    /*! Whether a layout is still being put to use, for up to five seconds. */
    readonly property bool busy: asked !== null

    /*!
        Has a workspace, by its name, use the layout with this name, or none with an empty one. The answer is \l done.
        While this is \l busy nothing is done.
    */
    function use(name: string, workspace: string) {
        const layout = StripLayouts.named(settings.values, name);
        if (busy)
            return;
        if (layout && modes.running && StripLayouts.starts(layout)) {
            asked = { layout: layout, workspace: workspace,
                key: Date.now().toString(36) + Math.random().toString(36).slice(2) };
            ready();
        } else {
            done(put(name, workspace), false, []);
        }
    }

    function put(name: string, workspace: string): string {
        return ahead || modes.of(workspace) === "strip" ? strips.use(name, workspace)
            : qsTr("Layouts are for a workspace in Strip.");
    }

    // The programs of the layout that is asked for, each with its place, its id and what is known of it, or null.
    function wanted(): var {
        return StripLayouts.programsOf(asked.layout).map((id, place) => ({ id: id, key: `${asked.key}-${place}`,
            known: id === "" ? null : programs.known(id) }));
    }

    function ready() {
        if (asked && programs.loaded)
            strips.ready(asked.workspace, asked.layout,
                wanted().map(one => one.known && { key: one.key, classes: programs.classesOf(one.id) }));
    }

    // The list of programs may never be read, nor Hyprland answer.
    function giveUp() {
        asked = null;
        done(qsTr("The layout could not be put to use, as Hyprland or the list of programs does not answer."),
            false, []);
    }

    Timer {
        interval: 5000
        running: putting.busy
        onTriggered: putting.giveUp()
    }

    Connections {
        target: putting.programs
        function onLoadedChanged() {
            putting.ready();
        }
    }

    Connections {
        target: putting.strips
        function onReadied(workspace: string, free: string) {
            if (!putting.asked)
                return;
            if (free !== "true" && free !== "false") {
                putting.giveUp();
                return;
            }
            const { layout } = putting.asked, all = putting.wanted();
            putting.asked = null;
            if (free === "false") {
                putting.done(putting.put(layout.name, workspace), false, []);
                return;
            }
            const problem = putting.strips.use(layout.name, workspace);
            for (const one of all.filter(one => one.known))
                putting.programs.start(one.id, [], { MGEM_PLACE: one.key });
            const missing = all.filter(one => one.id !== "" && !one.known).map(one => one.id);
            putting.done(problem, true, [...new Set(missing)]);
        }
    }

    /*! Returns a sentence about programs that are not installed, by their ids. */
    function missingWords(missing: var): string {
        const words = missing.length === 1 ? qsTr("%1 is not installed, so its place stays free.")
            : qsTr("%1 are not installed, so their places stay free.");
        return words.arg(missing.map(id => Listing.shown(id)).join(", "));
    }
}
