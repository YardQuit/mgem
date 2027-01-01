// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    Knows when no key and no button has been used for one second, so that nobody who types or clicks at something else
    answers a question that comes up in between. What is held down is in use.
*/
Timer {
    id: still

    /*! Whether that second is over. */
    property bool over: false
    /*! The names of what is held down. */
    property var held: []

    interval: 1000
    onTriggered: over = true

    /*! Begins the second anew, or once nothing is held down any longer. */
    function anew() {
        over = false;
        if (held.length === 0)
            restart();
        else
            stop();
    }

    function press(what: string) {
        held = held.filter(one => one !== what).concat([what]);
        anew();
    }

    function release(what: string) {
        held = held.filter(one => one !== what);
        anew();
    }

    /*!
        Begins anew without what is held down and has a name that begins with \a kind, where nobody would tell that it
        is let go.
    */
    function forget(kind: string) {
        held = held.filter(one => !one.startsWith(kind));
        anew();
    }
}
