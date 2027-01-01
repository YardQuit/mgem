// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import "LineRules.js" as LineRules

/*!
    A menu whose lines are worked out as it is shown, such as one in which a menu takes the place of another. Each
    of \l lines is what MenuLine is told.

    A menu whose lines come and go by themselves gives them as \l told in the place of \l lines: each then says what it
    \c does, which \l chosen passes on. A second click does not go to a line that has just come under the pointer.
*/
MenuPopup {
    id: popup

    /*! What the menu says now. */
    property var lines: told.map(line => Object.assign(
        { run: () => popup.choose(line.does), ask: () => popup.choose(line.does) }, line))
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

    // Which lines there are, and what each does.
    readonly property string steps: LineRules.steps(told)
    onStepsChanged: if (visible) pause.restart()

    function choose(does: var) {
        if (does && !settling)
            chosen(does);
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
