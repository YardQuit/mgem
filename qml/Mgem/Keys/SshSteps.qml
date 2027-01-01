// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Choosing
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
    readonly property bool active: page !== "" || computer.active
    /*! Whether a question or a window for a file is open. */
    readonly property bool covered: computer.covered || adding.visible || renaming.visible || taking.visible
        || opening.visible
    /*! Whether a program for another computer runs. */
    readonly property bool running: computer.running
    /*! What is shown, which scrolls where there is little room. */
    readonly property Flickable shown: computer.active ? computer.shown : listed ? list : sheet

    /*! It is over. Something was done with the key \a id, if there is one, so the list is to be read again. The
        \a words say what. */
    signal finished(id: string, words: string)
    /*! The public part of the key is to be saved. */
    signal exporting

    // "use", "rename", "admitted" for the keys that may log in here, "add", or empty, also while the key is put on a
    // computer.
    property string page: ""
    readonly property bool listed: page === "admitted"
    property var key: null
    property string trouble

    // The computer that the key is to be used for, as far as it is known.
    property var place: ({})

    /*! Begins with "put", "use" or "rename" for a key. */
    function begin(action: string, key: var) {
        steps.key = key;
        if (action === "rename")
            go("rename", [{ id: "file", name: qsTr("File name"), text: key.file.replace(/^.*\//, "") }]);
        else if (action === "put")
            computer.begin();
        else
            ask({ do: "computers" }, answer => {
                useFor("", { address: "", account: answer.account ?? "", port: "" });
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
        if (computer.active)
            computer.back();
        else if (page === "add")
            admit();
        else
            close("", "");
    }

    /*! Ends all of it. */
    function stop() {
        computer.stop();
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

    function useFor(name: string, place: var) {
        steps.place = place;
        go("use", [{ id: "name", name: qsTr("Name"), text: name },
            { id: "address", name: qsTr("Address"), text: place.address },
            { id: "account", name: qsTr("Account"), text: place.account }]);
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

    ComputerSteps {
        id: computer
        anchors.fill: parent
        window: steps.window
        closing: () => steps.window.finished()
        ask: steps.ask
        busy: steps.busy
        pixels: steps.pixels
        title: qsTr("Keys")
        errand: ({ id: steps.key?.id })
        says: steps.key ? Steps.putting(steps.key) : null
        onGone: steps.close("", "")
        onActed: id => {
            if (id === "done") {
                steps.close(steps.key.id, "");
            } else if (id === "export") {
                steps.close("", "");
                steps.exporting();
            } else if (id === "use") {
                const where = told;
                stop();
                steps.useFor(typed ? Steps.proposed(name) : name, where);
            }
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
        : key ? [{ name: qsTr("Key"), detail: Rules.wholeName(key) }] : []

    ListPanel {
        id: list
        anchors.fill: parent
        visible: !computer.active && steps.listed
        enabled: visible
        pixels: steps.pixels
        closing: () => steps.window.finished()
        wordLines: 5
        lines: steps.lines
        items: steps.admitted.keys.map(one => ({ name: Ssh.KeyRules.nameOf(one), value: one.key,
            detail: Ssh.KeyRules.detail(one), marked: false }))
        readonly property string problem: steps.trouble || (steps.page === "admitted" ? login.item?.trouble ?? "" : "")
        wrong: problem !== ""
        empty: problem || (login.item?.known ? qsTr("No key may log in here.") : qsTr("Reading..."))
        words: problem || (steps.chosen ? Ssh.KeyRules.facts(steps.chosen)
            : qsTr("These keys log in to your account here from other computers, while remote login is on in " +
                "the window SSH."))
        actions: [{ id: "back", name: qsTr("Back") },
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
        visible: !computer.active && steps.page !== "" && !steps.listed
        enabled: visible
        pixels: steps.pixels
        closing: () => steps.window.finished()
        lines: steps.lines
        wrong: steps.trouble !== "" || steps.page === "add" && (login.item?.trouble ?? "") !== ""
        words: {
            if (steps.trouble !== "")
                return steps.trouble;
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
            return steps.page === "use" ? [cancel,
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
