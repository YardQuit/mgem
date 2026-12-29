// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Vpn

TestCase {
    name: "Vpn"

    function vpn(name, changes) {
        return Object.assign({ uuid: name, name, kind: "wireguard", state: "down", foreign: false, autoconnect: false,
            everything: true, carries: [true, true], stops: [true, true], dns: true, inside: true, login: false,
            keep: false, username: null, apart: false, named: false, silent: false }, changes);
    }

    function test_order() {
        const sorted = VpnRules.sorted([vpn("zoo"), vpn("Attic"), vpn("used", { state: "up" }),
                                        vpn("begun", { state: "changing" })]);
        compare(sorted.map(one => one.name), ["begun", "used", "Attic", "zoo"]);
        compare(VpnRules.detail(vpn("a", { state: "up" })), "Connected, WireGuard");
        compare(VpnRules.detail(vpn("a", { state: "up", silent: true })), "No answer, WireGuard",
                "up is not the same as answered");
        compare(VpnRules.detail(vpn("a", { kind: "other" })), "VPN");
    }

    function test_facts() {
        const says = (changes, tailscale) => VpnRules.facts(vpn("a", changes), tailscale ?? "");
        const all = "Everything goes through it, but for what is on the network that you are on. When it ends or is " +
            "cut off, all goes outside again.";
        compare(says({}), all);
        verify(says({ silent: true }).includes("a key can be wrong"));
        verify(says({ silent: true, kind: "openvpn" }).startsWith("The server does not answer. Everything"));
        verify(says({ silent: true, named: true }).includes("instead of the name"));
        verify(!says({ silent: true }).includes("the name") && !says({ named: true }).includes("the name"));
        verify(says({ everything: false }, "beside").includes("certain networks"));
        verify(!says({ everything: false }, "beside").includes("Tailscale"), "it is where it was");
        verify(says({}, "beside").includes("Tailscale goes through it"));
        verify(says({ inside: false }, "beside").endsWith("Tailscale goes past it."));
        verify(says({}, "exit").includes("exit node") && says({ inside: false }, "exit").includes("exit node"));
        verify(says({ foreign: true }, "beside").startsWith("Another program"));
    }

    function test_carrying_data() {
        return [
            { tag: "IPv4 alone", changes: { carries: [true, false] }, has: "no IPv6, which is stopped", not: "past" },
            { tag: "by another program", changes: { carries: [true, false], stops: [false, false] },
                has: "But IPv6 goes past it", not: "stopped" },
            { tag: "IPv6 alone", changes: { carries: [false, true], stops: [false, true] },
                has: "But IPv4 goes past it", not: "stopped" },
            { tag: "OpenVPN with IPv6 alone", changes: { kind: "openvpn", carries: [false, true] },
                has: "which is stopped while it is connected. But UDP over IPv4 from the system", not: "IPv6" },
            { tag: "before it is known", changes: { carries: [null, null], dns: null },
                has: "If the server does not give IPv4 or IPv6, that is stopped. If the server names none", not: "past" },
            { tag: "the same by another program", changes: { carries: [null, null], stops: [false, false] },
                has: "if the server does not give IPv4 or IPv6, that goes past it", not: "stopped" },
            { tag: "no DNS", changes: { dns: false }, has: "sees which names you look for.", not: "do not work" },
            { tag: "OpenVPN without DNS", changes: { kind: "openvpn", dns: false },
                has: "has a public address, names do not work", not: "past" },
            { tag: "certain networks", changes: { everything: false, carries: [false, false], dns: false },
                has: "certain networks", not: "asked" }
        ];
    }

    function test_carrying(data) {
        const found = { kind: "wireguard", login: false, left: { commands: [], others: [] } };
        for (const text of [VpnRules.facts(vpn("a", data.changes), ""),
                VpnRules.adding(Object.assign(found, vpn("a", data.changes)), "a")]) {
            verify(text.includes(data.has), text);
            verify(!text.includes(data.not), text);
        }
    }

    function test_removing() {
        verify(VpnRules.removing(Object.assign(vpn("a"), { shown: "b" })).startsWith("Remove b?"));
        verify(VpnRules.removing(vpn("a")).endsWith("Its keys are deleted with it."));
        verify(VpnRules.removing(vpn("a", { apart: true })).endsWith("were not made for it here stay."));
    }

    function test_settings_data() {
        return [
            { tag: "WireGuard", changes: {}, tailscale: "", ids: "autoconnect,public" },
            { tag: "beside Tailscale", changes: {}, tailscale: "beside", ids: "autoconnect,tailscale,public" },
            { tag: "for certain networks", changes: { everything: false }, tailscale: "beside",
             ids: "autoconnect,public" },
            { tag: "OpenVPN", changes: { kind: "openvpn", login: true, username: "" }, tailscale: "exit",
             ids: "autoconnect,everything,tailscale,username,keep" },
            { tag: "another kind", changes: { kind: "other" }, tailscale: "beside", ids: "autoconnect" }
        ];
    }

    function test_settings(data) {
        const settings = VpnRules.settings(vpn("a", data.changes), data.tailscale, text => text);
        compare(settings.map(one => one.id).join(), data.ids);
        for (const one of settings.filter(one => one.change))
            for (const [key, value] of Object.entries(one.change))
                compare(value, !vpn("a", data.changes)[key === "tailscale" ? "inside" : key],
                        one.id + " is turned round");
    }

    function test_adding() {
        const found = Object.assign(vpn("a"), { left: { commands: [], others: [] } });
        const text = VpnRules.adding(found, "Office");
        verify(text.includes("Office") && text.includes("WireGuard") && !text.includes("left out"));
        const left = { commands: ["PostUp"], others: ["a", "b", "c", "d", "e", "f", "g", "h", "i"] };
        const more = VpnRules.adding(Object.assign({}, found, { login: true, left }), "x");
        left.others = ["?"];
        verify(VpnRules.adding(Object.assign({}, found, { left }), "x").includes("something unknown"));
        verify(more.includes("PostUp") && more.includes("password") && more.includes("g, h, ..."));
        verify(!more.includes("i."), "a file cannot fill the window");
    }

    function test_fields() {
        const ids = (kind, changes, whole) => VpnFields.fields(kind, Object.assign(VpnFields.usual(kind), changes),
                                                               whole).map(one => one.id).join();
        compare(ids("wireguard", {}, false), "name,own,address,public,endpoint,dns");
        compare(ids("openvpn", {}, false), "name,server,login,ca,cert,key");
        compare(ids("openvpn", { login: "password" }, false), "name,server,login,ca,username");
        compare(ids("openvpn", { login: "both", guard: "/a" }, true),
                "name,server,login,ca,cert,key,username,port,protocol,guard,guardkind");
        const values = VpnFields.usual("wireguard"), field = id => VpnFields.all.wireguard.find(one => one.id === id);
        compare(VpnFields.missing("wireguard", values).id, "name");
        Object.assign(values, { name: "a", own: "b", address: "c", public: "d", endpoint: "e", allowed: " " });
        compare(VpnFields.missing("wireguard", values).id, "allowed", "also one that is not shown at first");
        values.allowed = "f";
        compare(VpnFields.missing("wireguard", values), null);
        compare(VpnFields.valueOf(field("private"), values, text => text), "Made here");
        values.private = "a secret";
        compare(VpnFields.valueOf(field("private"), values, text => text), "Typed", "a key is never shown");
        const file = VpnFields.all.openvpn.find(one => one.id === "ca");
        compare(VpnFields.valueOf(file, { ca: "/home/a/b.crt" }, text => "<" + text + ">"), "<b.crt>");
    }

    function test_watching_data() {
        const path = "/org/freedesktop/NetworkManager", properties = "org.freedesktop.DBus.Properties.PropertiesChanged";
        return [
            { tag: "another list",
                line: `${path}: ${properties} ('org.freedesktop.NetworkManager', {'ActiveConnections': <[objectpath '${path}/ActiveConnection/2']>}, @as [])`, told: true },
            { tag: "one is up",
                line: `${path}/ActiveConnection/2: org.freedesktop.NetworkManager.Connection.Active.StateChanged (uint32 2, uint32 1)`, told: true },
            { tag: "NetworkManager is back", line: "The name org.freedesktop.NetworkManager is owned by :1.9",
                told: true },
            { tag: "Wi-Fi nearby",
                line: `${path}/AccessPoint/7: ${properties} ('org.freedesktop.NetworkManager.AccessPoint', {'Strength': <byte 0x40>}, @as [])`, told: false }
        ];
    }

    function test_watching(data) {
        compare(VpnRules.concerns(data.line), data.told);
    }

    function test_up() {
        verify(VpnRules.isUp("802-11-wireless:activated\nvpn:activated\n") && VpnRules.isUp("wireguard:activated\n"));
        verify(!VpnRules.isUp("tun:activated\nvpn:activating\nwireguard:deactivating\n"),
               "Tailscale's is of the kind tun");
        verify(!VpnRules.isUp(""));
    }

    function test_refusals() {
        const shown = text => "<" + text + ">";
        for (const problem of ["unknown", "unread", "large", "garbled", "line", "meaning", "missing", "elsewhere",
                               "part", "plugin", "name", "key", "gone", "foreign", "denied", "broken", "field"])
            verify(VpnRules.refusal({ problem }, shown) !== VpnRules.refusal({ problem: "failed" }, shown), problem);
        verify(VpnRules.refusal({ problem: "missing", part: "a" }, shown).includes("<a>"),
               "a name from a file is made fit to show");
        verify(VpnRules.refusal({ problem: "line", line: 12 }, shown).includes("line <12>"));
        for (const reason of ["login", "secrets", "slow", "service", "network"])
            verify(VpnRules.failure(reason) !== VpnRules.failure("other"), reason);
        compare(VpnRules.secretOf("cert-pass"), "Password of the key");
    }
}
