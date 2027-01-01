// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Choosing
import Mgem.Files
import Mgem.Toolkit
import "VpnFields.js" as Fields
import "VpnRules.js" as Rules

/*! The VPNs of the person: connecting them, what goes through them, and new ones, from a file or made here. */
ListWindow {
    id: win

    // What the list has: "vpns", the "settings" of the one that is chosen, or the "fields" of one that is to be made.
    property string view: "vpns"
    // The VPN that the settings are of, by its uuid.
    property string subject
    // Whether the name for the server is typed now, and whether the VPN is to be connected with it.
    property bool naming: false
    property bool connecting: false
    // What was done last, and why something was not done.
    property string note
    property string trouble

    readonly property string importing: "+import"
    // What can be made, by what it is called in the list.
    readonly property var makings: ({ "+wireguard": "wireguard", "+openvpn": "openvpn" })
    // The kind of VPN that is to be made, what its fields have, and whether the rare ones are shown.
    property string making: "wireguard"
    property var values: ({})
    property bool whole: false
    // The field that a question of another VPN came at, to go back to when that is answered.
    property string left
    readonly property string more: "+more"
    readonly property string done: "+done"
    readonly property var fields: view === "fields" ? Fields.fields(making, values, whole) : []
    readonly property var field: fields.find(one => one.id === panel.chosen) ?? null
    readonly property bool typed: field !== null && !field.file && !field.options && !field.shown

    readonly property var chosen: vpns.find(view === "settings" ? subject : panel.chosen)
    readonly property var settings: view === "settings" && chosen
        ? Rules.settings(chosen, vpns.tailscale, Listing.shown) : []
    readonly property var setting: settings.find(one => one.id === panel.chosen) ?? null
    readonly property var question: vpns.question
    readonly property var asking: question ? vpns.find(question.uuid) : null

    // A question of NetworkManager's is about one VPN, and the window with it.
    onAskingChanged: {
        if (!asking) {
            if (left !== "") {
                const field = left;
                turnTo("fields");
                goTo(field);
            }
            return;
        }
        if (view === "fields")
            left = panel.chosen;
        turnTo("vpns");
        panel.chosen = asking.uuid;
        trouble = question.again ? qsTr("That was not accepted.") : "";
        panel.light();
    }
    // One can be removed while its settings are shown.
    onChosenChanged: if (view === "settings" && !chosen) show("vpns", "")

    // What is to be chosen once it is found.
    property string sought

    /*!
        Chooses the VPN with this uuid or name, now or when it is found. An empty text chooses nothing, and so does any
        while a new one is being typed or a password is asked for.
    */
    function choose(which: string) {
        sought = which;
        seek();
    }

    function seek() {
        const found = sought === "" ? null : vpns.find(sought) ?? vpns.list.find(vpn => vpn.name === sought);
        if (!found)
            return;
        sought = "";
        if (view !== "fields" && !question)
            show("vpns", found.uuid);
    }

    function turnTo(what: string) {
        view = what;
        naming = connecting = false;
        note = trouble = "";
        // What was typed has keys in it. It is kept only for as long as the fields are gone back to.
        if (what === "fields")
            left = "";
        else if (left === "")
            values = {};
    }

    // Shows another list, with one of it chosen and lit.
    function show(what: string, value: string) {
        turnTo(what);
        panel.chosen = value;
        Qt.callLater(panel.reveal);
    }

    // Asks for something, forgetting what was said of the last thing. With a problem "failed" is called in the place of
    // "then", if there is one.
    function ask(what: string, more: var, then: var, failed: var) {
        note = trouble = "";
        vpns.ask(what, more, answer => {
            if (answer.problem) {
                failed?.(answer);
                trouble = Rules.refusal(answer, Listing.shown);
            } else
                then?.(answer);
        });
    }

    function begin(kind: string) {
        making = kind;
        values = Fields.usual(kind);
        whole = false;
        turnTo("fields");
        goTo("name");
        if (kind === "wireguard")
            makeKey(null);
    }

    // Has the helper make a key, or take the one that was given, and shows the public one.
    function makeKey(secret: var) {
        fill("own", "");
        ask("key", { private: secret }, answer => fill("own", answer.text), () => {
            fill("private", "");
            whole = true;
            goTo("private");
        });
    }

    function fill(id: string, value: string) {
        values = Object.assign({}, values, { [id]: value });
    }

    // Goes to a field, with what it has in the box.
    function goTo(id: string) {
        panel.chosen = id;
        panel.entry = typed && !field.secret ? values[id] : "";
        panel.light();
    }

    function goOn() {
        const place = fields.findIndex(one => one.id === panel.chosen);
        goTo(fields[place + 1]?.id ?? done);
    }

    // Takes what was typed for a field, and goes to the next one.
    function take(text: string) {
        note = trouble = "";
        // An empty box for a secret leaves the one that was typed before.
        if (!field.secret || text !== "") {
            fill(field.id, text);
            if (field.id === "private")
                makeKey(text.trim());
        }
        if (trouble === "")
            goOn();
    }

    function make() {
        const missing = Fields.missing(making, values);
        if (missing) {
            whole = whole || (missing.rare ?? false);
            goTo(missing.id);
            trouble = qsTr("This is still to be filled in.");
            return;
        }
        const given = Object.assign({}, values);
        for (const left of ["name", "own", "private"])
            delete given[left];
        const kind = making;
        const added = answer => {
            show("vpns", answer.uuid);
            note = kind === "wireguard"
                ? qsTr("It is made. The server has to know this computer's public key before it answers. It is under " +
                    "Settings...") : qsTr("It is made.");
        };
        ask("make", { kind: kind, name: values.name, given: given }, found => ask("add", { name: found.name }, added),
            answer => {
                if (answer.problem !== "field")
                    return;
                whole = true;
                goTo(answer.part);
            });
    }

    // Connects a VPN, for which the name at the server has to be known first.
    function connect(vpn: var) {
        connecting = vpn.username === "";
        naming = connecting;
        if (!naming)
            ask("connect", { uuid: vpn.uuid }, null);
    }

    function set(one: var) {
        if (one.id === "username")
            naming = true;
        else if (one.id === "public")
            ask("public", { uuid: subject }, answer => {
                Quickshell.clipboardText = answer.text;
                note = qsTr("The public key is on the clipboard for as long as this window is open.");
            });
        else
            ask("change", Object.assign({ uuid: subject }, one.change), () => {
                if (chosen?.state === "up" && ["everything", "tailscale"].includes(one.id))
                    note = qsTr("It holds from the next time that the VPN is connected.");
            });
    }

    function back(): bool {
        if (question)
            vpns.ask("answer", { text: null }, () => {});
        else if (naming)
            naming = connecting = false;
        else if (view !== "vpns")
            show("vpns", view === "fields" ? "" : subject);
        else
            return false;
        return true;
    }

    function buttons(): var {
        if (question)
            return [{ id: "back", name: qsTr("Cancel") },
                { id: "answer", name: qsTr("Connect"), primary: true, off: panel.entry === "" }];
        if (naming)
            return [{ id: "back", name: qsTr("Cancel") },
                { id: "name", name: qsTr("Next"), primary: true, off: panel.entry.trim() === "" || vpns.busy }];
        if (view === "fields")
            return [{ id: "back", name: qsTr("Cancel") }].concat(
                panel.chosen === done ? { id: "make", name: qsTr("Make it"), primary: true, off: vpns.busy }
                : panel.chosen === more ? { id: "more", name: qsTr("Show them"), primary: true }
                : field?.shown ? { id: "copy", name: qsTr("Copy"), primary: true, off: values[field.id] === "" }
                : field?.file ? { id: "file", name: qsTr("Choose a file..."), primary: true }
                : field?.options ? field.options.map(([value, name]) => ({ id: "=" + value, name: name,
                    primary: values[field.id] === value }))
                : field ? { id: "take", name: qsTr("Next"), primary: true } : []);
        if (view === "settings")
            return [{ id: "back", name: qsTr("Back") }]
                .concat(setting ? { id: "set", name: setting.button, primary: true, off: vpns.busy } : []);
        if (panel.chosen in makings)
            return [{ id: "begin", name: qsTr("Begin..."), primary: true, off: vpns.busy }];
        if (panel.chosen === importing)
            return [{ id: "import", name: qsTr("Choose a file..."), primary: true, off: vpns.busy }];
        if (!chosen || chosen.foreign)
            return [];
        return [{ id: "remove", name: qsTr("Remove...") }].concat(
            chosen.kind !== "other" ? { id: "settings", name: qsTr("Settings...") } : [],
            chosen.state === "down" ? { id: "connect", name: qsTr("Connect"), primary: true, off: vpns.busy }
                : { id: "disconnect", name: chosen.state === "up" ? qsTr("Disconnect") : qsTr("Stop") });
    }

    title: qsTr("VPN")
    implicitWidth: Theme.fontSize * 42
    implicitHeight: Theme.fontSize * 45

    Vpns {
        id: vpns
        onListChanged: win.seek()
        onFailed: (uuid, reason) => {
            const why = Rules.failure(reason);
            // What is being typed stays.
            if (win.view === "fields" || win.left !== "") {
                win.trouble = qsTr("%1: %2").arg(vpns.find(uuid)?.shown ?? qsTr("VPN")).arg(why);
                return;
            }
            win.show("vpns", uuid);
            win.trouble = why;
        }
    }

    // An exit node can have been chosen while another window was in use.
    readonly property bool inUse: contentItem?.Window.active ?? false
    onInUseChanged: if (inUse && vpns.tailscale !== "") vpns.ask("exit", {}, () => {})

    FilePicker {
        parentWindow: win
        id: part
        title: qsTr("Choose a file for a VPN")
        onChosen: uri => {
            if (win.field?.file) {
                win.fill(win.field.id, Listing.pathOf(uri));
                win.goOn();
            }
        }
    }

    FilePicker {
        parentWindow: win
        id: opening
        title: qsTr("Choose a file for a VPN")
        onChosen: uri => win.ask("look", { path: Listing.pathOf(uri) }, answer => adding.about(answer))
    }

    Question {
        id: adding
        parentWindow: win
        property var found: null
        function about(found: var) {
            adding.found = found;
            visible = true;
        }
        title: qsTr("VPN")
        text: found ? Rules.adding(found, Listing.shown(found.name)) : ""
        answer: qsTr("Add")
        onAnswered: win.ask("add", { name: found.name }, answer => {
            win.show("vpns", answer.uuid);
            win.note = qsTr("It is added.");
        })
    }

    Question {
        id: removing
        parentWindow: win
        property var vpn: null
        title: qsTr("VPN")
        text: vpn ? Rules.removing(vpn) : ""
        answer: qsTr("Remove")
        onAnswered: win.ask("remove", { uuid: vpn.uuid }, () => win.show("vpns", ""))
    }

    panel {
        // Enough for all that VpnRules.facts can say at once, as what goes outside must not be cut off.
        wordLines: 11
        lines: view === "settings" && chosen ? [{ name: qsTr("VPN"), detail: chosen.shown }]
            : view === "fields" ? [{ name: qsTr("New VPN"), detail: Rules.kindOf(making) }] : []
        items: view === "settings"
            ? settings.map(one => ({ name: one.name, value: one.id, detail: one.value, marked: false }))
            : view === "fields" ? fields.map(one => ({ name: one.name, value: one.id,
                    detail: Fields.valueOf(one, values, Listing.shown), marked: false }))
            : vpns.list.map(vpn => ({ name: vpn.shown, value: vpn.uuid, detail: Rules.detail(vpn),
                marked: vpn.state === "up" }))
        deeds: view === "settings" ? []
            : view === "fields" ? [].concat(whole ? [] : { name: qsTr("More, which few need..."), value: more, marked: false },
                { name: qsTr("Make the VPN"), value: done, marked: false })
            : !vpns.present ? []
            : [{ name: qsTr("Import a file..."), value: importing, marked: false },
                { name: qsTr("New for WireGuard..."), value: "+wireguard", marked: false }].concat(vpns.hasOpenvpn
                    ? { name: qsTr("New for OpenVPN..."), value: "+openvpn", marked: false } : [])
        empty: vpns.known ? qsTr("NetworkManager does not answer.") : qsTr("Reading...")
        wrong: trouble !== ""
        words: trouble || note || (question ? (asking?.keep ? qsTr("%1: NetworkManager keeps it from now on.")
                : qsTr("%1: it is used for this once, and kept nowhere.")).arg(Rules.secretOf(question.secret))
            : naming ? qsTr("The name that you have at the server. It is kept with the VPN.")
            : setting ? setting.says
            : view === "fields" ? (field ? field.says : panel.chosen === more
                    ? qsTr("Things that whoever runs the server tells you if they are needed.")
                    : qsTr("It is made for you alone, and does not connect by itself."))
            : panel.chosen in makings ? qsTr("Makes a VPN from what whoever runs the server tells you. If you were " +
                "given a file, import that.")
            : panel.chosen === importing ? qsTr("A file for WireGuard, which ends in .conf, or for OpenVPN, in .ovpn " +
                "or .conf. Whoever runs the server gives it to you.") + (vpns.hasOpenvpn ? ""
                    : " " + qsTr("OpenVPN needs the package NetworkManager-openvpn, which is not installed."))
            : chosen ? Rules.facts(chosen, vpns.tailscale)
            : vpns.present ? qsTr("A VPN takes what this computer sends to a server first, encrypted.") : "")
        asked: question ? Rules.secretOf(question.secret) : naming ? qsTr("Username")
            : typed ? field.name : ""
        secret: question !== null || (field?.secret ?? false)
        pasting: question === null
        actions: buttons()
        onPicked: value => {
            win.sought = "";
            // While something is asked for, the window is about that.
            if (question)
                return;
            note = trouble = "";
            naming = connecting = false;
            if (view === "fields")
                goTo(value);
            else
                panel.chosen = value;
        }
        onActed: id => {
            if (id === "back")
                back();
            else if (id === "answer")
                ask("answer", { text: panel.entry }, null);
            else if (id === "begin")
                begin(makings[panel.chosen]);
            else if (id === "take")
                take(panel.entry);
            else if (id === "make")
                make();
            else if (id === "file")
                part.open("");
            else if (id === "more") {
                const first = fields.length;
                whole = true;
                goTo(fields[first].id);
            } else if (id === "copy") {
                Quickshell.clipboardText = values[field.id];
                note = qsTr("It is on the clipboard for as long as this window is open.");
            } else if (id.startsWith("=")) {
                fill(field.id, id.slice(1));
                goOn();
            } else if (id === "name") {
                const vpn = chosen, then = connecting;
                ask("change", { uuid: vpn.uuid, username: panel.entry }, () => {
                    naming = connecting = false;
                    if (then)
                        ask("connect", { uuid: vpn.uuid }, null);
                });
            } else if (id === "set")
                set(setting);
            else if (id === "import")
                opening.open("");
            else if (id === "settings") {
                subject = chosen.uuid;
                show("settings", "autoconnect");
            } else if (id === "remove") {
                removing.vpn = chosen;
                removing.visible = true;
            } else if (id === "connect") {
                connect(chosen);
            } else {
                ask(id, { uuid: chosen.uuid }, null);
            }
        }
    }
}
