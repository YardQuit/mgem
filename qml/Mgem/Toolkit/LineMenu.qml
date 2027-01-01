// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

/*!
    A menu whose lines are worked out as it is shown, such as one in which a menu takes the place of another. Each
    of \l lines is what MenuLine is told.
*/
MenuPopup {
    id: popup

    /*! What the menu says now. */
    property var lines: []
    /*! What makes a line: a MenuLine with an \c index, for a menu whose lines have more to them. */
    property Component row: Component {
        MenuLine {
            required property int index
            told: popup.lines[index] ?? null
        }
    }
    /*! Whether other lines have only just come, so that a second click must not go to one of them. */
    readonly property bool settling: pause.running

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
