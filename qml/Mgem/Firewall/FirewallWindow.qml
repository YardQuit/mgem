// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Toolkit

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

    title: qsTr("Firewall")

    Firewall { id: firewall }

    Question {
        id: leaving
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
            .concat([firewall.on ? firewall.beyond : "", firewall.note].filter(text => text !== "").map(text => ({ name: "", detail: text })))
        items: firewall.items
        empty: !firewall.known || firewall.busy ? qsTr("Reading...")
            : !firewall.present ? qsTr("firewalld is not installed.")
            : !firewall.on ? qsTr("The firewall is off.") : ""
        words: firewall.trouble || (!win.chosen
            ? (firewall.on ? (firewall.laterKnown ? qsTr("Other computers can reach what is allowed.")
                : qsTr("Other computers can reach what is allowed. This is how it is now; after a restart it can be another way.")) : "") : win.about)
        actions: firewall.trouble !== "" && firewall.on && firewall.items.length === 0
            ? [{ id: "read", name: qsTr("Try again"), primary: true }]
            : !win.chosen ? (firewall.on && !firewall.laterKnown && firewall.items.length > 0
                ? [{ id: "later", name: qsTr("After a restart..."), off: firewall.busy }] : []) : (win.chosen.now || win.chosen.later ? [{ id: "block", name: qsTr("Do not allow"), off: firewall.busy }] : [])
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
            firewall.look(value);
        }
        onActed: id => {
            if (id === "read" || id === "later") {
                firewall.trouble = "";
                firewall.read(id === "later");
            } else {
                firewall.allow(panel.chosen, id === "allow");
            }
        }
    }
}
