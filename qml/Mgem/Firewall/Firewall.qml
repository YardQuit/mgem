// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.System
import "FirewallRules.js" as Rules

/*! What other computers may reach on this one, through firewalld. A change holds now and for later. */
Scope {
    id: firewall

    readonly property alias on: daemon.on
    readonly property alias known: daemon.known
    readonly property alias present: daemon.present
    readonly property alias note: daemon.note
    readonly property bool busy: bus.busy || daemon.busy || networks.running || zoning.running
    /*! The zone whose list this is. */
    property string zone
    /*! All zones in use, each with its \c name and what it \c uses. */
    property var zones: []
    /*! The zone of all networks that have none of their own. */
    property string usual
    /*! The names of all zones there are. */
    property var allZones: []
    /*! The network the computer is on, as FirewallRules.network returns it, or null. */
    property var network: null
    /*! What a zone lets in that was looked at: its \c name, sentences \c words, and whether it is \c open to nearly everything. */
    property var glance: ({ name: "", words: "", open: false })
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
        networks.wanted = wanted;
        networks.running = true;
    }

    function readZones(wanted: bool) {
        const show = (chosen, active, services, now, later) => {
            zone = chosen;
            zones = Object.keys(active).sort((a, b) => (b === chosen) - (a === chosen) || (a < b ? -1 : 1)).map(one => ({ name: one, uses: Rules.usesOf(active[one]) }));
            settings = now;
            laterKnown = later !== null;
            beyond = Rules.beyond(now, later);
            items = Rules.items(services, now, later ?? now);
            checkZone();
        };
        ask(path, name, "getDefaultZone", "", [], ([usual]) =>
            ask(path, name + ".zone", "getActiveZones", "", [], ([active]) => {
                const chosen = Rules.zoneOf(usual, active, network?.device);
                firewall.usual = usual;
                ask(path, name + ".zone", "getZones", "", [], ([all]) => allZones = all);
                ask(path, name, "listServices", "", [], ([services]) =>
                    ask(path, name + ".zone", "getZoneSettings2", "s", [chosen], ([now]) => {
                        if (wanted || laterKnown)
                            readLater(chosen, later => show(chosen, active, services, now, later));
                        else
                            show(chosen, active, services, now, null);
                    }));
            }));
    }

    // Hands on null when it cannot be read; what holds now is shown all the same.
    function readLater(zone: string, then: var) {
        const failed = reason => {
            trouble = reason;
            then(null);
        };
        later(zone, place => ask(place, name + ".config.zone", "getSettings2", "", [], ([found]) => then(found), failed), failed);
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

    /*! Finds out what a zone lets in. */
    function lookAt(zone: string) {
        glance = { name: "", words: "", open: false };
        ask(path, name + ".zone", "getZoneSettings2", "s", [zone], ([found]) =>
            glance = { name: zone, words: Rules.allows(found), open: Rules.openings(found).length > 0 });
    }

    /*! Gives a network, as \l network has it, a zone, now and each time the computer is on it. */
    function setZone(zone: string, network: var) {
        if (!mayChange(zone))
            return;
        zoning.uuid = network.uuid;
        zoning.zone = zone;
        zoning.command = ["nmcli", "connection", "modify", "uuid", network.uuid, "connection.zone", zone];
        zoning.running = true;
    }

    function mayChange(zone: string): bool {
        const may = !busy && allZones.includes(zone);
        trouble = may ? "" : qsTr("The zone was not changed. Try it once more.");
        return may;
    }

    /*! Has all networks without a zone of their own use this one. firewalld then forgets what was only for now. */
    function setUsual(zone: string) {
        if (mayChange(zone))
            ask(path, name, "setDefaultZone", "s", [zone], () => read(false), reason => {
                // It can have been written before something failed.
                trouble = reason;
                read(false);
            });
    }

    // NetworkManager knows the networks and tells firewalld their zones. Without it there are only the usual zone's.
    Process {
        id: networks
        property bool wanted: false
        property int code: 0
        command: ["sh", "-c", "cat /proc/net/route; echo; exec nmcli --terse --fields UUID,TYPE,DEVICE,NAME connection show --active"]
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector { id: found }
        onExited: code => networks.code = code
        onRunningChanged: {
            if (running)
                return;
            firewall.network = code === 0 ? Rules.network(found.text) : null;
            // 127 is no nmcli, 8 no NetworkManager: then there is only the usual zone.
            if (![0, 8, 127].includes(code))
                firewall.trouble = qsTr("The network could not be read.");
            firewall.readZones(wanted);
        }
    }

    Process {
        id: zoning
        property int code: 1
        property string uuid
        // The zone that is still to be seen in use, or empty.
        property string zone
        stderr: StdioCollector { id: complaint }
        onExited: code => zoning.code = code
        onRunningChanged: {
            if (running)
                return;
            if (code !== 0) {
                zone = "";
                firewall.trouble = /privilege|authoriz/i.test(complaint.text) ? qsTr("Without the password this cannot be done.")
                    : qsTr("The zone was not changed. %1").arg(complaint.text.split("\n")[0].slice(0, 200));
            }
            settled.tries = 0;
            settled.start();
        }
    }

    // NetworkManager tells firewalld a moment later, and not at all when the network was changed otherwise since
    // it was connected.
    Timer {
        id: settled
        property int tries: 0
        interval: 500 + 1000 * tries
        onTriggered: firewall.read(false)
    }

    function checkZone() {
        if (zoning.zone === "" || network?.uuid !== zoning.uuid || zone === zoning.zone) {
            zoning.zone = "";
        } else if (settled.tries === 0) {
            settled.tries = 1;
            settled.start();
        } else {
            zoning.zone = "";
            trouble = qsTr("The network has the zone from the next time it is connected.");
        }
    }

    // The place of a zone as it is kept.
    function later(zone: string, then: var, otherwise: var) {
        ask(path + "/config", name + ".config", "getZoneByName", "s", [zone], ([place]) => then(place), otherwise);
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
