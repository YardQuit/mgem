// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! Takes lines that are drawn by hand, with the mouse, a pen or a finger. It does not show them. */
MouseArea {
    id: area

    /*! How many places there can still be in lines. */
    property int most: 20000
    /*! The line that is being drawn, a list of places [x, y], or an empty one. */
    property var line: []

    /*! A \a line is done. It has at least two places. */
    signal drawn(line: var)

    function add(x: real, y: real) {
        const place = [Math.max(0, Math.min(width, x)), Math.max(0, Math.min(height, y))], last = line[line.length - 1];
        // A hand that rests adds nothing.
        if (line.length < most && !(last && Math.abs(last[0] - place[0]) + Math.abs(last[1] - place[1]) < 1))
            line = line.concat([place]);
    }

    cursorShape: Qt.CrossCursor
    preventStealing: true
    onPressed: event => {
        line = [];
        // One place alone would be no line.
        if (most > 1)
            add(event.x, event.y);
    }
    onPositionChanged: event => { if (line.length) add(event.x, event.y); }
    onReleased: event => {
        // A point is a short line, or nothing would be seen of it.
        if (line.length === 1)
            add(event.x > 2 ? event.x - 1.5 : event.x + 1.5, event.y);
        const done = line;
        line = [];
        if (done.length > 1)
            drawn(done);
    }
    onCanceled: line = []
}
