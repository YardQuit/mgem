// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.System
import "FirewallRules.js" as Rules

/*! What other computers may reach on this one, through firewalld. A change holds now and for later. */
Scope {
    id: firewall

    readonly property alias on: daemon.on
    readonly property alias known: daemon.known
    readonly property alias present: daemon.present
    readonly property alias note: daemon.note
    readonly property bool busy: bus.busy || daemon.busy
    /*! The zone whose list this is. */
    property string zone
    /*! All zones in use, each with its \c name and what it \c uses. */
    property var zones: []
    /*! What the list does not show, as a sentence, or empty. */
    property string beyond
    /*! What can be allowed, as FirewallRules.items returns it. */
    property var items: []
    /*! What is known of the one that was last looked at: its \c value and what FirewallRules.reach returns. */
    property var reach: ({ value: "", ports: "", through: "", partly: false, more: false })
    /*! Why something was not done, or empty. */
    property string trouble

    property var settings: ({})
    readonly property string name: "org.fedoraproject.FirewallD1"
    readonly property string path: "/org/fedoraproject/FirewallD1"

    /*! Switches the whole firewall. */
    function set(on: bool) {
        trouble = "";
        daemon.set(on);
    }

    /*! Whether it was read what holds after a restart, for which firewalld wants a password. */
    property bool laterKnown: false

    /*!
        Reads everything again, with what holds after a restart when that is known or when it is
        \a wanted. What went wrong before is still said.
    */
    function read(wanted: bool) {
        const show = (chosen, active, services, now, later) => {
            zone = chosen;
            zones = Object.keys(active).sort().map(one => ({ name: one, uses: Rules.usesOf(active[one]) }));
            settings = now;
            laterKnown = later !== null;
            beyond = Rules.beyond(now, later);
            items = Rules.items(services, now, later ?? now);
        };
        ask(path, name, "getDefaultZone", "", [], ([usual]) =>
            ask(path, name + ".zone", "getActiveZones", "", [], ([active]) => {
                const chosen = Rules.zoneOf(usual, active);
                ask(path, name, "listServices", "", [], ([services]) =>
                    ask(path, name + ".zone", "getZoneSettings2", "s", [chosen], ([now]) => {
                        if (wanted || laterKnown)
                            later(chosen, place => ask(place, name + ".config.zone", "getSettings2", "", [], ([later]) =>
                                show(chosen, active, services, now, later)));
                        else
                            show(chosen, active, services, now, null);
                    }));
            }));
    }

    /*! Finds out which ports a service opens. */
    function look(value: string) {
        const what = Rules.parts(value);
        reach = { value: "", ports: "", through: "", partly: false, more: false };
        if (what?.kind === "Service")
            ask(path, name, "getServiceSettings2", "s", what.given, ([service]) =>
                reach = Object.assign({ value: value }, Rules.reach(service, settings)));
    }

    /*! Allows or closes one of \l items, by its value, now and for later. */
    function allow(value: string, allowed: bool) {
        const what = Rules.parts(value), verb = allowed ? "add" : "remove";
        if (!what || busy)
            return;
        trouble = "";
        const letters = "s".repeat(what.given.length), now = "s" + letters + (allowed ? "i" : "");
        // For later first: when that fails, nothing has changed.
        later(zone, place => ask(place, name + ".config.zone", verb + what.kind, letters, what.given, () =>
            ask(path, name + ".zone", verb + what.kind, now, [zone, ...what.given].concat(allowed ? [0] : []), () => read(true), reason => {
                trouble = qsTr("It is changed for after a restart, but not for now. %1").arg(reason);
                read(true);
            })));
    }

    // The place of a zone as it is kept.
    function later(zone: string, then: var) {
        ask(path + "/config", name + ".config", "getZoneByName", "s", [zone], ([place]) => then(place));
    }

    function ask(path: string, iface: string, method: string, signature: string, given: var, then: var, otherwise: var) {
        bus.call(name, path, iface, method, signature, given, (result, error) => {
            // What is so already is no failure.
            if (!error || /^(ALREADY_ENABLED|NOT_ENABLED)/.test(error.message)) {
                then(result ?? []);
                return;
            }
            const reason = /NotAuthorized|AccessDenied|InteractiveAuthorization/.test(error.name + error.message)
                ? qsTr("Without the password this cannot be done.") : error.message.split("\n")[0].slice(0, 200);
            if (otherwise)
                otherwise(reason);
            else
                trouble = reason;
        });
    }

    Bus { id: bus }

    Service {
        id: daemon
        name: "firewall"
        units: ["firewalld.service"]
        onLooked: {
            if (on)
                firewall.read(false);
            else
                firewall.items = [];
        }
        onTroubleChanged: firewall.trouble = trouble
    }
}
