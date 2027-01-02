// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Files
import Mgem.Network
import Mgem.Toolkit
import Mgem.Vpn

TestCase {
    name: "NetworkMenu"

    function network(name, changes) {
        const device = changes?.device ?? "wlan0";
        return Object.assign({ key: device + "/" + name, device, name, shown: name, strength: 0.5, lock: "password",
            saved: "", connected: false, known: false, changing: false }, changes);
    }

    function cable(changes) {
        return Object.assign({ key: "eth0", name: "Cable (eth0)", connected: false, changing: false, hasLink: true,
            speed: 1000, managed: true }, changes);
    }

    function vpn(name, changes) {
        return Object.assign({ uuid: name, shown: name, state: "down", foreign: false, login: false, keep: false,
            username: null, addresses: [] }, changes);
    }

    // What the menu is told, with the Wi-Fi networks of `list` held as a menu that has just opened has them.
    function facts(list, changes) {
        const found = Object.assign({ hasWifi: true, wifiOn: true, wifiFree: true, list: list, troubles: {},
            cables: [], vpns: [], addresses: { cards: {}, order: [] }, portal: false, loginPage: false,
            copied: "" }, changes);
        found.links = found.links ?? found.list.filter(one => one.connected);
        found.held = found.held ?? NetworkMenuRules.hold([], found.list);
        return found;
    }

    function lines(given, page) {
        return NetworkMenuRules.lines(given, page ?? "");
    }

    // The lines as they read, a line between sections as "-".
    function read(given, page) {
        return lines(given, page).map(line => line.line ? "-" : [line.checked ? "*" : "", line.text,
            line.keys ? "| " + line.keys : ""].filter(part => part).join(" "));
    }

    function line(given, text, page) {
        return lines(given, page).find(one => one.text === text);
    }

    function test_the_sign_data() {
        return [
            { tag: "strong", facts: { strength: 0.6 }, sign: "strong" },
            { tag: "middle", facts: { strength: 0.59 }, sign: "middle" },
            { tag: "middle at its lowest", facts: { strength: 0.35 }, sign: "middle" },
            { tag: "weak", facts: { strength: 0.34 }, sign: "weak" },
            { tag: "no signal at all", facts: { strength: 0 }, sign: "weak" },
            { tag: "cable before Wi-Fi", facts: { cable: true, strength: 0.9 }, sign: "cable" },
            { tag: "cable while Wi-Fi connects", facts: { cable: true, connecting: true }, sign: "cable" },
            { tag: "Wi-Fi while another connects", facts: { strength: 0.9, connecting: true }, sign: "strong" },
            { tag: "connecting", facts: { connecting: true }, sign: "connecting" },
            { tag: "a login page", facts: { portal: true, strength: 0.9 }, sign: "login" },
            { tag: "a login page by cable", facts: { portal: true, cable: true }, sign: "login" },
            { tag: "Wi-Fi off", facts: { wifiOn: false }, sign: "off" },
            { tag: "Wi-Fi off, cable in", facts: { wifiOn: false, cable: true }, sign: "cable" },
            { tag: "no Wi-Fi at all", facts: { hasWifi: false, wifiOn: false }, sign: "nothing" },
            { tag: "nothing", facts: {}, sign: "nothing" }
        ];
    }

    function test_the_sign(row) {
        const sign = NetworkMenuRules.sign(Object.assign({ cable: false, strength: -1, connecting: false, portal: false,
            hasWifi: true, wifiOn: true }, row.facts));
        compare(sign, row.sign);
        verify(NetworkMenuRules.spoken(sign) !== "");
    }

    function test_the_menu_at_home() {
        const list = [network("Home", { connected: true, known: true, saved: "password", strength: 0.82 }),
            network("Cafe", { lock: "open", strength: 0.64 }), network("Library", { strength: 0.48 }),
            network("Garden", { known: true, saved: "password", strength: 0.33 })];
        const given = facts(list, { cables: [cable({ hasLink: false })],
            vpns: [vpn("Work", { state: "up", addresses: ["198.51.100.7", "2001:db8:f00::7"] }),
                vpn("Travel", { login: true })],
            addresses: { cards: { wlan0: { v4: ["192.0.2.24"], v6: ["2001:db8:10::7"], router: "192.0.2.1" } },
                order: ["wlan0"] } });
        compare(read(given), ["Wi-Fi", "* Home | 82%", "Cafe | Open, 64%", "Library... | 48%", "Garden | Known, 33%",
            "Turn Wi-Fi off", "-", "Cable (eth0) | No cable", "-", "VPN", "* Work", "Travel...", "-",
            "Address, choose to copy", "198.51.100.7 | VPN", "192.0.2.24 | Wi-Fi", "All addresses", "-",
            "Network...", "VPN..."]);
        verify(line(given, "Cable (eth0)").off);
        compare(line(given, "Home").does, { what: "disconnect", key: "wlan0/Home" });
        compare(line(given, "Cafe").does, { what: "connect", key: "wlan0/Cafe", name: "Cafe" });
        compare(line(given, "Library...").does, { what: "choose", key: "wlan0/Library" });
        compare(line(given, "Garden").does, { what: "connect", key: "wlan0/Garden", name: "Garden" });
        compare(line(given, "Work").does, { what: "vpnDown", uuid: "Work" });
        compare(line(given, "Travel...").does, { what: "vpnChoose", uuid: "Travel" });
    }

    function test_when_a_network_asks_data() {
        return [
            { tag: "open", network: { lock: "open" }, asks: false },
            { tag: "a new one with a password", network: {}, asks: true },
            { tag: "more than a password", network: { lock: "other" }, asks: true },
            { tag: "known", network: { known: true, saved: "password" }, asks: false },
            { tag: "known, and now open", network: { known: true, saved: "password", lock: "open" }, asks: true },
            { tag: "known, refused", network: { known: true, saved: "password" }, refused: true, asks: true },
            { tag: "in use", network: { connected: true }, asks: false },
            { tag: "being connected", network: { changing: true }, asks: false }
        ];
    }

    function test_when_a_network_asks(row) {
        const one = network("Net", row.network);
        compare(NetworkMenuRules.asks(NetworkMenuRules.hold([], [one])[0], row.refused === true), row.asks);
    }

    function test_security_that_changes_while_the_menu_is_open() {
        const held = NetworkMenuRules.hold([], [network("Home")]);
        const given = facts([network("Home", { lock: "open" })],
            { held: NetworkMenuRules.hold(held, [network("Home", { lock: "open" })]) });
        compare(line(given, "Home...").does.what, "choose", "not connected as if it had been open all along");
    }

    function test_the_lines_keep_their_places() {
        const first = [network("a", { strength: 0.9 }), network("b", { strength: 0.5 })];
        let held = NetworkMenuRules.hold([], first);
        // The other way round, one more, and one gone.
        const later = [network("c", { strength: 1 }), network("b", { strength: 0.95 })];
        held = NetworkMenuRules.hold(held, later);
        compare(held.map(one => one.network.name), ["a", "b", "c"]);
        compare(held.map(one => one.gone), [true, false, false]);
        const given = facts(later, { held: held });
        compare(read(given).slice(2, 6), ["Wi-Fi", "a | Gone", "b... | 95%", "c... | 100%"]);
        verify(line(given, "a").off, "one that is gone cannot be chosen");
    }

    function test_one_whose_security_is_not_known_yet_waits() {
        const held = NetworkMenuRules.hold([], [network("early", { sure: false }), network("Home")]);
        compare(held.map(one => one.network.name), ["Home"]);
        compare(NetworkMenuRules.hold(held, [network("early", { sure: true }), network("Home")]).length, 2);
    }

    function test_more_than_seven() {
        const list = Array.from({ length: 30 }, (_, place) => network("n" + place));
        const given = facts(list);
        compare(given.held.length, 7);
        const shown = read(given);
        compare(shown.slice(9, 12), ["n6... | 50%", "More (23)...", "Turn Wi-Fi off"]);
        compare(line(given, "More (23)...").does, { what: "network" });
    }

    function test_without_wifi_or_with_it_off() {
        compare(read(facts([], { hasWifi: false, cables: [cable({ connected: true })] })),
            ["* Cable (eth0) | 1000 Mb/s", "-", "Network...", "VPN..."]);
        compare(read(facts([], { wifiOn: false })).slice(0, 5),
            ["Not connected", "-", "Wi-Fi", "Turn Wi-Fi on", "-"]);
        compare(line(facts([], { wifiOn: false }), "Turn Wi-Fi on").does, { what: "radio", on: true });
        const blocked = facts([], { wifiFree: false });
        verify(line(blocked, "Off by a switch of the computer").off);
        compare(line(blocked, "Turn Wi-Fi on"), undefined);
        verify(read(facts([])).includes("Looking for networks..."));
    }

    function test_cables() {
        const given = facts([], { hasWifi: false, cables: [cable({ connected: true }), cable({ key: "eth1",
            name: "Cable (eth1)" }), cable({ key: "eth2", name: "Cable (eth2)", changing: true })],
            addresses: { cards: {}, order: ["eth0"] } });
        compare(read(given).slice(0, 3), ["* Cable (eth0) | 1000 Mb/s, in use", "Cable (eth1) | Not connected",
            "Cable (eth2) | Working..."]);
        compare(lines(given).slice(0, 3).map(one => one.does.what), ["disconnect", "connect", "disconnect"]);
    }

    function test_a_vpn() {
        const given = facts([], { vpns: [vpn("Kept", { login: true, keep: true }),
            vpn("Nameless", { username: "" }), vpn("Other", { foreign: true }), vpn("Now", { state: "changing" })] });
        compare(line(given, "Kept").does.what, "vpnUp");
        compare(line(given, "Nameless...").does.what, "vpnChoose");
        verify(line(given, "Other").off);
        compare([line(given, "Now").keys, line(given, "Now").does.what], ["Working...", "vpnDown"]);
    }

    function test_a_login_page() {
        const list = [network("Guest", { lock: "open", connected: true })];
        const given = facts(list, { portal: true, loginPage: true });
        compare(read(given).slice(0, 5), ["No internet yet", "Open the login page...", "-", "Wi-Fi",
            "* Guest | No internet, Open, 50%"]);
        const without = facts(list, { portal: true });
        compare(line(without, "Open the login page..."), undefined, "no choice that would open nothing");
        compare(read(without)[0], "No internet yet");
    }

    readonly property string printed: [
        JSON.stringify([
            { ifname: "lo", addr_info: [{ family: "inet", local: "127.0.0.1", scope: "host" }] },
            { ifname: "eth0", addr_info: [{ family: "inet", local: "192.0.2.10", scope: "global" },
                { family: "inet6", local: "2001:db8:10::bad", scope: "global", deprecated: true },
                { family: "inet6", local: "2001:db8:10::t", scope: "global", temporary: true },
                { family: "inet6", local: "2001:db8:10::new", scope: "global", tentative: true },
                { family: "inet6", local: "2001:db8:10::1", scope: "global" },
                { family: "inet6", local: "fe80::1", scope: "link" }] },
            { ifname: "wlan0", addr_info: [{ family: "inet", local: "192.0.2.24", scope: "global" }] }]),
        JSON.stringify([{ dst: "default", gateway: "192.0.2.1", dev: "wlan0", metric: 600 },
            { dst: "default", gateway: "192.0.2.1", dev: "eth0", metric: 100 }]),
        JSON.stringify([{ dst: "default", gateway: "fe80::9", dev: "eth0", metric: 100 }]),
        ""].join("\n")

    function test_addresses_as_ip_prints_them() {
        const found = NetworkMenuRules.addresses(printed);
        compare(found.order, ["eth0", "wlan0"]);
        compare(found.cards.eth0,
            { v4: ["192.0.2.10"], v6: ["2001:db8:10::1", "2001:db8:10::t"], router: "192.0.2.1" });
        compare(found.cards.lo, { v4: [], v6: [], router: "" });
        compare(NetworkMenuRules.addresses("what\n\n[").order, [], "cut off or not JSON");
    }

    function test_all_addresses() {
        const given = facts([network("Home", { connected: true })], { cables: [cable({ connected: true })],
            vpns: [vpn("Work", { state: "up", addresses: ["198.51.100.7", "2001:db8:f00::7"] })],
            addresses: NetworkMenuRules.addresses(printed),
            copied: "2001:db8:10::1" });
        compare(read(given, "addresses"), ["Cable (eth0), in use", "192.0.2.10 | IPv4", "2001:db8:10::1 | Copied",
            "2001:db8:10::t | IPv6", "Router 192.0.2.1", "-", "Wi-Fi (wlan0), Home", "192.0.2.24 | IPv4",
            "Router 192.0.2.1", "-", "VPN, Work", "198.51.100.7 | IPv4", "2001:db8:f00::7 | IPv6", "-", "< Back"]);
        compare(line(given, "Router 192.0.2.1", "addresses").does, { what: "copy", text: "192.0.2.1" });
        verify(line(given, "192.0.2.10", "addresses").stays, "the menu stays to say that it is copied");
    }

    function test_names_from_strangers_data() {
        return [
            { tag: "a line break", name: "Free\nDisconnect", shown: "Free\ufffdDisconnect" },
            { tag: "turned letters", name: "Trap\u202egnp.exe", shown: "Trap\ufffdgnp.exe" },
            { tag: "markup", name: "<b>bold</b> &amp; <img src=x>", shown: "<b>bold</b> &amp; <img src=x>" },
            { tag: "a command", name: "$(touch /tmp/x); `id`", shown: "$(touch /tmp/x); `id`" }
        ];
    }

    function test_names_from_strangers(row) {
        // Networks shows the names through Listing.shown before they come here.
        const given = facts([network(row.name, { shown: row.shown, key: "wlan0/" + row.name })]);
        const found = lines(given)[3];
        compare(found.text, row.shown + "...");
        verify(!/[\x00-\x1f\u202e]/.test(found.text));
        compare(found.does.key, "wlan0/" + row.name, "what is connected is the network itself");
    }

    function test_long_names_are_cut_in_the_middle() {
        const one = "a".repeat(60) + "1", other = "a".repeat(60) + "2";
        const names = NetworkRules.titles([network(one), network(other)]);
        const cut = Object.values(names);
        verify(cut.every(name => name.length === 48));
        verify(cut[0] !== cut[1], "both ends stay");
        // Not in the middle of a letter that takes two places.
        const faces = NetworkRules.cut("\ud83d\ude00".repeat(60));
        verify(!/[\ud800-\udfff]/.test(faces.replace(/[\ud800-\udbff][\udc00-\udfff]/g, "")), "no half of one");
        compare(faces.length, 47 * 2 + 1);
    }

    function test_where_the_login_page_is_offered() {
        const offered = address => NetworkMenuRules.offersLogin("s \"" + address + "\"\n");
        verify(offered("http://nmcheck.gnome.org/check_network_status.txt"));
        verify(offered("http://fedoraproject.org/static/hotspot.txt"));
        for (const other of ["", "http://example.com/check.txt", "http://nmcheck.gnome.org",
                "http://nmcheck.gnome.org.example.com/check_network_status.txt",
                "http://fedoraproject.org/static/hotspot.txt.example",
                "http://fedoraproject.org/static/hotspot.txt?x"])
            verify(!offered(other), other);
        compare(NetworkMenuRules.loginAddress, "http://example.com/");
    }

    function test_a_name_that_ends_in_dots() {
        const names = (...given) => Object.values(NetworkRules.titles(given));
        compare(names(network("Library..."), network("Bar\u2026"), network("Dot."), network("...x")),
            ["\u201cLibrary...\u201d", "\u201cBar\u2026\u201d", "Dot.", "...x"]);
    }

    function test_a_name_that_looks_like_a_place_to_fill() {
        compare(NetworkMenuRules.told("Zoo %1", "Failed."), "Zoo %1: Failed.");
        compare(NetworkMenuRules.told("%2", "Failed."), "%2: Failed.");
    }

    // Names are cut by the width of the menu, and the end tells two alike apart.
    function test_the_end_of_a_name_is_kept() {
        const given = facts([network("Home")], { vpns: [vpn("Work")] });
        compare(lines(given).filter(one => one.keepsEnd).map(one => one.tag.split(" ")[0]), ["wifi", "vpn"]);
    }

    // A line that does something else than it did is paused on, as a line that has moved.
    function test_the_steps_of_the_lines() {
        const at = what => LineRules.steps([{ tag: "wifi a", text: "a", does: { what: what } }]);
        verify(at("connect") !== at("disconnect"));
        verify(at("vpnUp") !== at("vpnDown"));
        const line = text => LineRules.steps([{ tag: "wifi a", keys: text, does: { what: "connect" } }]);
        compare(line("50%"), line("60%"));
    }

    function test_vpns_on_their_way() {
        const pending = { a: "up", b: "up" };
        compare(NetworkMenuRules.onTheWay(pending, [vpn("a"), vpn("b")], ""), pending);
        compare(NetworkMenuRules.onTheWay(pending, [vpn("a", { state: "up" }), vpn("b")], ""), { b: "up" });
        compare(NetworkMenuRules.onTheWay(pending, [vpn("a"), vpn("b")], "a"), { b: "up" }, "the other is waited for");
    }

    // A window can hold very many, and asks anew at each change of a signal.
    function test_each_name_is_looked_at_a_few_times() {
        const plain = Listing.look;
        let looked = 0;
        Listing.look = title => {
            looked++;
            return plain(title);
        };
        try {
            NetworkRules.titles(Array.from({ length: 60 }, (_, place) => network("Flat " + place)));
        } finally {
            Listing.look = plain;
        }
        verify(looked >= 60 && looked <= 60 * 4, looked + " looks for 60 names");
    }

    function test_two_that_would_look_alike() {
        const names = (...given) => Object.values(NetworkRules.titles(given));
        compare(names(network("Home"), network("Home ")), ["Home", "Home\u2423"]);
        compare(names(network("My Net"), network("My  Net")), ["My Net", "My\u2423\u2423Net"]);
        compare(names(network("My Net"), network("My\u00a0Net")), ["My Net", "My\u00a0Net (2)"]);
        // Spaces that would not be noticed are drawn, also in a name that is alone.
        compare(names(network(" Garden      Known, ")),
            ["\u2423Garden\u2423\u2423\u2423\u2423\u2423\u2423Known,\u2423"]);
        compare(names(network("a \u200d b")), ["a\u2423\u200d\u2423b"]);
        compare(names(network("Home Net"), network("Home Net", { device: "wlan1" })),
            ["Home Net (wlan0)", "Home Net (wlan1)"]);
        // Letters that take no room.
        for (const [first, last] of [[0xad, 0xad], [0x34f, 0x34f], [0x61c, 0x61c], [0x115f, 0x1160],
                [0x17b4, 0x17b5], [0x180b, 0x180f], [0x200b, 0x200f], [0x202a, 0x202e], [0x2060, 0x206f],
                [0x3164, 0x3164], [0xfe00, 0xfe0f], [0xfeff, 0xfeff], [0xffa0, 0xffa0], [0xfff0, 0xfff8],
                [0x1bca0, 0x1bca3], [0x1d173, 0x1d17a], [0xe0000, 0xe0fff]]) {
            for (const code of [first, last]) {
                const unseen = String.fromCodePoint(code);
                compare(names(network("Home"), network("Ho" + unseen + "me"))[1], "Ho" + unseen + "me (2)",
                    "U+" + code.toString(16));
            }
        }
        // What joins letters is kept in a name that is like no other.
        for (const name of ["\ud83d\udc69\u200d\ud83d\udcbb", "\u0645\u06cc\u200c\u062e\u0648\u0627\u0647\u0645",
                "\u2764\ufe0f"])
            compare(names(network(name)), [name]);
        // A number that a name has already is not given again.
        compare(names(network("Caf\u00e9"), network("Cafe\u0301"), network("Caf\u00e9 (2)")),
            ["Caf\u00e9", "Cafe\u0301 (3)", "Caf\u00e9 (2)"]);
        compare(names(network("Caf\u00e9"), network("Cafe\u0301")), ["Caf\u00e9", "Cafe\u0301 (2)"]);
        compare(names(network("Home"), network("Away")), ["Home", "Away"]);
    }

    function test_what_can_change_an_address() {
        const path = "/org/freedesktop/NetworkManager/";
        verify(VpnRules.touches(path + "IP4Config/3: org.freedesktop.DBus.Properties.PropertiesChanged ()"));
        verify(VpnRules.touches(path + "Devices/2: PropertiesChanged ({'Ip6Config': <x>},)"));
        verify(VpnRules.touches("The name org.freedesktop.NetworkManager does not have an owner"));
        verify(!VpnRules.touches(path + "AccessPoint/7: PropertiesChanged ({'Strength': <byte 0x30>},)"));
        verify(!VpnRules.concerns(path + "IP4Config/3: PropertiesChanged ()"), "no reason to ask for VPNs");
    }
}
