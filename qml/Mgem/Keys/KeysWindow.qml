// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Choosing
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
    // What is typed now, "name", "address", "label" or "find", or empty.
    property string step: ""
    property var keys: []
    // What can be done without a key, each with its kind of key, such as "gpg:make".
    property var free: []
    property bool known: false
    // Whether others can change files in ~/.ssh.
    property bool openFolder: false
    readonly property bool warned: view === "keys" && (chosen ? chosen.exposed ?? false : openFolder && !chosenFree)
    // The key that the actions are for.
    property var subject: null
    // The keys that were found, and where: a server or a file.
    property var found: []
    property string place
    // The name of a key that is to be made.
    property string person
    // Keys that were taken in with a secret part, and are still to be asked about, one after the other.
    property var unasked: []
    readonly property bool askable: unasked.length > 0 && !busy && !sure.visible && !leaving && !steps.active
    // How often something was done or read, by which an older look at the keys is told.
    property int turns: 0
    // Whether a question or a window for a file is open over this one.
    readonly property bool covered: sure.visible || deleting.visible || replacing.visible || second.visible
        || taking.visible || offer.visible || opening.visible || saving.visible || steps.covered
    // What was done last and what comes after it, and why something was not done.
    property string note
    property string trouble
    // When the keys were read, in seconds.
    property real now: Date.now() / 1000

    // Who looks after each kind of key.
    readonly property var keepers: ({ gpg: gpgKeeper, ssh: sshKeeper })
    // Others of the same, which only read, for a look that is not to make the window busy.
    readonly property var watchers: ({ gpg: gpgWatch, ssh: sshWatch })
    readonly property bool busy: gpgKeeper.busy || sshKeeper.busy
    readonly property string server: settings.values.keyServer
    readonly property string serverName: server.replace(/^hkps?:\/\//, "")
    readonly property var pressing: keys.filter(key => Rules.isPressing(key, now) && Rules.isRenewable(key))
    // What is chosen in the list, as a key or as one of the things that can be done without one.
    readonly property var chosen: (view === "found" ? found : keys).find(key => key.id === panel.chosen) ?? null
    readonly property var chosenFree: view === "keys" && free.includes(panel.chosen) ? Actions.free[panel.chosen] : null
    readonly property var chosenAction: view === "actions" ? Actions.about(panel.chosen, subject) ?? null : null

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
    function ask(kind: string, request: var, then: var) {
        note = "";
        trouble = "";
        turns++;
        keepers[kind].ask(request, answer => {
            if (answer.problem)
                trouble = Rules.refusal(answer.problem, answer);
            else
                then(answer);
        });
    }

    // Reads the keys again and shows them, with one of them chosen and a word on what was done.
    function read(value: string, words: string, then: var) {
        const kinds = Object.keys(keepers), answers = {};
        note = "";
        trouble = "";
        for (const kind of kinds)
            keepers[kind].ask({ do: "list" }, answer => {
                answers[kind] = answer;
                if (kinds.every(one => one in answers))
                    list(kinds.map(one => [one, answers[one]]), value, words, then);
            });
    }

    // Shows the keys of all kinds that were read. Those of a kind that could not be are left out, and it is said why.
    function list(answers: var, value: string, words: string, then: var) {
        if (answers.some(([_, answer]) => answer.problem === "stopped"))
            return;
        const read = answers.filter(([_, answer]) => !answer.problem);
        turns++;
        now = Date.now() / 1000;
        const before = keys.find(key => key.id === value);
        keys = Rules.sorted([].concat(...read.map(([_, answer]) => answer.keys)), now);
        const offered = [].concat(...read.map(([kind, answer]) => answer.actions.map(action => kind + ":" + action)));
        free = Object.keys(Actions.free).filter(action => offered.includes(action));
        openFolder = read.some(([_, answer]) => answer.open);
        known = true;
        show("keys", (Rules.sameKey(before, keys) ?? keys.find(key => key.id === value))?.id ?? "");
        note = words;
        trouble = answers.filter(([_, answer]) => answer.problem || answer.unfinished)
            .map(([_, answer]) => Rules.refusal(answer.problem || answer.unfinished))[0] ?? "";
        then?.();
    }

    // Looks whether the keys are still as they are shown, without getting in the way: nothing says that it does, and
    // the choice and the place in the list stay. The scripts that do things are left alone meanwhile.
    function look() {
        const kinds = Object.keys(watchers), answers = {};
        if (!known || busy || covered || leaving || steps.active || view === "found"
                || kinds.some(kind => watchers[kind].busy))
            return;
        const since = turns;
        for (const kind of kinds)
            watchers[kind].ask({ do: "list" }, answer => {
                answers[kind] = answer;
                if (kinds.every(one => one in answers) && since === turns)
                    freshen(answers);
            });
    }

    // Shows what was found by looking. Of a kind that could not be read, the keys stay as they were.
    function freshen(answers: var) {
        if (busy || covered || steps.active || view === "found")
            return;
        openFolder = Object.values(answers).some(answer => answer.open);
        const fresh = Rules.sorted([].concat(...Object.entries(answers).map(([kind, answer]) =>
            answer.problem ? keys.filter(key => key.kind === kind) : answer.keys)), now);
        if (JSON.stringify(fresh) === JSON.stringify(keys))
            return;
        const acted = view === "actions" ? subject : null, chosen = keys.find(key => key.id === panel.chosen);
        keys = fresh;
        if (acted) {
            // What can be done is about the file that was chosen. It never goes over to another one by itself.
            const still = fresh.find(key => key.id === acted.id);
            if (!still) {
                show("keys", Rules.sameKey(acted, fresh)?.id ?? "");
                note = qsTr("The file of that key has moved or is gone, so what could be done with it is closed.");
                return;
            }
            subject = still;
            if (!still.actions.includes(panel.chosen))
                panel.chosen = Actions.possible(still)[0] ?? "";
        } else if (chosen) {
            const still = Rules.sameKey(chosen, fresh);
            if (still?.id !== chosen.id) {
                panel.chosen = still?.id ?? "";
                panel.light();
            }
        }
    }

    // Does something with a key. What it wants beside the key is in "more".
    function act(action: string, key: var, more: var) {
        note = "";
        trouble = "";
        turns++;
        keepers[key.kind].ask(Object.assign({ do: action, id: key.id }, more), answer => {
            if (answer.problem === "exists") {
                replacing.wish = { action: action, key: key, more: more };
                replacing.visible = true;
            } else if (answer.problem === "gone") {
                // What is shown is out of date.
                offer.next = "";
                read(key.id, "", () => trouble = chosen
                    ? qsTr("The list was out of date and is read again. Try once more.") : Rules.refusal("gone"));
            } else if (["partly", "halfway", "kept", "remains", "changed"].includes(answer.problem)) {
                read(key.id, Rules.refusal(answer.problem), null);
            } else if (answer.problem) {
                trouble = Rules.refusal(answer.problem);
                offer.next = "";
            } else if (answer.id) {
                made(answer.id, Actions.outcome(action, key, false), "backup");
            } else {
                if (answer.text)
                    Quickshell.clipboardText = answer.text;
                read(key.id, Actions.outcome(action, key, answer.stays), offer.go);
            }
        });
    }

    // Begins an action: with a question where there is one, then with a place for its file.
    function begin(action: string, key: var) {
        // What was offered after a key was made is over.
        offer.next = "";
        if (action === "delete")
            deleting.about(key);
        else if (Actions.about(action, key).steps)
            steps.begin(action, key);
        else if (Actions.question(action, key, serverName, keys) !== "")
            sure.about(action, key, false);
        else
            goOn(action, key);
    }

    // Asks whether the next of the keys that were just taken in is one's own, unless it has been said by now.
    function askOwn() {
        if (!askable)
            return;
        const waiting = [...unasked];
        let key;
        while (waiting.length > 0 && !key)
            key = keys.find(one => one.id === waiting[0] && one.actions.includes("own")), waiting.shift();
        unasked = waiting;
        if (!key)
            return;
        if (view === "keys" && step === "") {
            panel.chosen = key.id;
            panel.reveal();
        }
        sure.about("own", key, true);
    }

    // Once what was being done is over, and the question before is gone.
    onAskableChanged: if (askable) Qt.callLater(askOwn)

    function goOn(action: string, key: var) {
        if (Actions.about(action, key).file)
            saving.about(action, key);
        else
            act(action, key, action === "send" ? { server: server } : {});
    }

    /*! It was left, and nothing that it had asked for is running any more. */
    signal left

    property bool leaving: false
    readonly property bool resting: ![gpgKeeper, sshKeeper, gpgWatch, sshWatch, steps].some(one => one.running)

    /*! Closes the window, and ends what is being done in a way that lets it clean up. */
    function leave() {
        if (leaving)
            return;
        leaving = true;
        visible = false;
        if (resting) {
            left();
            return;
        }
        for (const keeper of [...Object.values(keepers), ...Object.values(watchers)])
            keeper.stop();
        steps.stop();
        patience.start();
    }

    onRestingChanged: if (leaving && resting) left()

    // Longer than gpg gets to end by itself.
    Timer { id: patience; interval: 8000; onTriggered: win.left() }

    // Goes back to the name of a new key, as it was typed.
    function nameAgain() {
        step = "name";
        panel.entry = person;
    }

    // Shows a key that is new here, with a word on it, and offers what is wise to do next.
    function made(id: string, words: string, next: string) {
        offer.key = null;
        read(id, words, () => {
            tellWhereFrom(id);
            offer.key = keys.find(key => key.id === id) ?? null;
            offer.next = next;
            offer.go();
        });
    }

    function make(again: bool) {
        const name = person, address = panel.entry.trim();
        note = "";
        trouble = "";
        keepers.gpg.ask({ do: "make", name: name, address: address, again: again }, answer => {
            if (answer.problem === "there") {
                second.visible = true;
            } else if (answer.problem) {
                trouble = Rules.refusal(answer.problem);
                if (answer.problem === "name")
                    nameAgain();
            } else {
                made(answer.id, qsTr("The key is made. Give the public part to others, and keep a backup of the " +
                    "secret one."), "backup");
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

    // Shows a key that is new here as made() does, or as read(), and then the line that ssh may need for it.
    function tellWhereFrom(id: string) {
        const more = Rules.unfound(keys.find(key => key.id === id));
        if (more !== "")
            note = note + "\n" + more;
    }

    // Takes in keys that were found, and shows the first of them. "more" is what else the script is to know.
    function take(taken: var, more: var) {
        const secret = taken.some(key => key.private), kind = taken[0].kind, first = taken[0].id;
        ask(kind, Object.assign({ do: "import", ids: taken.map(key => key.id) }, more), answer => {
            found = [];
            if (answer.locked === false) {
                made(answer.id, Actions.free[kind + ":look"].takenOpen, "password");
                return;
            }
            read(answer.id ?? first, answer.left > 0 ? qsTr("%1 of the keys could not be taken in.").arg(answer.left)
                : secret ? Actions.free[kind + ":look"].taken
                : qsTr("It is taken in. Compare the fingerprint with its owner before you trust it."),
                () => {
                    tellWhereFrom(answer.id);
                    unasked = unasked.concat(Rules.toBeAsked(taken, keys));
                });
        });
    }

    // Keeps others from a key, or from the folder of the keys.
    function shut(request: var, words: string) {
        ask("ssh", request, () => read(request.id ?? "", words, null));
    }

    function back(): bool {
        if (steps.active) {
            if (busy)
                sshKeeper.stop();
            else
                steps.back();
            return true;
        }
        if (panel.endSearch())
            return true;
        if (busy && known) {
            for (const keeper of Object.values(keepers))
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
        label: { asked: qsTr("Name"), words: qsTr("A name for the key, such as yours and that of this computer. It " +
            "stands in the public part, where others see it. Then a window asks for a password for the key. Choose a " +
            "long one: it is all that protects the key when somebody gets hold of the file.") },
        find: { asked: qsTr("Mail address or fingerprint"),
            words: qsTr("%1 is asked, and learns what you look for and from where. Nothing is taken in before you " +
                "say so.").arg(serverName) },
        file: { asked: qsTr("File name"), words: (filing?.shut ? Rules.refusal(filing.shut) + " " : "")
            + (filing?.key ? Rules.news(filing.key, date) + " " + qsTr("A copy is " +
            "made under this name in the folder that is marked. The file that you chose stays where it is.")
            : qsTr("The name of the key's file, in the folder that is marked. ssh finds only some names by itself, " +
                "such as id_ed25519 in ~/.ssh.")) }
    })

    // What waits for the name of its file: { key, the one found in a file, or label, that of a new one; folders }.
    property var filing: null

    // Asks under which name, and in which folder of those below ~/.ssh.
    function askName(filing: var, name: string) {
        const path = name.split("/");
        win.filing = filing;
        step = "file";
        // What was pressed for the step before may be pressed once more.
        panel.hold();
        panel.entry = path.pop();
        panel.choice = Math.max(0, filing.folders.indexOf(path.join("/")));
    }

    function keyItem(key: var, detail: string): var {
        return { name: Rules.nameOf(key), value: key.id, detail: detail, marked: false,
            words: [Rules.allNames(key), key.id, key.fingerprint, Rules.shown(key.file)].join(" ") };
    }

    function buttons(): var {
        const back = { id: "back", name: step === "" ? qsTr("Back") : qsTr("Cancel") };
        if (busy)
            return known ? [{ id: "stop", name: qsTr("Stop") }] : [];
        if (step !== "")
            // Without a name for the file, one is found.
            return [back, { id: step, primary: true, off: step !== "file" && panel.entry.trim() === "",
                name: step === "name" ? qsTr("Next") : step === "find" ? qsTr("Look for it")
                    : step === "file" && filing.key ? qsTr("Take in") : qsTr("Make key") }];
        if (view === "actions")
            return [back, { id: "do", primary: true, off: chosenAction === null,
                name: chosenAction && (Actions.question(panel.chosen, subject, serverName, keys) !== ""
                        || chosenAction.file || chosenAction.steps) || panel.chosen === "delete" ? qsTr("Go on...")
                    : qsTr("Do it") }];
        if (view === "found")
            return [back, { id: "take", primary: true, off: chosen === null,
                name: place === "" && found.length > 1 ? qsTr("Take in all") : qsTr("Take in") }];
        if (chosenFree?.button)
            return [{ id: "look", name: chosenFree.button, primary: true }];
        const shut = warned && (!chosen || chosen.actions.includes("close"))
            ? [{ id: chosen ? "close" : "enclose", name: qsTr("Close to others"), primary: !chosen }] : [];
        if (!chosen || Actions.possible(chosen).length === 0)
            return shut;
        // A key with a secret part that was not said to be one's own waits for that before all else.
        const unsaid = chosen.actions.includes("own");
        const choose = { id: "choose", name: qsTr("What to do..."), primary: !unsaid };
        return unsaid ? [choose, { id: "own", name: Actions.about("own", chosen).name, primary: true }]
            : [...shut, choose];
    }

    title: qsTr("Keys")
    implicitWidth: Theme.fontSize * 46
    implicitHeight: Theme.fontSize * 46
    Component.onCompleted: read("", "", null)

    Keeper { id: gpgKeeper; script: "gpg.py" }
    Keeper { id: sshKeeper; script: "ssh.py" }
    Keeper { id: gpgWatch; script: "gpg.py" }
    Keeper { id: sshWatch; script: "ssh.py" }

    // What changed meanwhile shows when the window is come back to.
    Item { Window.onActiveChanged: if (Window.active) win.look() }

    flickable: steps.active ? steps.shown : panel

    SshSteps {
        id: steps
        anchors.fill: parent
        window: win
        pixels: win.pixels
        busy: win.busy
        ask: (request, then) => {
            win.turns++;
            sshKeeper.ask(request, then);
        }
        onFinished: (id, words) => {
            win.panel.takeFocus();
            if (id !== "")
                win.read(id, words, null);
        }
        onExporting: win.begin("export", win.subject)
    }

    FilePicker {
        parentWindow: win
        id: opening
        property string kind: "gpg"
        title: Actions.free[kind + ":look"].title
        onChosen: uri => win.ask(kind, { do: "look", path: Listing.pathOf(uri) }, answer => win.showFound(answer, ""))
    }

    FilePicker {
        parentWindow: win
        id: saving
        property string action
        property var key: null
        function about(action: string, key: var) {
            saving.action = action;
            saving.key = key;
            // An older backup is never replaced, so a name of its own is proposed.
            keeps = action === "backup";
            save("", Rules.fileName(key, action));
        }
        onChosen: uri => win.act(action, key, { path: Listing.pathOf(uri) })
    }

    Question {
        id: replacing
        parentWindow: win
        property var wish: null
        title: qsTr("Keys")
        text: wish ? qsTr("There is a file %1 already. Replace it?")
            .arg(Listing.shown(wish.more.path.replace(/^.*\//, ""))) : ""
        answer: qsTr("Replace")
        onAnswered: win.act(wish.action, wish.key, Object.assign({}, wish.more, { replace: true }))
    }

    Question {
        id: sure
        parentWindow: win
        property string action
        property var key: null
        // With "unbidden" nobody pressed anything for this question, so a Return may have been meant for something
        // else.
        function about(action: string, key: var, unbidden: bool) {
            sure.action = action;
            sure.key = key;
            returnAnswers = !unbidden;
            visible = true;
        }
        title: qsTr("Keys")
        text: key ? Actions.question(action, key, win.serverName, win.keys) : ""
        answer: key ? Actions.about(action, key).agrees ?? "" : ""
        onAnswered: win.goOn(action, key)
    }

    Question {
        id: deleting
        parentWindow: win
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
        parentWindow: win
        title: qsTr("Keys")
        text: qsTr("There is a key with this name and address already. Renewing that one is mostly better, as others " +
            "have it. Make another one?")
        answer: qsTr("Make another")
        onAnswered: win.make(true)
    }

    Question {
        id: taking
        parentWindow: win
        property var taken: []
        // Takes in some keys, after a question when that changes keys that are here or brings a secret part.
        function about(taken: var) {
            taking.taken = taken;
            text = Rules.beforeTaking(taken, win.date);
            if (text === "")
                win.take(taken, {});
            else
                visible = true;
        }
        title: qsTr("Keys")
        answer: qsTr("Take in")
        onAnswered: win.take(taken, {})
    }

    // What is offered for a key that is new here: a backup, and then the certificate that takes it back, or a password.
    Question {
        id: offer
        parentWindow: win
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
        text: key ? Actions.about(action, key)?.offered ?? "" : ""
        answer: action === "password" ? qsTr("Give it one...") : qsTr("Save...")
        onAnswered: win.goOn(action, key)
        onOthered: Qt.callLater(go)
    }

    panel {
        visible: !steps.active
        enabled: !steps.active
        wordLines: 5
        // While the file of a key is named there is room for the folders, the box and the buttons without these.
        label: view === "keys" && step !== "file" ? qsTr("Reminder") : ""
        on: settings.values.keyReminder
        searchable: view === "keys" && step !== "file" && !steps.active
        lines: view === "actions" ? [{ name: qsTr("Key"), detail: Rules.wholeName(subject) }]
            : view === "found" ? [{ name: place === "" ? qsTr("In the file") : qsTr("At the server"),
                detail: place === "" ? qsTr("Keys: %1").arg(found.length) : place }]
            : pressing.length > 0 ? [{ name: qsTr("Ending"),
                detail: qsTr("Your keys to renew: %1").arg(pressing.length) }] : []
        items: view === "actions" ? Actions.possible(subject)
                .map(action => ({ name: Actions.about(action, subject).name, value: action, marked: false }))
            : view === "found" ? found.map(key => keyItem(key, Rules.foundAs(key)))
            : keys.map(key => keyItem(key, Rules.detail(key, now, date)))
        deeds: view === "keys" ? free.map(action => ({ name: Actions.free[action].name, value: action, marked: false })) : []
        empty: known ? "" : trouble || qsTr("Reading...")
        wrong: !busy && (trouble !== "" || note === "" && step === "" && warned)
        words: busy ? (known ? qsTr("Working... If a password is needed, a window asks for it.") : "")
            : trouble || note || (questions[step]?.words
                ?? (chosenAction ? Actions.sentence(panel.chosen, subject, serverName, keys)
            : chosenFree ? chosenFree.says
            : chosen ? Rules.facts(chosen, now, date)
            : view === "actions" ? Rules.facts(subject, now, date)
            : warned ? qsTr("Others on this computer can change files in ~/.ssh, and so decide who logs in as you.")
            : known ? qsTr("Your GPG keys, those of others that you have taken in, and the SSH keys in ~/.ssh. With " +
                "the reminder on, the session tells you a month before one of yours ends.") : ""))
        asked: questions[step]?.asked ?? ""
        // Also a single one is shown when it is not ~/.ssh.
        choices: step === "file" && filing.folders.some((folder, at) => at > 0 || folder !== "")
            ? filing.folders.map(Rules.folderName) : []
        actions: buttons()
        onSwitched: on => win.trouble = settings.save({ keyReminder: on })
        onPicked: value => {
            if (win.busy)
                return;
            note = trouble = "";
            panel.chosen = value;
            step = view !== "keys" ? "" : { "gpg:make": "name", "gpg:find": "find", "ssh:make": "label" }[value] ?? "";
        }
        onActed: id => {
            if (id === "stop" || id === "back") {
                back();
            } else if (id === "choose") {
                subject = chosen;
                show("actions", Actions.possible(subject)[0]);
            } else if (id === "close") {
                shut({ do: "close", id: chosen.id }, qsTr("Nobody else can read the file of the key now. If " +
                    "somebody may have done so, renew it."));
            } else if (id === "enclose") {
                shut({ do: "enclose" }, qsTr("Nobody else can change files in ~/.ssh now."));
            } else if (id === "look" && panel.chosen === "ssh:admit") {
                steps.admit();
            } else if (id === "own") {
                begin(id, chosen);
            } else if (id === "do") {
                begin(panel.chosen, subject);
            } else if (id === "look") {
                opening.kind = panel.chosen.split(":")[0];
                opening.open("");
            } else if (id === "name") {
                person = panel.entry.trim();
                step = "address";
            } else if (id === "address") {
                make(false);
            } else if (id === "label") {
                const label = panel.entry.trim();
                ask("ssh", { do: "propose", label: label }, answer => askName(
                    { label: label, folders: answer.folders, shut: answer.shut },
                    answer.name));
            } else if (id === "file") {
                const where = { file: panel.entry.trim(), folder: filing.folders[panel.choice] ?? "" };
                if (filing.key)
                    take([filing.key], where);
                else
                    ask("ssh", Object.assign({ do: "make", name: filing.label }, where), answer => made(answer.id,
                        qsTr("The key is made. Give its public part to the computers and sites that you want to log " +
                            "in to."), "backup"));
            } else if (id === "find") {
                ask("gpg", { do: "find", text: panel.entry, server: server }, answer => showFound(answer, serverName));
            } else if (id === "take") {
                // A file of an SSH key is asked about with the name of its copy.
                if (chosen.kind === "ssh" && chosen.private && !chosen.here)
                    askName({ key: chosen, folders: chosen.folders, shut: chosen.shut }, chosen.copy);
                else
                    taking.about(place === "" ? [chosen, ...found.filter(key => key !== chosen)] : [chosen]);
            }
        }
    }
}
