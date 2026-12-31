// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Ssh as Ssh
import Mgem.Toolkit
import "KeyRules.js" as Rules
import "StepRules.js" as Steps

/*!
    What the Keys window shows in place of its list while an SSH key is put on a computer, used for one or renamed, and
    while the keys that may log in here are looked at. It has a page at a time and asks the script through \l ask.
*/
Item {
    id: steps

    /*! The window that this is in. */
    required property var window
    /*! Asks ssh.py for something, and calls the second with the answer, whatever it is. */
    required property var ask
    /*! Whether the script is at work. */
    required property bool busy
    property PixelGrid pixels: PixelGrid {}

    /*! Whether there is anything to show. */
    readonly property bool active: page !== ""
    /*! Whether a question or a window for a file is open. */
    readonly property bool covered: meeting.visible || forgetting.visible || adding.visible || renaming.visible
        || taking.visible || opening.visible
    /*! Whether a program for another computer runs. */
    readonly property bool running: putter.running
    /*! What is shown, which scrolls where there is little room. */
    readonly property Flickable shown: listed ? list : sheet

    /*! It is over. Something was done with the key \a id, if there is one, so the list is to be read again. The
        \a words say what. */
    signal finished(id: string, words: string)
    /*! The public part of the key is to be saved. */
    signal exporting

    // "choose" and "typed" for the computer, "work" while the key is put there and for what came of it, "use",
    // "rename", "admitted" for the keys that may log in here, "add", or empty.
    property string page: ""
    readonly property bool listed: page === "choose" || page === "admitted"
    property var key: null
    property string trouble

    // The computers of the settings, and the account of the person here.
    property var computers: []
    property string account
    // The computer that the key goes to: its name, and where it is reached as far as that is known.
    property string name
    property var place: ({})
    // The page that the computer was chosen on.
    property string from
    readonly property string another: "+"
    readonly property var told: putter.told
    readonly property var outcome: told && told.state !== "unknown" ? Steps.outcome(told, name) : null

    /*! Begins with "put", "use" or "rename" for a key. */
    function begin(action: string, key: var) {
        steps.key = key;
        if (action === "rename")
            go("rename", [{ id: "file", name: qsTr("File name"), text: key.file.replace(/^.*\//, "") }]);
        else
            ask({ do: "computers" }, answer => {
                account = answer.account ?? "";
                computers = (answer.computers ?? [])
                    .map(one => Object.assign({}, one, { account: one.account || account }));
                if (action === "use") {
                    useFor("", { address: "", account: account, port: "" });
                } else {
                    go("choose", []);
                    list.chosen = computers[0]?.name ?? another;
                    list.reveal();
                }
                if (answer.problem)
                    trouble = Rules.refusal(answer.problem, answer);
            });
    }

    /*! Shows the keys that may log in here. */
    function admit() {
        key = null;
        go("admitted", []);
        list.chosen = "";
    }

    /*! Goes back a page, or ends what is being done. */
    function back() {
        const working = page === "work" && told === null;
        putter.stop();
        if (page === "work") {
            const now = from === "typed" ? typedFields(place) : [];
            go(from, now);
            if (from === "choose")
                list.chosen = name;
            if (working)
                trouble = Rules.fill(qsTr("Stopped. The key may be on %1 by now."), Rules.brief(name));
        } else if (page === "typed") {
            go("choose", []);
            list.chosen = another;
        } else if (page === "add") {
            admit();
        } else {
            close("", "");
        }
    }

    /*! Ends all of it. */
    function stop() {
        putter.stop();
        meeting.visible = forgetting.visible = false;
    }

    function close(id: string, words: string) {
        stop();
        page = "";
        finished(id, words);
    }

    function go(page: string, fields: var) {
        trouble = "";
        sheet.fields = fields;
        steps.page = page;
        if (listed) {
            list.hold();
            list.takeFocus();
        } else {
            sheet.begin();
        }
    }

    // Asks the script for something with the key, and says what was wrong. "then" is called when nothing was.
    function wish(request: var, then: var) {
        trouble = "";
        ask(Object.assign({ id: key.id }, request), answer => {
            if (answer.problem)
                trouble = Rules.refusal(answer.problem, answer);
            else
                then(answer);
        });
    }

    function typedFields(place: var): var {
        return [{ id: "address", name: qsTr("Address"), text: place.address ?? "" },
            { id: "account", name: qsTr("Account"), text: place.account ?? account },
            { id: "port", name: qsTr("Port"), text: place.port || "22" }];
    }

    function useFor(name: string, place: var) {
        steps.place = place;
        go("use", [{ id: "name", name: qsTr("Name"), text: name },
            { id: "address", name: qsTr("Address"), text: place.address },
            { id: "account", name: qsTr("Account"), text: place.account }]);
    }

    // Puts the key on a computer of the settings, or on one that was typed.
    function put(name: string, place: var, named: bool) {
        wish(Object.assign({ do: "aim" }, named ? { name: name } : place), answer => {
            from = page;
            steps.name = name;
            steps.place = place;
            putter.put(answer.aim);
            go("work", []);
        });
    }

    // The computer that the key is to be used for. The port of another address is not known to be the same.
    function computerTyped(): var {
        const typed = sheet.trimmed();
        return Object.assign(typed, { port: typed.address === place.address ? place.port ?? "" : "" });
    }

    function save(agreed: bool) {
        const typed = computerTyped();
        ask(Object.assign({ do: "use", id: key.id, agreed: agreed }, typed), answer => {
            if (answer.problem === "line")
                adding.visible = true;
            else if (answer.problem)
                trouble = Rules.refusal(answer.problem, answer);
            else
                close(key.id, Steps.used(typed, answer.but ?? {}));
        });
    }

    function act(id: string) {
        if (id === "back") {
            back();
        } else if (id === "done") {
            close(key.id, "");
        } else if (id === "again") {
            putter.answer("again");
            sheet.begin();
        } else if (id === "forget") {
            forgetting.visible = true;
        } else if (id === "export") {
            close("", "");
            exporting();
        } else if (id === "use") {
            useFor(from === "typed" ? Steps.proposed(name) : name, told);
        } else if (id === "go" && page === "choose") {
            if (list.chosen === another)
                go("typed", typedFields({}));
            else
                put(list.chosen, computers.find(one => one.name === list.chosen), true);
        } else if (id === "go" && page === "typed") {
            const typed = sheet.trimmed();
            put(typed.address, typed, false);
        } else if (id === "go" && page === "rename") {
            wish(Object.assign({ do: "renaming" }, sheet.trimmed()), answer => {
                renaming.file = sheet.trimmed().file;
                renaming.change = answer;
                renaming.visible = true;
            });
        } else if (id === "save") {
            trouble = "";
            save(false);
        } else if (id === "take") {
            taking.key = chosen;
            taking.visible = true;
        } else if (id === "new") {
            go("add", [{ id: "line", name: qsTr("Public key"), text: "" }]);
        } else if (id === "file") {
            opening.open("");
        } else if (id === "add") {
            login.item.awaited = login.item.seen.key;
            login.item.add(login.item.seen.line);
        }
    }

    Putter {
        id: putter
        onToldChanged: {
            if (!told)
                return;
            // Where the settings of SSH lead, which is not always where the list says.
            if (told.address)
                steps.place = { address: told.address, account: told.account, port: told.port };
            if (told.state === "unknown") {
                meeting.ask(told);
                return;
            }
            // The program has ended while a question of it was open.
            meeting.visible = forgetting.visible = false;
            sheet.begin();
        }
    }

    Loader {
        id: login
        active: steps.page === "admitted" || steps.page === "add"
        sourceComponent: Ssh.LoginKeys {
            // The key that is being added.
            property string awaited
            onFoundChanged: {
                if (awaited === "" || trouble !== "")
                    return;
                const key = awaited;
                awaited = "";
                steps.go("admitted", []);
                list.chosen = key;
                list.reveal();
            }
        }
    }
    readonly property var admitted: login.item?.found ?? { keys: [], odd: 0, more: false, account: "" }
    readonly property var chosen: page !== "admitted" ? null
        : admitted.keys.find(one => one.key === list.chosen) ?? null
    readonly property var seen: login.item?.seen ?? null

    readonly property var lines: page === "admitted" || page === "add"
        ? [{ name: qsTr("Here"),
                detail: admitted.account === "" ? "" : qsTr("Who may log in as %1").arg(admitted.account) },
            ...Ssh.KeyRules.notes(admitted).map(note => ({ name: "", detail: note }))]
        : key ? [{ name: qsTr("Key"), detail: Rules.wholeName(key) },
            ...page === "work" ? [{ name: qsTr("Computer"), detail: Steps.whole(name, place) }] : []] : []

    ListPanel {
        id: list
        anchors.fill: parent
        visible: steps.active && steps.listed
        enabled: visible
        pixels: steps.pixels
        wordLines: 5
        lines: steps.lines
        items: steps.page === "choose"
            ? steps.computers.map(one => ({ name: one.name, value: one.name, detail: Steps.where(one), marked: false }))
            : steps.admitted.keys.map(one => ({ name: Ssh.KeyRules.nameOf(one), value: one.key,
                detail: Ssh.KeyRules.detail(one), marked: false }))
        deeds: steps.page !== "choose" ? []
            : [{ name: qsTr("Another computer..."), value: steps.another, marked: false }]
        readonly property string problem: steps.trouble || (steps.page === "admitted" ? login.item?.trouble ?? "" : "")
        wrong: problem !== ""
        empty: problem || (login.item?.known ? qsTr("No key may log in here.") : qsTr("Reading..."))
        words: problem || (steps.page === "choose"
            ? chosen === steps.another ? qsTr("One that has no name in the settings of SSH. You type where it is.")
                : qsTr("The key is added there, so that it logs you in. The password of the account is needed once.")
            : steps.chosen ? Ssh.KeyRules.facts(steps.chosen)
            : qsTr("These keys log in to your account here from other computers, while remote login is on in " +
                "the window SSH."))
        actions: steps.page === "choose" ? [{ id: "back", name: qsTr("Back") },
                { id: "go", name: qsTr("Go on..."), primary: true, off: steps.busy || chosen === "" }]
            : [{ id: "back", name: qsTr("Back") },
                { id: "take", name: qsTr("Take away"), off: !steps.chosen || login.item?.busy },
                { id: "new", name: qsTr("Add..."), primary: true, off: !login.item?.known }]
        onPicked: value => {
            steps.trouble = "";
            chosen = value;
        }
        onActed: id => steps.act(id)
    }

    StepPanel {
        id: sheet
        anchors.fill: parent
        visible: steps.active && !steps.listed
        enabled: visible
        pixels: steps.pixels
        lines: steps.lines
        title: steps.page !== "work" ? "" : steps.outcome?.title ?? qsTr("Putting the key there...")
        wrong: steps.page === "work" ? steps.outcome?.wrong ?? false
            : steps.trouble !== "" || steps.page === "add" && (login.item?.trouble ?? "") !== ""
        words: {
            if (steps.page === "work")
                return steps.outcome?.words
                    ?? qsTr("Then the login is tried with this key. A window may ask for the password of the key.");
            if (steps.trouble !== "")
                return steps.trouble;
            if (steps.page === "typed")
                return qsTr("The password is asked for next, in a window of its own.");
            if (steps.page === "rename")
                return qsTr("Both files of the key get this name. The name in the public part stays.");
            if (steps.page === "use") {
                const typed = steps.computerTyped();
                return typed.name && typed.address && typed.account
                    ? Rules.fill(qsTr("Programs that use SSH then reach %1 by the name %2, with this key."),
                        Steps.where(typed), Rules.brief(typed.name))
                    : qsTr("Programs that use SSH then reach the computer by the name that you give it here, with " +
                        "this key.");
            }
            return login.item?.trouble || (steps.seen
                ? Rules.fill(qsTr("%1, %2\n%3\n\nWhoever has the secret part of this key can then log in as you."),
                    Ssh.KeyRules.nameOf(steps.seen), Ssh.KeyRules.kind(steps.seen), steps.seen.print)
                : qsTr("Paste the line of the other computer's file that ends with .pub."));
        }
        actions: {
            const cancel = { id: "back", name: qsTr("Cancel") }, typed = entries;
            const lacks = names => names.some(name => (typed[name] ?? "").trim() === "") || steps.busy;
            return steps.page === "work" ? steps.outcome?.actions ?? [{ id: "back", name: qsTr("Stop") }]
                : steps.page === "typed" ? [{ id: "back", name: qsTr("Back") },
                    { id: "go", name: qsTr("Go on..."), primary: true, off: lacks(["address", "account", "port"]) }]
                : steps.page === "use" ? [cancel,
                    { id: "save", name: qsTr("Save"), primary: true, off: lacks(["name", "address", "account"]) }]
                : steps.page === "rename" ? [cancel, { id: "go", name: qsTr("Go on..."), primary: true,
                    off: lacks(["file"]) || typed.file.trim() === steps.key?.file.replace(/^.*\//, "") }]
                : [cancel, { id: "file", name: qsTr("From a file...") },
                    { id: "add", name: qsTr("Add"), primary: true, off: !steps.seen || (login.item?.busy ?? true) }];
        }
        onEdited: {
            steps.trouble = "";
            const line = entries.line ?? "";
            if (steps.page === "add" && line !== steps.seen?.line)
                login.item.look(line);
        }
        onActed: id => steps.act(id)
    }

    FilePicker {
        id: opening
        parentWindow: steps.window
        title: qsTr("File with a public key")
        onChosen: uri => login.item.open(Listing.pathOf(uri))
    }

    // What was found in a file stands in the box, as if it had been pasted.
    Connections {
        target: login.item
        function onSeenChanged() {
            // What is bound to it may still have the one before.
            const seen = login.item.seen;
            if (seen && steps.page === "add" && sheet.entries.line.trim() !== seen.line)
                sheet.put("line", seen.line);
        }
    }

    component Asked: Question {
        parentWindow: steps.window
        title: qsTr("Keys")
        implicitWidth: pixels.snap(Theme.fontSize * 34)
    }

    // An unknown computer is trusted by hand and by nothing else.
    Asked {
        id: meeting
        property bool agreed: false
        function ask(told: var) {
            text = Steps.meeting(told, steps.name);
            agreed = false;
            visible = true;
        }
        careful: true
        answer: qsTr("They are the same")
        onAnswered: {
            agreed = true;
            putter.answer("same");
        }
        onVisibleChanged: if (!visible) Qt.callLater(refuse)
        function refuse() {
            if (!agreed && !visible && steps.told?.state === "unknown")
                steps.back();
        }
    }

    Asked {
        id: forgetting
        text: steps.told?.state === "changed" ? Steps.forgetting(steps.told, steps.name) : ""
        careful: true
        answer: qsTr("Forget it")
        onAnswered: {
            putter.answer("forget");
            sheet.begin();
        }
    }

    Asked {
        id: adding
        text: qsTr("~/.ssh/config needs one line at its top, once:\n\nInclude config_mgem\n\nIt reads the file where " +
            "what you set here is kept. What you have written stays as it is.")
        answer: qsTr("Put it in")
        onAnswered: steps.save(true)
    }

    Asked {
        id: renaming
        property string file
        property var change: null
        text: change ? Steps.renaming(change) : ""
        answer: qsTr("Rename")
        onAnswered: steps.wish({ do: "rename", file: file, mark: change.mark }, answer => steps.close(answer.id,
            qsTr("The key has its new name.")))
    }

    Asked {
        id: taking
        property var key: null
        readonly property bool last: key !== null && Ssh.KeyRules.isLast(key, steps.admitted)
        // Others can be there that let in only from some places, for a time, or to one command.
        readonly property bool alone: key !== null && steps.admitted.keys.every(one => one.key === key.key)
        text: !key ? "" : last ? (alone ? qsTr("%1 is the last key that may log in here.")
                : qsTr("%1 is the last key that may log in here without limits."))
                .replace("%1", () => Ssh.KeyRules.nameOf(key))
                + "\n\n" + qsTr("Without it, you need a password or this computer itself to get in. If it takes no " +
                "passwords over SSH, nobody gets in from outside.")
            : qsTr("Take away the key %1? Whoever has it cannot log in as you with it any more.")
                .replace("%1", () => Ssh.KeyRules.nameOf(key))
        careful: last
        answer: qsTr("Take away")
        onAnswered: login.item.remove(key.key)
    }
}
