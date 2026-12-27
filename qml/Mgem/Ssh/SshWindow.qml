// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.System
import Mgem.Toolkit
import "KeyRules.js" as Rules

/*! Logging in to this computer from others by SSH, and the keys that may. A change is made at once. */
ListWindow {
    id: win

    readonly property string fresh: "+"
    readonly property bool adding: panel.chosen === fresh
    readonly property var chosen: keys.found.keys.find(one => one.key === panel.chosen) ?? null

    function nameOf(one: var): string {
        return Listing.shown(one.name) || qsTr("Without a name");
    }

    title: qsTr("SSH")

    Service { id: daemon; name: "ssh"; units: ["sshd.service", "sshd.socket"] }
    LoginKeys {
        id: keys
        // The new one is there now.
        onFoundChanged: {
            if (!win.adding || trouble !== "")
                return;
            win.panel.chosen = "";
            win.panel.endSearch();
        }
    }

    Question {
        id: removing
        property var key: null
        title: qsTr("SSH")
        text: key ? qsTr("Remove the key \"%1\"? Whoever has it cannot log in with it any more.").arg(win.nameOf(key)) : ""
        answer: qsTr("Remove")
        onAnswered: keys.remove(key.key)
    }

    panel {
        label: qsTr("Remote login")
        searchable: true
        on: daemon.on
        switchable: daemon.known && daemon.present && !daemon.busy
        lines: [daemon.known && !daemon.present ? qsTr("openssh-server is not installed.") : "", daemon.note,
            keys.found.odd > 0 ? qsTr("Lines that cannot be read: %1").arg(keys.found.odd) : "",
            keys.found.more ? qsTr("Keys in authorized_keys2 may log in too.") : ""]
            .filter(text => text !== "").map(text => ({ name: "", detail: text }))
        items: !keys.known ? [] : keys.found.keys.map(one => ({ name: win.nameOf(one), value: one.key, detail: Rules.detail(one),
                words: one.print + " " + Listing.shown(one.options), marked: false }))
            .concat({ name: qsTr("Add a key..."), value: win.fresh, marked: false })
        empty: (keys.trouble || qsTr("Reading..."))
        words: daemon.trouble || keys.trouble
            || (win.adding ? qsTr("Paste the line of the other computer's file that ends with .pub.")
                : win.chosen ? [win.chosen.print, Listing.shown(win.chosen.options)].join("\n").trim()
                : daemon.on ? qsTr("Every account of this computer can be logged in to. Yours opens to these keys, and to your password where that is allowed.")
                : qsTr("The keys are used only while remote login is on."))
        asked: win.adding ? qsTr("Key") : ""
        actions: win.adding ? [{ id: "add", name: qsTr("Add"), primary: true, off: keys.busy || !Rules.looksRight(panel.entry) }]
            : win.chosen ? [{ id: "remove", name: qsTr("Remove..."), off: keys.busy }] : []
        onSwitched: on => {
            if (on !== daemon.on || daemon.note !== "")
                daemon.set(on);
        }
        onPicked: value => {
            keys.trouble = "";
            panel.chosen = value;
        }
        onActed: id => {
            if (id === "add") {
                keys.add(panel.entry);
            } else {
                removing.key = win.chosen;
                removing.visible = true;
            }
        }
    }
}
