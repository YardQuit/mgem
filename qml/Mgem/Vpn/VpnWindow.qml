// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Toolkit
import "VpnRules.js" as Rules

/*! The VPNs of the person: connecting them, what goes through them, and new ones from a file. */
ListWindow {
    id: win

    // What the list has: "vpns", or the "settings" of the one that is chosen.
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
    readonly property var chosen: vpns.find(view === "settings" ? subject : panel.chosen)
    readonly property var settings: view === "settings" && chosen
        ? Rules.settings(chosen, vpns.tailscale, Listing.shown) : []
    readonly property var setting: settings.find(one => one.id === panel.chosen) ?? null
    readonly property var question: vpns.question
    readonly property var asking: question ? vpns.find(question.uuid) : null

    // A question of NetworkManager's is about one VPN, and the window with it.
    onAskingChanged: {
        if (!asking)
            return;
        turnTo("vpns");
        panel.chosen = asking.uuid;
        trouble = question.again ? qsTr("That was not accepted.") : "";
    }
    // One can be removed while its settings are shown.
    onChosenChanged: if (view === "settings" && !chosen) show("vpns", "")

    function turnTo(what: string) {
        view = what;
        naming = connecting = false;
        note = trouble = "";
    }

    // Shows another list, with one of it chosen and lit.
    function show(what: string, value: string) {
        turnTo(what);
        panel.chosen = value;
        Qt.callLater(panel.reveal);
    }

    // Asks for something, forgetting what was said of the last thing. With a problem "then" is not called.
    function ask(what: string, more: var, then: var) {
        note = trouble = "";
        vpns.ask(what, more, answer => {
            if (answer.problem)
                trouble = Rules.refusal(answer, Listing.shown);
            else
                then?.(answer);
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
            show("vpns", subject);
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
        if (view === "settings")
            return [{ id: "back", name: qsTr("Back") }]
                .concat(setting ? { id: "set", name: setting.button, primary: true, off: vpns.busy } : []);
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
    implicitHeight: Theme.fontSize * 42

    Vpns {
        id: vpns
        onFailed: (uuid, reason) => {
            win.show("vpns", uuid);
            win.trouble = Rules.failure(reason);
        }
    }

    // An exit node can have been chosen while another window was in use.
    readonly property bool inUse: contentItem?.Window.active ?? false
    onInUseChanged: if (inUse && vpns.tailscale !== "") vpns.ask("exit", {}, () => {})

    FilePicker {
        id: opening
        title: qsTr("Choose a file for a VPN")
        onChosen: uri => win.ask("look", { path: Listing.pathOf(uri) }, answer => adding.about(answer))
    }

    Question {
        id: adding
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
        property var vpn: null
        title: qsTr("VPN")
        text: vpn ? Rules.removing(vpn) : ""
        answer: qsTr("Remove")
        onAnswered: win.ask("remove", { uuid: vpn.uuid }, () => win.show("vpns", ""))
    }

    panel {
        // Enough for all that VpnRules.facts can say at once, as what goes outside must not be cut off.
        wordLines: 11
        lines: view === "settings" && chosen ? [{ name: qsTr("VPN"), detail: chosen.shown }] : []
        items: view === "settings"
            ? settings.map(one => ({ name: one.name, value: one.id, detail: one.value, marked: false }))
            : vpns.list.map(vpn => ({ name: vpn.shown, value: vpn.uuid, detail: Rules.detail(vpn),
                marked: vpn.state === "up" })).concat(vpns.present
                    ? { name: qsTr("Import a file..."), value: importing, marked: false } : [])
        empty: vpns.known ? qsTr("NetworkManager does not answer.") : qsTr("Reading...")
        words: trouble || note || (question ? (asking?.keep ? qsTr("NetworkManager keeps it from now on.")
                : qsTr("It is used for this once, and kept nowhere."))
            : naming ? qsTr("The name that you have at the server. It is kept with the VPN.")
            : setting ? setting.says
            : panel.chosen === importing ? qsTr("A file for WireGuard, which ends in .conf, or for OpenVPN, in .ovpn " +
                "or .conf. Whoever runs the server gives it to you.") + (vpns.hasOpenvpn ? ""
                    : " " + qsTr("OpenVPN needs the package NetworkManager-openvpn, which is not installed."))
            : chosen ? Rules.facts(chosen, vpns.tailscale)
            : vpns.present ? qsTr("A VPN takes what this computer sends to a server first, encrypted.") : "")
        asked: question ? Rules.secretOf(question.secret) : naming ? qsTr("Username") : ""
        secret: question !== null
        actions: buttons()
        onPicked: value => {
            // While something is asked for, the window is about that.
            if (question)
                return;
            note = trouble = "";
            naming = connecting = false;
            panel.chosen = value;
        }
        onActed: id => {
            if (id === "back")
                back();
            else if (id === "answer")
                ask("answer", { text: panel.entry }, null);
            else if (id === "name") {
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
