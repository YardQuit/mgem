// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Toolkit
import "UserRules.js" as Rules

/*! The accounts of the computer. A change is made at once, after an administrator's password where the service asks for it. */
ListWindow {
    id: win

    /*! Whether something is being done. The program must not end before that is over. */
    readonly property alias busy: accounts.busy
    /*! Why something was not done, or empty. */
    readonly property alias trouble: accounts.trouble

    readonly property string fresh: "+"
    readonly property bool adding: panel.chosen === fresh
    readonly property var chosen: accounts.list.find(one => one.path === panel.chosen) ?? null

    // What is asked now. "rename" is for the full name of an account that is there. A new account has the steps "real", "name", "password", "again", "admin"
    // and "groups", and is made after the last one. A password is typed twice, since it cannot be seen.
    property string step: ""
    // What is known of the new account.
    property var person: ({})
    property string first: ""
    property string note: ""

    function begin(what: string) {
        step = what;
        first = "";
        note = "";
    }

    function type() {
        const text = panel.entry;
        if (step === "rename") {
            const account = chosen;
            begin("");
            accounts.setReal(account, text.trim());
        } else if (step === "password") {
            begin("again");
            first = text;
        } else if (text === first && adding) {
            learn({ password: text }, "admin");
        } else if (text === first) {
            const account = chosen;
            begin("");
            accounts.setPassword(account, text);
        } else {
            begin("password");
            note = qsTr("They were not the same. Type the password again.");
        }
    }

    // Takes an answer about the new account and goes on to the next step.
    function learn(answer: var, next: string) {
        person = Object.assign({}, person, answer);
        begin(next);
    }

    function toggle(group: string) {
        const others = person.groups.filter(one => one !== group);
        const more = others.length === person.groups.length;
        // mgem-service takes no more at once.
        note = more && others.length >= 12 ? qsTr("No more than 12 groups can be chosen.") : "";
        if (note === "")
            person = Object.assign({}, person, { groups: more ? others.concat(group) : others });
    }

    // The new account is forgotten, with its password.
    function forget() {
        begin("");
        person = {};
        panel.chosen = "";
    }

    readonly property string wrong: step === "real" || step === "rename" ? Rules.wrongReal(panel.entry.trim())
        : step === "name" ? Rules.wrongName(panel.entry, accounts.list) : ""

    // Why an account is to have a full name.
    readonly property string unnamed: qsTr("Some login screens, MGEM's among them, list only accounts that have a full name.")

    readonly property var questions: ({
        real: { asked: qsTr("Full name"), words: qsTr("It can be left empty.") + " " + unnamed },
        rename: { asked: qsTr("Full name"),
            words: qsTr("The full name of %1.").arg(Listing.shown(chosen?.name ?? "")) + " " + unnamed },
        name: { asked: qsTr("Username"), words: qsTr("The username, to log in with.") },
        password: { asked: qsTr("New password"),
            words: qsTr("A new password for %1, of 8 letters or more.").arg(Listing.shown(adding ? person.name ?? "" : chosen?.name ?? "")) },
        again: { asked: qsTr("Password once more"), words: qsTr("Type the same password once more.") },
        admin: { asked: "", words: qsTr("Shall %1 be an administrator? That gives power over everything on this computer.").arg(person.name ?? "") },
        groups: { asked: "", words: qsTr("Other groups for %1. Most people need none. A click marks a group.").arg(person.name ?? "") }
    })

    readonly property var steps: {
        const cancel = { id: "stop", name: qsTr("Cancel") };
        const next = off => ({ id: "next", name: qsTr("Next"), primary: true, off: off || accounts.busy });
        switch (step) {
        case "real":
        case "name":
            return [cancel, next(wrong !== "")];
        case "rename":
            return [cancel, { id: "type", name: qsTr("Change"), primary: true,
                off: wrong !== "" || panel.entry.trim() === chosen?.real || accounts.busy }];
        case "password":
            return [cancel, Object.assign(next(!Rules.fits(panel.entry)), { id: "type" })];
        case "again":
            return [cancel, Object.assign(next(!Rules.fits(panel.entry)), { id: "type" }, adding ? {} : { name: qsTr("Change") })];
        case "admin":
            return [cancel, { id: "yes", name: qsTr("Administrator") }, { id: "no", name: qsTr("No administrator"), primary: true }];
        case "groups":
            // Once it is being made there is no way back.
            return [Object.assign({ off: accounts.busy }, cancel), { id: "add", name: qsTr("Make account"), primary: true, off: accounts.busy }];
        }
        return [];
    }

    title: qsTr("Users")

    Accounts {
        id: accounts
        onMade: path => {
            win.forget();
            win.panel.chosen = path;
            win.note = qsTr("The account is made.");
        }
        onRenamed: win.note = qsTr("The full name is changed.")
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
        items: win.step === "groups" ? accounts.groups.map(group => ({ name: group.name, value: group.name,
                detail: group.strong ? qsTr("Like an administrator") : "", marked: win.person.groups.includes(group.name) }))
            : accounts.own === "" ? [] : accounts.list.map(one => ({ name: Listing.shown(Rules.title(one)), value: one.path,
                detail: Rules.detail(one, accounts.own), marked: false }))
        deeds: win.step !== "groups" && accounts.own !== "" && accounts.known
            ? [{ name: qsTr("New account..."), value: win.fresh, marked: false }] : []
        empty: win.step === "groups" ? qsTr("There are no other groups.") : accounts.trouble || qsTr("Reading...")
        wrong: (accounts.trouble || !win.note && panel.entry !== "" && win.wrong || "") !== ""
        words: accounts.trouble || win.note || (panel.entry !== "" && win.wrong) || (win.questions[win.step]?.words
            ?? (win.chosen?.real.trim() === "" ? qsTr("This account has no full name.") + " " + win.unnamed : ""))
        asked: win.questions[win.step]?.asked ?? ""
        secret: win.step === "password" || win.step === "again"
        actions: win.step !== "" ? win.steps
            : win.chosen ? Rules.actions(win.chosen, accounts.list, accounts.own).map(action => Object.assign({ off: accounts.busy }, action)) : []
        onPicked: value => {
            // The list has the keyboard while the question about administrators has only
            // buttons, and Return there is not to begin anew.
            if (accounts.busy || win.step === "admin")
                return;
            if (win.step === "groups") {
                win.toggle(value);
                return;
            }
            win.forget();
            accounts.trouble = "";
            panel.chosen = value;
            if (win.adding) {
                win.person = { groups: [] };
                win.begin("real");
            }
        }
        onActed: id => {
            win.note = "";
            accounts.trouble = "";
            if (id === "next" && win.step === "real") {
                win.learn({ real: panel.entry.trim() }, "name");
                panel.entry = Rules.nameFor(win.person.real, accounts.list);
            } else if (id === "next")
                win.learn({ name: panel.entry }, "password");
            else if (id === "yes" || id === "no")
                win.learn({ admin: id === "yes" }, "groups");
            else if (id === "add")
                accounts.add(win.person);
            else if (id === "stop" && win.adding)
                win.forget();
            else if (id === "rename") {
                win.begin("rename");
                panel.entry = win.chosen.real;
            } else if (id === "password" || id === "stop")
                win.begin(id === "stop" ? "" : "password");
            else if (id === "type")
                win.type();
            else
                sure.ask(id);
        }
    }
}
