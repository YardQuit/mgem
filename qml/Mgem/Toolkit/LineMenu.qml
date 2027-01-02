// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "LineRules.js" as LineRules

/*!
    A menu whose lines are worked out as it is shown, such as one in which a menu takes the place of another. Each
    of \l lines is what MenuLine is told.

    A menu whose lines come and go by themselves gives them as \l told in the place of \l lines: each then says what it
    \c does, which \l chosen passes on. A second click does not go to a line that has just come under the pointer:
    for a moment after lines have moved no line is taken, and after one does something else that one is not.
*/
MenuPopup {
    id: popup

    /*! What the menu says now. */
    property var lines: told.map(line => Object.assign(
        { run: () => popup.choose(line), ask: () => popup.choose(line), takes: () => popup.takes(line) }, line))
    /*! The lines of a menu that says what each \c does, and has no \c run of its own. */
    property var told: []
    /*! What makes a line: a MenuLine with an \c index, for a menu whose lines have more to them. */
    property Component row: Component {
        MenuLine {
            required property int index
            told: popup.lines[index] ?? null
        }
    }
    /*! Whether other lines have only just come, so that a second click must not go to one of them. */
    readonly property bool settling: pause.running

    /*! A line of \l told was chosen: \a does is what it has as such. */
    signal chosen(var does)

    // Which lines there are, in their order.
    readonly property string order: JSON.stringify(told.map(line => line.tag ?? ""))
    onOrderChanged: if (visible) pause.restart()

    // What each line does, by its tag, and when that last became something else.
    property var does: ({})
    property var turned: ({})
    // The time of day can be set back, and would then hold a line for as long.
    readonly property ElapsedTimer clock: ElapsedTimer {}
    onToldChanged: {
        const now = {};
        for (const line of told.filter(one => one.tag)) {
            now[line.tag] = LineRules.steps([line]);
            if (does[line.tag] !== undefined && does[line.tag] !== now[line.tag])
                turned[line.tag] = clock.elapsedMs();
        }
        does = now;
    }

    // Whether a line can be chosen now.
    function takes(line: var): bool {
        return !settling && !(clock.elapsedMs() - turned[line.tag] < pause.interval);
    }

    function choose(line: var) {
        if (line.does && takes(line))
            chosen(line.does);
    }

    /*! Says that other lines have come under the pointer. None of them is highlighted yet. */
    function settle() {
        // As many lines as before are the same items, which keep the highlight.
        reset();
        pause.restart();
    }

    /*! The lines that begin a menu that has taken the place of another: one that leads back, by \a run. */
    function back(text: string, run: var): var {
        return [{ text: "< " + text, back: true, stays: true, run: run }, { line: true }];
    }

    readonly property Timer pause: Timer { interval: 250 }

    // The menu takes only its lines as children.
    readonly property Instantiator rows: Instantiator {
        model: popup.lines.length
        delegate: popup.row

        function collect() {
            popup.items = Array.from({ length: count }, (_, place) => objectAt(place)).filter(item => item);
        }
        onObjectAdded: collect()
        onObjectRemoved: Qt.callLater(collect)
    }
}
