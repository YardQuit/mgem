// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Region
import Mgem.Settings
import Mgem.Toolkit
import "KeyActions.js" as Actions
import "KeyRules.js" as Rules

/*!
    A person's own keys and those of others: when they end, and what can be done with them. A key is chosen first and
    then what to do. Passwords are asked for by the system's own window and are never seen here.
*/
ListWindow {
    id: win

    /*! The settings, which say whether the session reminds of keys and which key server is asked. */
    required property Settings settings

    // What the list has: "keys", the "actions" for the one that is chosen, or the keys that were "found".
    property string view: "keys"
    // What is typed now, "name", "address" or "find", or empty.
    property string step: ""
    property var keys: []
    // What can be done without a key.
    property var free: []
    property bool known: false
    // The key that the actions are for.
    property var subject: null
    // The keys that were found, and where: a server or a file.
    property var found: []
    property string place
    // The name of a key that is to be made.
    property string person
    // What was done last and what comes after it, and why something was not done.
    property string note
    property string trouble
    // When the keys were read, in seconds.
    property real now: Date.now() / 1000

    readonly property string server: settings.values.keyServer
    readonly property string serverName: server.replace(/^hkps?:\/\//, "")
    readonly property var pressing: keys.filter(key => Rules.isPressing(key, now) && Rules.isRenewable(key))
    // What is chosen in the list, as a key or as one of the things that can be done without one.
    readonly property var chosen: (view === "found" ? found : keys).find(key => key.id === panel.chosen) ?? null
    readonly property var chosenFree: view === "keys" && free.includes(panel.chosen) ? Actions.free[panel.chosen] : null
    readonly property var chosenAction: view === "actions" ? Actions.all[panel.chosen] ?? null : null

    function date(seconds: real): string {
        return Format.day(new Date(seconds * 1000), "d MMM yyyy");
    }

    // Shows another list, with one of it chosen.
    function show(what: string, value: string) {
        panel.endSearch();
        view = what;
        step = "";
        panel.chosen = value;
        Qt.callLater(panel.reveal);
    }

    // Asks for something, forgetting what was said of the last thing. With a problem "then" is not called.
    function ask(request: var, then: var) {
        note = "";
        trouble = "";
        keeper.ask(request, answer => {
            if (answer.problem)
                trouble = Rules.refusal(answer.problem);
            else
                then(answer);
        });
    }

    // Reads the keys again and shows them, with one of them chosen and a word on what was done.
    function read(value: string, words: string, then: var) {
        ask({ do: "list" }, answer => {
            now = Date.now() / 1000;
            keys = Rules.sorted(answer.keys, now);
            free = answer.actions.filter(action => action in Actions.free);
            known = true;
            show("keys", keys.some(key => key.id === value) ? value : "");
            note = words;
            then?.();
        });
    }

    // Does something with a key. What it wants beside the key is in "more".
    function act(action: string, key: var, more: var) {
        note = "";
        trouble = "";
        keeper.ask(Object.assign({ do: action, id: key.id }, more), answer => {
            if (answer.problem === "exists") {
                replacing.wish = { action: action, key: key, more: more };
                replacing.visible = true;
            } else if (["partly", "halfway", "kept", "remains", "changed"].includes(answer.problem)) {
                read(key.id, Rules.refusal(answer.problem), null);
            } else if (answer.problem) {
                trouble = Rules.refusal(answer.problem);
                offer.next = "";
            } else {
                read(key.id, answer.stays ? Actions.all[action].doneKept : Actions.all[action].done, offer.go);
            }
        });
    }

    // Begins an action: with a question where there is one, then with a place for its file.
    function begin(action: string, key: var) {
        // What was offered after a key was made is over.
        offer.next = "";
        if (action === "delete")
            deleting.about(key);
        else if (Actions.question(action, key, serverName, keys) !== "")
            sure.about(action, key);
        else
            goOn(action, key);
    }

    function goOn(action: string, key: var) {
        if (Actions.all[action].file)
            saving.about(action, key);
        else
            act(action, key, action === "send" ? { server: server } : {});
    }

    // Goes back to the name of a new key, as it was typed.
    function nameAgain() {
        step = "name";
        panel.entry = person;
    }

    function make(again: bool) {
        const name = person, address = panel.entry.trim();
        note = "";
        trouble = "";
        keeper.ask({ do: "make", name: name, address: address, again: again }, answer => {
            if (answer.problem === "there") {
                second.visible = true;
            } else if (answer.problem) {
                trouble = Rules.refusal(answer.problem);
                if (answer.problem === "name")
                    nameAgain();
            } else {
                offer.key = null;
                read(answer.id, qsTr("The key is made. Give the public part to others, and keep a backup of the " +
                    "secret one."), () => {
                    offer.key = keys.find(key => key.id === answer.id) ?? null;
                    offer.next = "backup";
                    offer.go();
                });
            }
        });
    }

    function showFound(answer: var, where: string) {
        found = answer.keys;
        place = where;
        show("found", found[0].id);
        if (answer.more)
            note = qsTr("The server has more than these. Look for a fingerprint to find one of them.");
    }

    // Takes in keys that were found, and shows the first of them.
    function take(taken: var) {
        const secret = taken.some(key => key.private), first = taken[0].id;
        ask({ do: "import", ids: taken.map(key => key.id) }, answer => {
            found = [];
            read(first, answer.left > 0 ? qsTr("%1 of the keys could not be taken in.").arg(answer.left)
                : secret ? qsTr("It is taken in, with the secret part. It does not count as yours before you say " +
                    "so under \"What to do\".")
                : qsTr("It is taken in. Compare the fingerprint with its owner before you trust it."), null);
        });
    }

    function back(): bool {
        if (panel.endSearch())
            return true;
        if (keeper.busy && known) {
            keeper.stop();
            // Some of it may have been done.
            read(view === "actions" ? subject.id : "", Rules.refusal("stopped"), null);
            return true;
        }
        if (step === "address")
            nameAgain();
        else if (view === "actions")
            show("keys", subject.id);
        else if (step !== "" || view === "found")
            show("keys", "");
        else
            return false;
        note = trouble = "";
        return true;
    }

    readonly property var questions: ({
        name: { asked: qsTr("Name"), words: qsTr("Your name, as others are to see it in the key. The key is for " +
            "signing and encrypting, holds for two years and can be renewed.") },
        address: { asked: qsTr("Mail address"),
            words: qsTr("Your mail address. Then a window asks for a password for " +
            "the key. Choose a long one: it is all that protects the key when somebody gets hold of the file.") },
        find: { asked: qsTr("Mail address or fingerprint"),
            words: qsTr("%1 is asked, and learns what you look for and from where. Nothing is taken in before you " +
                "say so.").arg(serverName) }
    })

    function keyItem(key: var, detail: string): var {
        return { name: Rules.nameOf(key), value: key.id, detail: detail, marked: false,
            words: [Rules.allNames(key), key.id, key.fingerprint].join(" ") };
    }

    function buttons(): var {
        const back = { id: "back", name: step === "" ? qsTr("Back") : qsTr("Cancel") };
        if (keeper.busy)
            return known ? [{ id: "stop", name: qsTr("Stop") }] : [];
        if (step !== "")
            return [back, { id: step, primary: true, off: panel.entry.trim() === "",
                name: step === "name" ? qsTr("Next") : step === "address" ? qsTr("Make key") : qsTr("Look for it") }];
        if (view === "actions")
            return [back, { id: "do", primary: true, off: chosenAction === null,
                name: chosenAction?.asks || chosenAction?.file || panel.chosen === "delete" ? qsTr("Go on...")
                    : qsTr("Do it") }];
        if (view === "found")
            return [back, { id: "take", primary: true, off: chosen === null,
                name: place === "" && found.length > 1 ? qsTr("Take in all") : qsTr("Take in") }];
        if (chosenFree?.button)
            return [{ id: "look", name: chosenFree.button, primary: true }];
        return chosen ? [{ id: "choose", name: qsTr("What to do..."), primary: true }] : [];
    }

    title: qsTr("Keys")
    implicitWidth: Theme.fontSize * 46
    implicitHeight: Theme.fontSize * 41
    Component.onCompleted: read("", "", null)

    Keeper { id: keeper; script: "gpg.py" }

    FilePicker {
        id: opening
        title: qsTr("File with keys")
        onChosen: uri => win.ask({ do: "look", path: Listing.pathOf(uri) }, answer => win.showFound(answer, ""))
    }

    FilePicker {
        id: saving
        property string action
        property var key: null
        function about(action: string, key: var) {
            saving.action = action;
            saving.key = key;
            save("", Rules.fileName(key, action));
        }
        onChosen: uri => win.act(action, key, { path: Listing.pathOf(uri) })
    }

    Question {
        id: replacing
        property var wish: null
        title: qsTr("Keys")
        text: wish ? qsTr("There is a file %1 already. Replace it?")
            .arg(Listing.shown(wish.more.path.replace(/^.*\//, ""))) : ""
        answer: qsTr("Replace")
        onAnswered: win.act(wish.action, wish.key, Object.assign({}, wish.more, { replace: true }))
    }

    Question {
        id: sure
        property string action
        property var key: null
        function about(action: string, key: var) {
            sure.action = action;
            sure.key = key;
            visible = true;
        }
        title: qsTr("Keys")
        text: key ? Actions.question(action, key, win.serverName, win.keys) : ""
        answer: Actions.all[action]?.agrees ?? ""
        onAnswered: win.goOn(action, key)
    }

    Question {
        id: deleting
        property var key: null
        readonly property string rescue: key?.actions.includes("backup") ? "backup" : "export"
        function about(key: var) {
            deleting.key = key;
            askFor("", 0);
        }
        title: qsTr("Delete a key")
        text: key ? Actions.deleting(key, Rules.ending(key, win.now, win.date), win.keys) : ""
        typing: true
        answer: qsTr("Delete")
        other: rescue === "backup" ? qsTr("Backup first...") : qsTr("Save it first...")
        onAnswered: win.act("delete", key, { typed: entry })
        onOthered: win.begin(rescue, key)
    }

    Question {
        id: second
        title: qsTr("Keys")
        text: qsTr("There is a key with this name and address already. Renewing that one is mostly better, as others " +
            "have it. Make another one?")
        answer: qsTr("Make another")
        onAnswered: win.make(true)
    }

    Question {
        id: taking
        property var taken: []
        // Takes in some keys, after a question when that changes keys that are here or brings a secret part.
        function about(taken: var) {
            taking.taken = taken;
            text = Rules.beforeTaking(taken, win.date);
            if (text === "")
                win.take(taken);
            else
                visible = true;
        }
        title: qsTr("Keys")
        answer: qsTr("Take in")
        onAnswered: win.take(taken)
    }

    // What is offered after a key was made: a backup, and then the certificate that takes it back.
    Question {
        id: offer
        property var key: null
        // What comes next, or empty for nothing.
        property string next: ""
        property string action
        function go() {
            const what = next;
            next = what === "backup" ? "revocation" : "";
            if (what === "" || !key?.actions.includes(what))
                return;
            action = what;
            visible = true;
        }
        title: qsTr("Keys")
        cancellable: false
        other: qsTr("Later")
        text: action === "backup"
            ? qsTr("The key is made. Save a backup now? Without one, the key is lost with this computer, and with it " +
                "all that was encrypted to it.\n\nThe file is locked with the password of the key. Keep it in a safe " +
                "place, away from this computer.")
            : qsTr("Save the certificate that takes the key back? With it you can declare the key invalid when it is " +
                "stolen or you forget the password. Keep it apart from the backup.")
        answer: qsTr("Save...")
        onAnswered: saving.about(action, key)
        onOthered: Qt.callLater(go)
    }

    panel {
        wordLines: 5
        label: view === "keys" ? qsTr("Reminder") : ""
        on: settings.values.keyReminder
        searchable: view === "keys"
        lines: view === "actions" ? [{ name: qsTr("Key"), detail: Rules.wholeName(subject) }]
            : view === "found" ? [{ name: place === "" ? qsTr("In the file") : qsTr("At the server"),
                detail: place === "" ? qsTr("Keys: %1").arg(found.length) : place }]
            : pressing.length > 0 ? [{ name: qsTr("Ending"),
                detail: qsTr("Your keys to renew: %1").arg(pressing.length) }] : []
        items: view === "actions" ? subject.actions.filter(action => action in Actions.all)
                .map(action => ({ name: Actions.all[action].name, value: action, marked: false }))
            : view === "found" ? found.map(key => keyItem(key, Rules.foundAs(key)))
            : keys.map(key => keyItem(key, Rules.detail(key, now, date)))
                .concat(free.map(action => ({ name: Actions.free[action].name, value: action, marked: false })))
        empty: known ? "" : trouble || qsTr("Reading...")
        words: keeper.busy ? (known ? qsTr("Working... If a password is needed, a window asks for it.") : "")
            : trouble || note || (questions[step]?.words
                ?? (chosenAction ? Actions.sentence(panel.chosen, subject, serverName, keys)
            : chosenFree ? chosenFree.says
            : chosen ? Rules.facts(chosen, now, date)
            : view === "actions" ? Rules.facts(subject, now, date)
            : known ? qsTr("Your keys, and those of others that you have taken in. With the reminder on, the session " +
                "tells you a month before one of yours ends.") : ""))
        asked: questions[step]?.asked ?? ""
        actions: buttons()
        onSwitched: on => win.trouble = settings.save({ keyReminder: on })
        onPicked: value => {
            if (keeper.busy)
                return;
            note = trouble = "";
            panel.chosen = value;
            step = view !== "keys" ? "" : value === "make" ? "name" : value === "find" ? "find" : "";
        }
        onActed: id => {
            if (id === "stop" || id === "back") {
                back();
            } else if (id === "choose") {
                subject = chosen;
                show("actions", subject.actions[0]);
            } else if (id === "do") {
                begin(panel.chosen, subject);
            } else if (id === "look") {
                opening.open("");
            } else if (id === "name") {
                person = panel.entry.trim();
                step = "address";
            } else if (id === "address") {
                make(false);
            } else if (id === "find") {
                ask({ do: "find", text: panel.entry, server: server }, answer => showFound(answer, serverName));
            } else if (id === "take") {
                taking.about(place === "" ? [chosen, ...found.filter(key => key !== chosen)] : [chosen]);
            }
        }
    }
}
