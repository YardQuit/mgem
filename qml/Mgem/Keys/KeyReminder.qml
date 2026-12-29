// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Region
import Mgem.Toolkit
import "KeyRules.js" as Rules

/*!
    Tells of the person's own keys that end soon, in a small window, at most once a day for each. It looks some time
    after it is made and then once a day.
*/
Scope {
    id: reminder

    /*! Whether it is to tell of anything. While it is not, it does not look either. */
    property bool on: true

    // Seconds. A test has shorter ones.
    readonly property real minute: Number(Quickshell.env("MGEM_MINUTE")) || 60
    // The day of the last look.
    property string looked

    // Looks for keys that are to be told of, unless that was done today.
    function look() {
        const now = new Date(), today = Qt.formatDate(now, "yyyy-MM-dd");
        if (!on || looked === today || keeper.busy)
            return;
        looked = today;
        keeper.ask({ do: "list" }, answer => {
            // It is not needed again before tomorrow.
            keeper.stop();
            if (answer.problem || !reminder.on)
                return;
            const seconds = now.getTime() / 1000, told = Rules.toldOn(today, record.text());
            const keys = Rules.due(answer.keys, seconds, told);
            if (keys.length === 0)
                return;
            record.setText(Rules.remembered(today, told.concat(keys.map(key => key.id))));
            message.text = Rules.reminder(keys, seconds, time => Format.day(new Date(time * 1000), "d MMM yyyy"));
            message.visible = true;
        });
    }

    onOnChanged: if (!on) message.visible = false

    // Not at once, since a session has enough to do when it starts.
    Timer { interval: reminder.minute * 500; running: true; onTriggered: reminder.look() }
    // The time that a computer sleeps does not count for a timer, so it is not set for a whole day.
    Timer { interval: reminder.minute * 60000; running: true; repeat: true; onTriggered: reminder.look() }

    Keeper { id: keeper; script: "gpg.py" }

    FileView {
        id: record
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/mgem/keys.json"
        blockAllReads: true
        blockWrites: true
        printErrors: false
    }

    Question {
        id: message
        title: qsTr("Keys")
        cancellable: false
        other: qsTr("Later")
        answer: qsTr("Open Keys")
        onAnswered: Quickshell.execDetached(["mgem-keys"])
    }
}
