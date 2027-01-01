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
        were started, and \a missing those that are not installed, for \l missingWords.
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
        // A stack without programs begins with a window that opens, which a workspace has to be readied for too.
        if (layout && modes.running && (StripLayouts.starts(layout)
                || StripLayouts.stacks(layout) && modes.of(workspace) === "strip")) {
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

    // The programs of the layout that is asked for, each with its \c window, its id, its key and what is known of it,
    // or null. Those of a stack follow each other.
    function wanted(): var {
        return [].concat(...StripLayouts.windowsOf(asked.layout).map((one, window) =>
            (one.stack?.programs ?? [one.program]).filter(id => id !== "").map((id, order) => ({ window: window, id: id,
                key: `${asked.key}-${window}-${order}`, known: programs.known(id) }))));
    }

    function ready() {
        if (!asked || !programs.loaded)
            return;
        const all = wanted().map(one => ({ window: one.window,
            entry: one.known && { key: one.key, classes: programs.classesOf(one.id) } }));
        strips.ready(asked.workspace, asked.layout, StripLayouts.windowsOf(asked.layout).map((one, window) => {
            const own = all.filter(other => other.window === window).map(other => other.entry);
            return one.stack ? { programs: own, front: one.stack.front } : own[0] ?? null;
        }));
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
            putting.done(problem, true, all.filter(one => !one.known).map(one => ({ id: one.id,
                free: !all.some(other => other.window === one.window && other.known) })));
        }
    }

    /*! Returns a sentence about the programs that are not installed, as \l done has told them. */
    function missingWords(missing: var): string {
        const ids = [...new Set(missing.map(one => one.id))];
        // In a stack the others are there.
        const words = !missing.every(one => one.free)
            ? ids.length === 1 ? qsTr("%1 is not installed.") : qsTr("%1 are not installed.")
            : ids.length === 1 ? qsTr("%1 is not installed, so its place stays free.")
            : qsTr("%1 are not installed, so their places stay free.");
        return words.arg(ids.map(id => Listing.shown(id)).join(", "));
    }
}
