// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io
import Mgem.Files
import Mgem.System
import Mgem.Toolkit
import "KeyRules.js" as Rules
import "LoginRules.js" as LoginRules

/*! Logging in to this computer from others by SSH: whether, who, with what, and the keys that may. A change is made at once. */
ListWindow {
    id: win

    readonly property string fresh: "+"
    readonly property bool adding: panel.chosen === fresh
    readonly property var chosen: keys.found.keys.find(one => one.key === panel.chosen) ?? null

    /*! Who may log in and with what, as LoginRules.read returns it. */
    property var rules: LoginRules.read("")
    /*! The one of the rules that is chosen: "root", "passwords" or empty. */
    readonly property string rule: panel.chosen === "/root" ? "root" : panel.chosen === "/passwords" ? "passwords" : ""
    readonly property bool shutOut: keys.known && keys.found.keys.length === 0

    function ruleItems(): var {
        const usual = qsTr("As the system is set");
        return [{ name: qsTr("Root"), value: "/root", marked: false,
                detail: rules.root === null ? usual : rules.root ? qsTr("With a key only") : qsTr("Refused") },
            { name: qsTr("Passwords"), value: "/passwords", marked: false,
                detail: rules.passwords === null ? usual : rules.passwords ? qsTr("Taken, and keys") : qsTr("Refused, keys only") }];
    }

    function ruleWords(): string {
        if (rule === "root")
            return qsTr("Root can do everything here. It is never let in with a password.");
        return shutOut ? qsTr("Add a key first. Without one, keys only would shut your account to SSH.")
            : qsTr("With keys only, no password can be guessed. Accounts without a key are then closed to SSH.");
    }

    function ruleActions(): var {
        const still = !daemon.known || !daemon.present || daemon.busy;
        if (rule === "root")
            return [{ id: "root-on", name: qsTr("With a key"), off: still || rules.root === true },
                { id: "root-off", name: qsTr("Refuse"), primary: true, off: still || rules.root === false }];
        return [{ id: "passwords-on", name: qsTr("Passwords too"), off: still || rules.passwords === true },
            { id: "passwords-off", name: qsTr("Keys only"), primary: true, off: still || !keys.known || shutOut || rules.passwords === false }];
    }

    function nameOf(one: var): string {
        return Listing.shown(one.name) || qsTr("Without a name");
    }

    title: qsTr("SSH")

    Service { id: daemon; name: "ssh"; units: ["sshd.service", "sshd.socket"]; onLooked: choices.reload() }
    FileView {
        id: choices
        path: "/etc/mgem/ssh"
        printErrors: false
        onLoaded: win.rules = LoginRules.read(text())
        onLoadFailed: win.rules = LoginRules.read("")
    }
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
        text: key ? qsTr("Remove the key \"%1\"? Whoever has it cannot log in with it any more.").arg(win.nameOf(key))
            + (keys.found.keys.length === 1 && win.rules.passwords === false
                ? " " + qsTr("It is the last one, and passwords are refused: your account cannot be logged in to by SSH then.") : "") : ""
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
        items: !keys.known ? [] : win.ruleItems().concat(keys.found.keys.map(one => ({ name: win.nameOf(one), value: one.key, detail: Rules.detail(one),
                words: one.print + " " + Listing.shown(one.options), marked: false })))
        deeds: keys.known ? [{ name: qsTr("Add a key..."), value: win.fresh, marked: false }] : []
        empty: (keys.trouble || qsTr("Reading..."))
        wrong: (daemon.trouble || keys.trouble) !== ""
        words: daemon.trouble || keys.trouble
            || (win.adding ? qsTr("Paste the line of the other computer's file that ends with .pub.")
                : win.rule !== "" ? win.ruleWords()
                : win.chosen ? [win.chosen.print, Listing.shown(win.chosen.options)].join("\n").trim()
                : daemon.on ? qsTr("Accounts of this computer can be logged in to. Yours opens to these keys, and to your password where that is allowed.")
                : qsTr("The keys are used only while remote login is on."))
        asked: win.adding ? qsTr("Key") : ""
        actions: win.adding ? [{ id: "add", name: qsTr("Add"), primary: true, off: keys.busy || !Rules.looksRight(panel.entry) }]
            : win.rule !== "" ? win.ruleActions()
            : win.chosen ? [{ id: "remove", name: qsTr("Remove..."), off: keys.busy }] : []
        onSwitched: on => {
            if (on !== daemon.on || daemon.note !== "")
                daemon.set(on);
        }
        onPicked: value => {
            keys.trouble = "";
            daemon.trouble = "";
            panel.chosen = value;
        }
        onActed: id => {
            if (id === "add") {
                keys.add(panel.entry);
            } else if (win.rule !== "") {
                daemon.setPart(win.rule, id.endsWith("-on"));
            } else {
                removing.key = win.chosen;
                removing.visible = true;
            }
        }
    }
}
