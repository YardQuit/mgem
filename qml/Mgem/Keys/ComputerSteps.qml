// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit
import "KeyRules.js" as Rules
import "StepRules.js" as Steps

/*!
    The steps to do something on another computer by mgem-put-key: which computer, whether its fingerprint is the right
    one, and what came of it. The computers are those that the settings of SSH name, or one that is typed. It fills the
    place that it is given, and shows a page at a time.
*/
Item {
    id: steps

    /*! The window that this is in, and what its questions are called. */
    required property var window
    required property string title
    /*! Asks ssh.py for something, and calls the second with the answer, whatever it is. */
    required property var ask
    /*! Whether the script is at work. */
    required property bool busy
    /*! What is to be done, as ssh.py wants it for "aim" besides the computer. */
    required property var errand
    /*!
        What is said of it, or null before it is known: the \c lines at the top, the words \c choose for the choice of a
        computer, the \c button that begins it, where that is not "Go on...", and three functions. \c working(stage)
        returns the \c title and the \c words while it runs, where the stage is "login", "reached" or "agreed".
        \c outcome(told, name) returns what StepRules.outcome does, and \c stopped(stage, name) what is said after it
        was stopped.
    */
    required property var says
    property PixelGrid pixels: PixelGrid {}
    /*! Closes the window, for a button "Close" after those of a page, as ButtonRow has it. */
    property var closing: null

    /*! Whether there is anything to show. */
    readonly property bool active: page !== ""
    /*! Whether a question is open. */
    readonly property bool covered: meeting.visible || forgetting.visible
    /*! Whether a program for the other computer runs. */
    readonly property bool running: putter.running
    /*! What is shown, which scrolls where there is little room. */
    readonly property Flickable shown: page === "choose" ? list : sheet
    /*! What the computer is called, whether it was typed, and what it has come to there, as Putter has it. */
    property string name
    readonly property bool typed: from === "typed"
    readonly property var told: putter.told

    /*! The person went back from the first page, and nothing is shown any more. */
    signal gone
    /*! A button was pressed that this does not know: one of an \c outcome. */
    signal acted(id: string)

    // "choose" and "typed" for the computer, "work" while something is done there and for what came of it, or empty.
    property string page: ""
    // The page that the computer was chosen on.
    property string from
    property string trouble
    // The computers of the settings, and the account of the person here.
    property var computers: []
    property string account
    // Where the computer is reached, as far as that is known.
    property var place: ({})
    // How far the work is.
    property string stage: "login"
    readonly property string another: "+"
    readonly property var outcome: told && told.state !== "unknown" ? says.outcome(told, name) : null
    readonly property string button: says?.button ?? qsTr("Go on...")

    visible: active

    /*! Begins with the choice of a computer. */
    function begin() {
        ask({ do: "computers" }, answer => {
            account = answer.account ?? "";
            computers = (answer.computers ?? [])
                .map(one => Object.assign({}, one, { account: one.account || account }));
            go("choose", []);
            list.chosen = computers[0]?.name ?? another;
            list.reveal();
            if (answer.problem)
                trouble = Rules.refusal(answer.problem, answer);
        });
    }

    /*! Goes back a page, and ends what is being done. */
    function back() {
        const working = page === "work" && told === null;
        putter.stop();
        if (page === "work") {
            go(from, typed ? typedFields(place) : []);
            if (!typed)
                list.chosen = name;
            if (working)
                trouble = says.stopped(stage, name);
        } else if (page === "typed") {
            go("choose", []);
            list.chosen = another;
        } else {
            stop();
            gone();
        }
    }

    /*! Ends all of it, and shows nothing any more. */
    function stop() {
        putter.stop();
        meeting.visible = forgetting.visible = false;
        page = "";
    }

    function go(page: string, fields: var) {
        trouble = "";
        sheet.fields = fields;
        steps.page = page;
        if (page === "choose") {
            list.hold();
            list.takeFocus();
        } else {
            sheet.begin();
        }
    }

    function typedFields(place: var): var {
        return [{ id: "address", name: qsTr("Address"), text: place.address ?? "" },
            { id: "account", name: qsTr("Account"), text: place.account ?? account },
            { id: "port", name: qsTr("Port"), text: place.port || "22" }];
    }

    // Goes to a computer of the settings, or to one that was typed.
    function reach(name: string, place: var, named: bool) {
        trouble = "";
        ask(Object.assign({ do: "aim" }, errand, named ? { name: name } : place), answer => {
            if (answer.problem) {
                trouble = Rules.refusal(answer.problem, answer);
                return;
            }
            from = page;
            steps.name = name;
            steps.place = place;
            stage = "login";
            putter.put(answer.aim);
            go("work", []);
        });
    }

    function act(id: string) {
        if (id === "back") {
            back();
        } else if (id === "again" || id === "yes") {
            stage = id === "yes" ? "agreed" : "login";
            putter.answer(id);
            sheet.begin();
        } else if (id === "forget") {
            forgetting.visible = true;
        } else if (id === "go" && page === "typed") {
            const typed = sheet.trimmed();
            reach(typed.address, typed, false);
        } else if (id === "go" && list.chosen === another) {
            go("typed", typedFields({}));
        } else if (id === "go") {
            reach(list.chosen, computers.find(one => one.name === list.chosen), true);
        } else {
            acted(id);
        }
    }

    Putter {
        id: putter
        onReached: steps.stage = "reached"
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

    ListPanel {
        id: list
        anchors.fill: parent
        visible: steps.page === "choose"
        enabled: visible
        pixels: steps.pixels
        closing: steps.closing
        wordLines: 5
        lines: steps.says?.lines ?? []
        items: steps.computers.map(one => ({ name: one.name, value: one.name, detail: Steps.where(one),
            marked: false }))
        deeds: [{ name: qsTr("Another computer..."), value: steps.another, marked: false }]
        wrong: steps.trouble !== ""
        empty: steps.trouble
        words: steps.trouble || (chosen === steps.another
            ? qsTr("One that has no name in the settings of SSH. You type where it is.") : steps.says?.choose ?? "")
        actions: [{ id: "back", name: qsTr("Back") },
            { id: "go", name: chosen === steps.another ? qsTr("Go on...") : steps.button, primary: true,
                off: steps.busy || chosen === "" }]
        onPicked: value => {
            steps.trouble = "";
            chosen = value;
        }
        onActed: id => steps.act(id)
    }

    StepPanel {
        id: sheet
        anchors.fill: parent
        visible: steps.active && steps.page !== "choose"
        enabled: visible
        pixels: steps.pixels
        closing: steps.closing
        readonly property var now: steps.page !== "work" ? null : steps.outcome ?? steps.says.working(steps.stage)
        lines: [...steps.says?.lines ?? [], ...steps.page === "work"
            ? [{ name: qsTr("Computer"), detail: Steps.whole(steps.name, steps.place) }] : []]
        title: now?.title ?? ""
        wrong: now ? now.wrong ?? false : steps.trouble !== ""
        quoted: now?.quoted ?? ""
        words: now?.words ?? (steps.trouble || qsTr("The password is asked for next, in a window of its own."))
        actions: now ? now.actions ?? [{ id: "back", name: qsTr("Stop") }]
            : [{ id: "back", name: qsTr("Back") }, { id: "go", name: steps.button, primary: true,
                off: steps.busy || ["address", "account", "port"].some(one => (entries[one] ?? "").trim() === "") }]
        onEdited: steps.trouble = ""
        onActed: id => steps.act(id)
    }

    component Asked: Question {
        parentWindow: steps.window
        title: steps.title
        careful: true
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
        answer: qsTr("Forget it")
        onAnswered: {
            putter.answer("forget");
            sheet.begin();
        }
    }
}
