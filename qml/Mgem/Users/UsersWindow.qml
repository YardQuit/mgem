// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Choosing
import Mgem.Files
import Mgem.Toolkit
import "UserFacts.js" as Facts
import "Square.js" as Square
import "UserRules.js" as Rules

/*!
    The accounts of the computer, and a page for each with what is known of it. A change is made at once, after an
    administrator's password where that is needed.
*/
ListWindow {
    id: win

    /*! Whether something is being done. The program must not end before that is over. */
    readonly property bool busy: accounts.busy || own.busy
    /*! Why something was not done, or empty. */
    readonly property alias trouble: accounts.trouble

    readonly property string fresh: "+"
    // The account that the page is about, or the lit one of the list.
    property string subject
    readonly property var chosen: accounts.list.find(one => one.path === subject) ?? null
    // Others are looked at by everyone, but made, removed and given a password from the list by administrators.
    readonly property bool administers: accounts.list.some(one => one.name === accounts.own && one.admin)

    // Whether the page of the chosen account is shown, and not the list.
    property bool open: false
    readonly property var facts: open && chosen ? Facts.facts(chosen, accounts, Listing.dateText) : []
    readonly property var fact: facts.find(one => one.value === panel.chosen) ?? null

    // What is asked now. "rename" is for the full name of an account that is there, and "shell" for one of those in
    // /etc/shells, from a list. "groups" is for the groups of one that is there too. A new account has the steps "real",
    // "name", "password", "again", "admin" and "groups", and is made after the last one. A password is typed twice, since
    // it cannot be seen. One's own is changed with "present" before those two, and then "own" follows what is typed.
    // "picture" is to choose one of the pictures that an account can have, and "cut" for the square of a file.
    property string step: ""
    readonly property bool mine: chosen !== null && chosen.name === accounts.own && !adding
    // What is known of the new account, or null when none is being made.
    property var person: null
    readonly property bool adding: person !== null
    // Whether the list is of what can be chosen for the account.
    readonly property bool choosing: step === "groups" || step === "shell"
    property string first: ""
    // The groups that are marked, and those that the account was in when they were shown.
    property var marks: []
    property var before: []
    // Those that the list shows, as others can come meanwhile.
    property var shownGroups: []
    // The picture that is lit, as FaceTiles has it, and the square that is cut out of the file at a URI.
    property string tile
    property string file
    property var square: null
    property string note: ""

    function begin(what: string) {
        step = what;
        first = "";
        note = "";
    }

    // Lights one of what is listed now.
    function light(value: string) {
        panel.chosen = value;
        panel.reveal();
    }

    function showPage(value: string) {
        begin("");
        open = true;
        light(value);
    }

    function showList() {
        begin("");
        person = null;
        open = false;
        light(subject);
    }

    function pictureOf(account: var): var {
        return Faces.icon(accounts.faces[account?.name], account?.real.trim() || account?.name || "");
    }

    // The picture that an account has now, as FaceTiles has it, or "other" for one that MGEM cannot show.
    function tileOf(account: var): string {
        const face = accounts.faces[account.name];
        return !face ? "" : face.other ? "other" : Faces.has(face.drawing) ? face.drawing : "file";
    }

    function back(): bool {
        // What is under way goes on without the window.
        if (busy)
            return false;
        own.stop();
        if (step === "cut")
            begin("picture");
        else if (step !== "" && !adding)
            showPage(choosing ? step : panel.chosen);
        else if (adding || open)
            showList();
        else
            return false;
        accounts.trouble = "";
        return true;
    }

    function type() {
        const text = panel.entry;
        if (step === "rename") {
            begin("");
            accounts.setReal(chosen, text.trim());
        } else if (mine) {
            own.answer(text);
        } else if (step === "password") {
            begin("again");
            first = text;
        } else if (text === first && adding) {
            learn({ password: text }, "admin");
        } else if (text === first) {
            begin("");
            accounts.setPassword(chosen, text);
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

    // Lets the groups be marked, for an account that is in some of them.
    function markGroups(those: var) {
        before = marks = those;
        shownGroups = accounts.groups;
        begin("groups");
        light(those[0] ?? shownGroups[0]?.name ?? "");
    }

    function toggle(group: string) {
        const next = marks.includes(group) ? marks.filter(one => one !== group) : marks.concat(group);
        // mgem-service takes no more at once.
        note = Rules.groupChanges(before, next).length > 12 ? qsTr("No more than 12 groups can be changed at once.") : "";
        if (note === "")
            marks = next;
    }

    // Does what a button says, or asks for what is needed first.
    function act(id: string) {
        note = "";
        accounts.trouble = "";
        switch (id) {
        case "new":
            person = {};
            begin("real");
            break;
        case "next":
            if (step === "real") {
                learn({ real: panel.entry.trim() }, "name");
                panel.entry = Rules.nameFor(person.real, accounts.list, accounts.powers);
            } else {
                learn({ name: panel.entry }, "password");
            }
            break;
        case "yes":
        case "no":
            learn({ admin: id === "yes" }, "groups");
            markGroups([]);
            break;
        case "add":
            accounts.add(Object.assign({ groups: marks }, person));
            break;
        case "groups":
            // They can have changed since the page was opened.
            accounts.read(() => markGroups(chosen?.groups ?? []));
            break;
        case "mark": {
            const changes = Rules.groupChanges(before, marks);
            showPage("groups");
            if (changes.length > 0)
                accounts.setGroups(chosen, changes);
            break;
        }
        case "picture":
            // The letters stand for one that cannot be shown. They take it away.
            tile = accounts.faces[chosen.name]?.other ? "" : tileOf(chosen);
            begin("picture");
            break;
        case "take":
            if (tile === "file") {
                opening.open("");
                break;
            }
            showPage("picture");
            if (tile !== tileOf(chosen))
                accounts.setDrawing(chosen, tile);
            break;
        case "cut":
            showPage("picture");
            accounts.setPicture(chosen, file, square);
            break;
        case "smaller":
        case "larger":
            square = Square.sized(square, id === "larger" ? 1.1 : 1 / 1.1);
            break;
        case "back":
            back();
            break;
        case "open":
            showPage("real");
            break;
        case "real":
            begin("rename");
            panel.entry = chosen.real;
            break;
        case "password":
            if (!open)
                showPage("password");
            if (mine)
                own.begin();
            else
                begin("password");
            break;
        case "shell":
            begin("shell");
            light(chosen.shell);
            break;
        case "use": {
            const shell = panel.chosen;
            showPage("shell");
            if (shell !== chosen.shell)
                accounts.setShell(chosen, shell);
            break;
        }
        case "unlock":
            accounts.setLocked(chosen, false);
            break;
        case "type":
            type();
            break;
        default:
            sure.ask(id);
        }
    }

    readonly property string wrong: step === "real" || step === "rename" ? Rules.wrongReal(panel.entry.trim())
        : step === "name" ? Rules.wrongName(panel.entry, accounts.list, accounts.powers) : ""

    // Why an account is to have a full name.
    readonly property string unnamed: qsTr("Some login screens, MGEM's among them, list only accounts that have a full name.")

    readonly property var questions: ({
        real: { asked: qsTr("Full name"), words: qsTr("It can be left empty.") + " " + unnamed },
        rename: { asked: qsTr("Full name"),
            words: qsTr("The full name of %1.").arg(Listing.shown(chosen?.name ?? "")) + " " + unnamed },
        picture: { asked: "", words: tile === "file" ? qsTr("A square of a picture of your own.") : tile === "" ? qsTr("The first letters of the name.")
            : qsTr("In the colours of whoever sees it.") },
        cut: { asked: "", words: qsTr("Arrows move the square, + and - change its size.") },
        name: { asked: qsTr("Username"), words: qsTr("The username, to log in with.") },
        password: { asked: qsTr("New password"),
            words: qsTr("A new password for %1, of 8 letters or more.").arg(Listing.shown(person?.name ?? chosen?.name ?? ""))
                + (!adding && chosen?.locked ? " " + qsTr("It also unlocks the account.") : "") },
        present: { asked: qsTr("Present password"), words: qsTr("The password that you have now, before you choose a new one.") },
        again: { asked: qsTr("Password once more"), words: qsTr("Type the same password once more.") },
        shell: { asked: "", words: accounts.active.includes(chosen?.id)
            ? qsTr("%1 is logged in. The shell in use goes on; the new one is for the next login.").arg(Listing.shown(chosen?.name ?? ""))
            : qsTr("Used from the next login. Only shells in /etc/shells are offered: others can shut a person out.") },
        admin: { asked: "", words: qsTr("Shall %1 be an administrator? That gives power over everything on this computer.").arg(person?.name ?? "") },
        groups: { asked: "", words: Rules.groupWords(shownGroups, panel.chosen) }
    })

    // The buttons while something is asked.
    readonly property var steps: {
        // Once something is being done there is no way back.
        const cancel = { id: "back", name: qsTr("Cancel"), off: busy };
        const next = off => ({ id: "next", name: qsTr("Next"), primary: true, off: off || busy });
        switch (step) {
        case "real":
        case "name":
            return [cancel, next(wrong !== "")];
        case "rename":
            return [cancel, { id: "type", name: qsTr("Change"), primary: true,
                off: wrong !== "" || panel.entry.trim() === chosen?.real || busy }];
        case "present":
            return [cancel, Object.assign(next(panel.entry === ""), { id: "type" })];
        case "password":
            return [cancel, Object.assign(next(!Rules.fits(panel.entry)), { id: "type" })];
        case "again":
            return [cancel, Object.assign(next(!Rules.fits(panel.entry)), { id: "type" }, adding ? {} : { name: qsTr("Change") })];
        case "admin":
            return [cancel, { id: "yes", name: qsTr("Administrator") }, { id: "no", name: qsTr("No administrator"), primary: true }];
        case "picture":
            return [cancel, { id: "take", name: tile === "file" ? qsTr("Choose...") : qsTr("Use"), primary: true, off: busy }];
        case "cut":
            return [{ id: "smaller", name: qsTr("Smaller"), off: !square }, { id: "larger", name: qsTr("Larger"), off: !square },
                cancel, { id: "cut", name: qsTr("Use"), primary: true, off: !square || busy }];
        case "shell":
            return [cancel, { id: "use", name: qsTr("Change"), primary: true }];
        case "groups":
            if (!adding)
                return [cancel, { id: "mark", name: qsTr("Change"), primary: true }];
            return [cancel, { id: "add", name: qsTr("Make account"), primary: true, off: busy }];
        }
        return [];
    }

    // The buttons for what is lit.
    readonly property var deeds: {
        const deed = (id, name, primary) => ({ id: id, name: name, primary: primary ?? false, off: busy });
        if (open) {
            const back = { id: "back", name: qsTr("Back"), primary: !fact?.action };
            return fact?.action ? [back, deed(fact.action.id, fact.action.name, true)] : [back];
        }
        if (panel.chosen === fresh)
            return [deed("new", qsTr("New account..."), true)];
        if (!chosen)
            return [];
        return [...(administers && !Facts.isKept(chosen, accounts) ? [deed("remove", qsTr("Remove..."))] : []),
            ...(administers ? [deed("password", qsTr("Password..."))] : []), deed("open", qsTr("Open"), true)];
    }

    implicitHeight: Math.min(Theme.fontSize * 46, room.height)
    title: step === "groups" ? qsTr("Users: groups of %1").arg(Listing.shown(person?.name ?? chosen?.name ?? ""))
        : step === "picture" || step === "cut" ? qsTr("Users: picture of %1").arg(Listing.shown(chosen?.name ?? ""))
        : step === "shell" ? qsTr("Users: shell of %1").arg(Listing.shown(chosen?.name ?? "")) : qsTr("Users")

    Accounts {
        id: accounts
        onMade: path => {
            win.subject = path;
            win.showList();
            win.note = qsTr("The account is made.");
        }
        onChanged: words => win.note = words
        onRemoved: {
            win.subject = list[0]?.path ?? "";
            win.showList();
            win.note = qsTr("The account is removed.");
        }
        onKnownChanged: {
            win.subject = list[0]?.path ?? "";
            win.showList();
        }
    }

    OwnPassword {
        id: own
        onAsked: (what, trouble) => {
            win.begin(what === "new" ? "password" : what);
            accounts.trouble = trouble;
        }
        onEnded: trouble => {
            win.showPage("password");
            accounts.trouble = trouble;
            if (trouble === "")
                win.note = qsTr("Your password is changed.");
        }
    }

    Question {
        id: sure
        parentWindow: win
        property string what
        property var account: null
        function ask(id: string) {
            what = id;
            account = win.chosen;
            visible = true;
        }
        title: qsTr("Users")
        text: !account ? "" : what === "lock" ? qsTr("Lock the account %1? Its password then no longer works. Keys for SSH still do.").arg(Listing.shown(account.name))
                + (accounts.active.includes(account.id) ? " " + qsTr("It is logged in now. What runs goes on, but the lock screen will not let the person in again.") : "")
            : what === "remove"
            ? qsTr("Remove the account %1? The files in %2 stay, and an account that is made later may come to own them.").arg(Listing.shown(account.name)).arg(Listing.shown(account.home))
            : what === "standard" ? qsTr("Shall %1 be no administrator any more?").arg(Listing.shown(account.name))
            : qsTr("An administrator can change everything on this computer and read every file. Make %1 one?").arg(Listing.shown(account.name))
        answer: what === "remove" ? qsTr("Remove") : what === "lock" ? qsTr("Lock") : what === "standard" ? qsTr("Change") : qsTr("Make administrator")
        onAnswered: what === "remove" ? accounts.remove(account) : what === "lock" ? accounts.setLocked(account, true) : accounts.setAdmin(account, what === "admin")
    }

    // Who the page is about.
    Component {
        id: about
        Item {
            height: face.height
            Icon {
                id: face
                readonly property var shown: win.pictureOf(win.chosen)
                size: win.pixels.snap(Theme.fontSize * 2 + 16)
                name: shown.icon
                picture: shown.picture
                ratio: win.pixels.ratio
            }
            Column {
                x: face.width + 14
                y: win.pixels.snap((parent.height - height) / 2)
                width: parent.width - x
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: Listing.shown(win.chosen?.real.trim() || win.chosen?.name || "")
                    font.bold: true
                }
                Label {
                    width: parent.width
                    elide: Text.ElideRight
                    text: Listing.shown(win.chosen?.name ?? "") + (win.chosen?.name === accounts.own ? qsTr(", this is you") : "")
                }
            }
        }
    }

    Component {
        id: tiles
        FaceTiles {
            chosen: win.tile
            name: win.chosen?.real.trim() || win.chosen?.name || ""
            face: accounts.faces[win.chosen?.name] ?? null
            pixels: win.pixels
            onPicked: value => win.tile = value
            onUsed: panel.answer()
        }
    }
    Component {
        id: cutting
        FaceCut {
            uri: win.file
            square: win.square
            pixels: win.pixels
            onChanged: square => win.square = square
            onUsed: panel.answer()
            onFailed: words => accounts.trouble = words
        }
    }

    FilePicker {
        id: opening
        parentWindow: win
        title: qsTr("Picture for the account")
        onChosen: uri => {
            win.square = null;
            win.file = uri;
            win.begin("cut");
        }
    }

    panel {
        // While only buttons answer, the list has the keyboard, and Return there is not to begin anything.
        follows: win.step !== "admin"
        atOnce: win.step === "groups"
        instead: win.step === "picture" ? tiles : win.step === "cut" ? cutting : null
        header: win.open && win.chosen && !win.choosing && !win.panel.instead ? about : null
        lines: win.step === "groups" ? [{ name: qsTr("* member"), detail: qsTr("A key: like an administrator") }] : []
        items: win.step === "groups" ? Rules.groupItems(win.shownGroups, win.marks)
            : win.step === "shell" ? Facts.shellItems(win.chosen, accounts)
            : win.open ? win.facts.map(one => Object.assign({}, one, { detail: Listing.shown(one.detail) }))
            : accounts.list.map(one => Object.assign({ name: Listing.shown(Rules.title(one)), value: one.path,
                detail: Rules.detail(one, accounts.own), marked: false }, win.pictureOf(one)))
        deeds: win.step !== "groups" && !win.open && win.administers ? [{ name: qsTr("New account..."), value: win.fresh, marked: false, icon: "" }] : []
        empty: win.step === "groups" ? qsTr("There are no other groups.") : accounts.trouble || qsTr("Reading...")
        wrong: (accounts.trouble || !win.note && panel.entry !== "" && win.wrong || "") !== ""
        words: accounts.trouble || win.note || (own.busy ? qsTr("Looking at it...") : "") || (panel.entry !== "" && win.wrong) || (win.questions[win.step]?.words
            ?? (win.fact ? Listing.shown(win.fact.words)
                : win.chosen?.real.trim() === "" ? qsTr("This account has no full name.") + " " + win.unnamed : ""))
        asked: win.questions[win.step]?.asked ?? ""
        secret: win.step === "present" || win.step === "password" || win.step === "again"
        actions: win.step !== "" ? win.steps : win.deeds
        onPicked: value => {
            if (win.busy || win.step === "admin") {
                panel.light();
                return;
            }
            if (!win.choosing) {
                own.stop();
                win.begin("");
                win.person = null;
                if (!win.open)
                    win.subject = value;
            }
            win.note = "";
            accounts.trouble = "";
            panel.chosen = value;
        }
        onEntered: value => {
            if (win.busy)
                return;
            if (win.step === "groups")
                win.toggle(value);
            else if (win.step === "" || win.step === "shell")
                panel.answer();
        }
        onActed: id => win.act(id)
    }
}
