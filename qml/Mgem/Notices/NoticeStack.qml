// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import "NoticeRules.js" as Rules

/*! Which notices are on the screen, and for how long. NoticeCards shows them. */
QtObject {
    id: stack

    /*!
        Those on the screen, the newest first, each with its \c notice, the seconds it has \c left, 0 for as long as it
        takes, and whether it is \c passing, which is one that is kept nowhere else.
    */
    property var entries: []
    /*! Whether the pointer is on them. Their time stands still then, and new ones wait, so that nothing moves. */
    property bool touched: false
    /*! Whether they are hidden for now. Their time stands still. */
    property bool hidden: false
    /*! Whether the screen is locked. Only critical ones are still there after that. */
    property bool locked: false

    // Those that wait for the pointer to leave, the oldest first.
    property var waiting: []

    /*! The time of a \a notice that is kept nowhere else is over. */
    signal over(notice: var)

    /*! Takes what NoticeKeeper has \c shown. */
    function take(notice: var, comes: bool, passing: bool) {
        const entry = { notice: notice, left: notice.wait, passing: passing };
        const change = list => list.map(one => one.notice.id !== notice.id ? one
            : comes ? entry : Object.assign({}, one, { notice: notice }));
        if (entries.some(one => one.notice.id === notice.id))
            entries = change(entries);
        else if (waiting.some(one => one.notice.id === notice.id))
            waiting = change(waiting);
        else if (comes && locked && !notice.critical)
            end([entry]);
        else if (comes && touched)
            waiting = keep(waiting, Rules.placed(waiting.slice().reverse(), entry)).reverse();
        else if (comes)
            entries = keep(entries, Rules.placed(entries, entry));
    }

    /*! Takes the one with this \a id away. */
    function drop(id: real) {
        entries = entries.filter(one => one.notice.id !== id);
        waiting = waiting.filter(one => one.notice.id !== id);
    }

    /*! Lets \a seconds pass for the first \a count of them, which are those that there is room for. */
    function pass(seconds: real, count: int) {
        const ended = entries.filter((one, place) => place < count && one.left > 0 && one.left <= seconds);
        entries = entries
            .map((one, place) => place < count && one.left > 0 && !ended.includes(one)
                ? Object.assign({}, one, { left: one.left - seconds }) : one)
            .filter(one => !ended.includes(one));
        end(ended);
    }

    // Returns the list \a after, and ends those that were in the one \a before only.
    function keep(before: var, after: var): var {
        end(before.filter(one => !after.includes(one)));
        return after;
    }

    function end(ended: var) {
        for (const one of ended)
            if (one.passing)
                over(one.notice);
    }

    function come() {
        const list = waiting;
        waiting = [];
        for (const one of list)
            entries = keep(entries, Rules.placed(entries, one));
    }

    onTouchedChanged: if (!touched) come()
    onLockedChanged: {
        if (!locked)
            return;
        const critical = one => one.notice.critical;
        waiting = keep(waiting, waiting.filter(critical));
        entries = keep(entries, entries.filter(critical));
    }
}
