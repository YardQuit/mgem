// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Toolkit
import "UserRules.js" as Rules

/*! The accounts of the computer. A change is made at once, after an administrator's password. */
ListWindow {
    id: win

    readonly property string fresh: "+"
    readonly property bool adding: panel.chosen === fresh
    readonly property var chosen: accounts.list.find(one => one.path === panel.chosen) ?? null

    // A password is typed twice, since it cannot be seen.
    property string step: ""
    property string first: ""
    property string note: ""

    function begin(what: string) {
        step = what;
        first = "";
        note = "";
    }

    function type() {
        const text = panel.entry;
        if (step === "password") {
            begin("again");
            first = text;
        } else if (text === first) {
            const account = chosen;
            begin("");
            accounts.setPassword(account, text);
        } else {
            begin("password");
            note = qsTr("They were not the same. Type the password again.");
        }
    }

    title: qsTr("Users")

    Accounts {
        id: accounts
        onMade: path => {
            win.panel.chosen = path;
            win.begin("password");
            win.note = qsTr("The account is made. Type a password for it.");
        }
        onPasswordSet: win.note = qsTr("The password is changed.")
    }

    Question {
        id: sure
        property string what
        property var account: null
        function ask(id: string) {
            what = id;
            account = win.chosen;
            visible = true;
        }
        title: qsTr("Users")
        text: !account ? "" : what === "remove"
            ? qsTr("Remove the account %1? The files in %2 stay, and an account that is made later may come to own them.").arg(Listing.shown(account.name)).arg(Listing.shown(account.home))
            : what === "standard" ? qsTr("Shall %1 be no administrator any more?").arg(Listing.shown(account.name))
            : qsTr("An administrator can change everything on this computer and read every file. Make %1 one?").arg(Listing.shown(account.name))
        answer: what === "remove" ? qsTr("Remove") : what === "standard" ? qsTr("Change") : qsTr("Make administrator")
        onAnswered: what === "remove" ? accounts.remove(account) : accounts.setAdmin(account, what === "admin")
    }

    panel {
        items: accounts.own === "" ? [] : accounts.list.map(one => ({ name: Listing.shown(one.real ? one.real + " (" + one.name + ")" : one.name), value: one.path,
            detail: Rules.detail(one, accounts.own), marked: false })).concat((accounts.known && accounts.own !== "") ? { name: qsTr("New account..."), value: win.fresh, marked: false } : [])
        empty: accounts.trouble || qsTr("Reading...")
        words: accounts.trouble || win.note || (win.step === "again" ? qsTr("Type the same password once more.")
            : win.step === "password" ? qsTr("A new password for %1, of 8 letters or more.").arg(Listing.shown(win.chosen?.name ?? ""))
            : win.adding ? qsTr("The name to log in with.") : "")
        asked: win.adding ? qsTr("Name") : win.step === "again" ? qsTr("Password once more") : win.step === "password" ? qsTr("New password") : ""
        secret: !win.adding
        actions: win.adding ? [{ id: "add", name: qsTr("Add"), primary: true, off: accounts.busy || Rules.wrongName(panel.entry, accounts.list) !== "" }]
            : win.step !== "" ? [{ id: "stop", name: qsTr("Cancel") },
                { id: "type", name: win.step === "again" ? qsTr("Change") : qsTr("Next"), primary: true, off: accounts.busy || !Rules.fits(panel.entry) }]
            : win.chosen ? Rules.actions(win.chosen, accounts.list, accounts.own).map(action => Object.assign({ off: accounts.busy }, action)) : []
        onPicked: value => {
            win.begin("");
            accounts.trouble = "";
            panel.chosen = value;
        }
        onActed: id => {
            win.note = "";
            if (id === "add")
                accounts.add(panel.entry);
            else if (id === "password" || id === "stop")
                win.begin(id === "stop" ? "" : "password");
            else if (id === "type")
                win.type();
            else
                sure.ask(id);
        }
    }
}
