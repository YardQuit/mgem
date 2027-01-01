// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Toolkit
import "FirewallRules.js" as Rules

/*! What other computers may reach on this one. A change is made at once. */
ListWindow {
    id: win

    readonly property var chosen: firewall.items.find(item => item.value === panel.chosen) ?? null

    // What a service opens is not to be seen from its name.
    readonly property string about: {
        const known = firewall.reach.value === panel.chosen ? firewall.reach : null;
        return !known ? "" : [
            known.through === "" ? "" : known.partly ? qsTr("Partly open in any case, by port %1.").arg(known.through)
                : qsTr("Open in any case, by port %1.").arg(known.through),
            known.more ? qsTr("It opens more than ports.") : "",
            known.ports !== "" ? qsTr("Ports %1.").arg(known.ports) : ""].filter(text => text !== "").join(" ");
    }

    // Whether the list has the zones, to choose one from.
    property bool zoning: false
    readonly property string zone: zoning ? panel.chosen : ""
    readonly property var glance: zone !== "" && firewall.glance.name === zone ? firewall.glance : null

    function showZones(on: bool) {
        firewall.trouble = "";
        zoning = on;
        panel.chosen = "";
    }

    function back(): bool {
        if (!zoning)
            return panel.endSearch();
        showZones(false);
        return true;
    }

    // Gives a zone to a network, or to all that have none of their own when that is null.
    function give(zone: string, network: var) {
        showZones(false);
        if (network)
            firewall.setZone(zone, network);
        else
            firewall.setUsual(zone);
    }

    title: qsTr("Firewall")

    Firewall { id: firewall }

    Question {
        id: opening
        parentWindow: win
        // As they were when it was asked, whatever happens in the window meanwhile.
        property string zone
        property var network: null
        title: qsTr("Firewall")
        answer: qsTr("Use it")
        onAnswered: win.give(zone, network)

        function ask(zone: string, open: bool, network: var) {
            opening.zone = zone;
            opening.network = network;
            text = [open ? qsTr("The zone %1 is wide open: other computers can reach most programs that listen.").arg(Listing.shown(zone)) : "",
                network ? qsTr("Use it for the network %1?").arg(Listing.shown(network.name))
                    : qsTr("Use %1 for all networks that have no zone of their own? What was changed only until a restart is then undone.")
                        .arg(Listing.shown(zone))].filter(part => part).join(" ");
            visible = true;
        }
    }

    // Switched off, there is no zone to choose.
    readonly property bool on: firewall.on
    onOnChanged: if (!on) { zoning = false; panel.chosen = ""; }

    Question {
        id: leaving
        parentWindow: win
        title: qsTr("Firewall")
        text: qsTr("Without the firewall other computers on the network can reach every program that listens. Switch it off?")
        answer: qsTr("Switch off")
        onAnswered: firewall.set(false)
    }

    panel {
        label: qsTr("Firewall")
        on: firewall.on
        switchable: firewall.known && firewall.present && !firewall.busy
        lines: (!firewall.on ? [] : firewall.zones.map(one => ({ name: one.name === firewall.zone ? qsTr("Zone") : qsTr("Other zone"),
                detail: Listing.shown(one.name + (one.uses !== "" ? " (" + one.uses + ")" : "")) })))
            .concat(firewall.on && firewall.network ? [{ name: qsTr("Network"), detail: Listing.shown(firewall.network.name) }] : [])
            .concat([firewall.on ? firewall.beyond : "", firewall.note].filter(text => text !== "").map(text => ({ name: "", detail: text })))
        items: win.zoning ? Rules.zoneItems(firewall.allZones, firewall.zone, firewall.usual) : firewall.items
        empty: !firewall.known || firewall.busy ? qsTr("Reading...")
            : !firewall.present ? qsTr("firewalld is not installed.")
            : !firewall.on ? qsTr("The firewall is off.") : ""
        wrong: firewall.trouble !== ""
        words: firewall.trouble || (win.zoning ? win.glance?.words ?? (win.zone === "" ? qsTr("A network keeps the zone it is given. The usual zone is for those that have none of their own.") : "") : !win.chosen
            ? (firewall.on ? (firewall.laterKnown ? qsTr("Other computers can reach what is allowed.")
                : qsTr("Other computers can reach what is allowed. This is how it is now; after a restart it can be another way.")) : "") : win.about)
        actions: firewall.trouble !== "" && firewall.on && firewall.items.length === 0
            ? [{ id: "read", name: qsTr("Try again"), primary: true }]
            : win.zoning ? [{ id: "back", name: qsTr("Back") },
                { id: "usual", name: qsTr("As the usual zone"), off: firewall.busy || !win.glance || win.zone === firewall.usual }]
                .concat(firewall.network ? [{ id: "network", name: qsTr("For this network"), primary: true, off: firewall.busy || !win.glance }] : [])
            : !win.chosen ? (firewall.on && !firewall.laterKnown && firewall.items.length > 0
                ? [{ id: "later", name: qsTr("After a restart..."), off: firewall.busy }] : [])
                .concat(firewall.on && firewall.allZones.length > 0 ? [{ id: "zones", name: qsTr("Change zone..."), off: firewall.busy }] : []) : (win.chosen.now || win.chosen.later ? [{ id: "block", name: qsTr("Do not allow"), off: firewall.busy }] : [])
                .concat(win.chosen.now && win.chosen.later ? [] : [{ id: "allow", name: qsTr("Allow"), primary: true, off: firewall.busy }])
        onSwitched: on => {
            if (on)
                firewall.set(true);
            else if (firewall.on || firewall.note !== "")
                leaving.visible = true;
        }
        onPicked: value => {
            firewall.trouble = "";
            panel.chosen = value;
            if (win.zoning)
                firewall.lookAt(value);
            else
                firewall.look(value);
        }
        onActed: id => {
            if (id === "read" || id === "later") {
                firewall.trouble = "";
                if (id === "later")
                    firewall.readLater();
                else
                    firewall.read();
            } else if (id === "zones" || id === "back") {
                win.showZones(id === "zones");
            } else if (win.zoning && (id === "usual" || win.glance.open)) {
                opening.ask(win.zone, win.glance.open, id === "usual" ? null : firewall.network);
            } else if (win.zoning) {
                win.give(win.zone, firewall.network);
            } else {
                firewall.allow(panel.chosen, id === "allow");
            }
        }
    }
}
