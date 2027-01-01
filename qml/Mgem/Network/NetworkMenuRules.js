// SPDX-License-Identifier: GPL-3.0-or-later
// What the menu bar shows of the network: its icon, and the lines of the menu that hangs from it. The names of networks
// come from strangers by radio; they are only ever shown.
.pragma library
.import "NetworkRules.js" as Rules
.import Mgem.Files as Files

// The networks that the menu has at most; the others are behind "More...".
const most = 7;

/**
 * Returns the sign for the network: "cable", "strong", "middle", "weak", "connecting", "login", "off" or "nothing".
 * `facts` has `cable`, whether one is connected, `strength` of the Wi-Fi that is connected, from 0 to 1, or -1,
 * `connecting`, `portal`, whether a login page waits, `hasWifi` and `wifiOn`.
 */
function sign(facts) {
    if (facts.portal)
        return "login";
    if (facts.cable)
        return "cable";
    if (facts.strength >= 0)
        return facts.strength >= 0.6 ? "strong" : facts.strength >= 0.35 ? "middle" : "weak";
    return facts.connecting ? "connecting" : facts.hasWifi && !facts.wifiOn ? "off" : "nothing";
}

/** Returns what a screen reader says of the sign. */
function spoken(sign) {
    return {
        cable: qsTr("Network: cable"), strong: qsTr("Network: Wi-Fi, strong"), middle: qsTr("Network: Wi-Fi, middling"),
        weak: qsTr("Network: Wi-Fi, weak"), connecting: qsTr("Network: connecting"),
        login: qsTr("Network: a login page waits"), off: qsTr("Network: Wi-Fi is off"),
        nothing: qsTr("Network: not connected")
    }[sign] ?? "";
}

/**
 * Returns the networks that an open menu has, in their places. `held` is what it had, none when it has just been
 * opened, and `list` what there is now, as NetworkRules.sorted returns it. Each keeps its place, also when it is
 * `gone`, and new ones come after them while there is room. `agreed` is the lock that it had when it was first shown:
 * a stranger can take its name afterwards.
 */
function hold(held, list) {
    const now = new Map(list.map(network => [network.key, network]));
    const found = held.map(one => ({ key: one.key, agreed: one.agreed, network: now.get(one.key) ?? one.network,
        gone: !now.has(one.key) }));
    for (const network of list) {
        if (found.length >= most)
            break;
        // One whose security has not arrived waits, or it would be held to the wrong one.
        if (network.sure !== false && !found.some(one => one.key === network.key))
            found.push({ key: network.key, agreed: Rules.lockOf(network), network: network, gone: false });
    }
    return found;
}

/**
 * Returns whether the network of `entry`, one of `hold`, can only be connected in the Network window: it wants a
 * password or more, or is not as it was. `refused` says that the saved password was not accepted.
 */
function asks(entry, refused) {
    const network = entry.network, lock = Rules.lockOf(network);
    if (network.connected || network.changing)
        return false;
    if (lock !== entry.agreed || refused)
        return true;
    return network.known ? network.saved !== "" && network.saved !== network.lock : lock !== "open";
}

/** Returns whether a VPN that is down can only be connected in its window, which asks for what it wants. */
function vpnAsks(vpn) {
    return vpn.state === "down" && (vpn.login && !vpn.keep || vpn.username === "");
}

/**
 * Returns the addresses and default routes in what `ip -j address show` and `ip -j route show default` for IPv4 and
 * IPv6 print, a line each: `cards`, by the name of the interface, each with `v4`, `v6` and `router`, and `order`, the
 * interfaces that have a default route, the one that is used first.
 */
function addresses(text) {
    const cards = {}, routes = [];
    const card = name => cards[name] || (cards[name] = { v4: [], v6: [], router: "" });
    for (const line of text.split("\n")) {
        let list;
        try {
            list = JSON.parse(line);
        } catch (error) {
            continue;
        }
        for (const one of list) {
            if (one.addr_info) {
                // Those that others can use. A stable one comes before one that changes.
                const usable = one.addr_info.filter(address => address.scope === "global" && !address.deprecated
                    && !address.tentative && !address.dadfailed)
                    .sort((a, b) => (a.temporary ? 1 : 0) - (b.temporary ? 1 : 0));
                card(one.ifname).v4 = usable.filter(address => address.family === "inet").map(address => address.local);
                card(one.ifname).v6 = usable.filter(address => address.family === "inet6")
                    .map(address => address.local);
            } else if (one.dev) {
                routes.push(one);
            }
        }
    }
    const order = [];
    // Of two routes with the same rank the IPv4 one, which was printed first, stays first.
    const ranked = routes.map((route, place) => [route.metric ?? 0, place, route])
        .sort((a, b) => a[0] - b[0] || a[1] - b[1]);
    for (const [, , route] of ranked) {
        if (!order.includes(route.dev))
            order.push(route.dev);
        const found = card(route.dev);
        found.router = found.router || (route.gateway ?? "");
    }
    return { cards: cards, order: order };
}

// The cards with an address, the one in use first.
function carded(facts) {
    const rank = device => {
        const place = facts.addresses.order.indexOf(device);
        return place < 0 ? facts.addresses.order.length : place;
    };
    const cards = facts.cables.filter(cable => cable.connected)
        .map(cable => ({ device: cable.key, kind: qsTr("Cable"), name: qsTr("Cable (%1)").arg(cable.key) }))
        .concat(facts.links.map(link => ({ device: link.device, kind: qsTr("Wi-Fi"),
            name: qsTr("Wi-Fi (%1), %2").arg(link.device).arg(Rules.cut(link.shown)) })))
        .map(card => Object.assign(card, facts.addresses.cards[card.device] ?? { v4: [], v6: [], router: "" }))
        .filter(card => card.v4.length + card.v6.length > 0);
    return cards.sort((a, b) => rank(a.device) - rank(b.device));
}

// A line that copies an address when it is chosen.
function address(facts, tag, text, what, words) {
    return { tag: tag, text: words ?? text, keys: facts.copied === text ? qsTr("Copied") : what, stays: true,
        does: { what: "copy", text: text } };
}

// The page with every address, the router of each card and the VPNs.
function allAddresses(facts) {
    const cards = carded(facts);
    const several = cards.length > 1;
    const sections = cards.map(card => {
        const used = several && facts.addresses.order[0] === card.device;
        return [{ heading: true, text: used ? qsTr("%1, in use").arg(card.name) : card.name }].concat(
            card.v4.map(one => address(facts, card.device + " " + one, one, "IPv4")),
            card.v6.map(one => address(facts, card.device + " " + one, one, "IPv6")),
            card.router ? address(facts, card.device + " router", card.router, "",
                qsTr("Router %1").arg(card.router)) : []);
    }).concat(facts.vpns.filter(vpn => vpn.addresses?.length > 0).map(vpn =>
        [{ heading: true, text: qsTr("VPN, %1").arg(Rules.cut(vpn.shown)) }].concat(vpn.addresses.map(one =>
            address(facts, vpn.uuid + " " + one, one, one.includes(":") ? "IPv6" : "IPv4")))));
    return sections.concat([[{ tag: "back", text: qsTr("< Back"), back: true, stays: true, does: { what: "back" } }]]);
}

// The first of the addresses of each connection, the VPNs' before the cards'.
function shortAddresses(facts) {
    const lines = facts.vpns.filter(vpn => vpn.addresses?.length > 0)
        .map(vpn => address(facts, vpn.uuid, vpn.addresses[0], qsTr("VPN")))
        .concat(carded(facts).map(card => address(facts, card.device, card.v4[0] ?? card.v6[0], card.kind)));
    return lines.length === 0 ? [] : [{ heading: true, text: qsTr("Address, choose to copy") }].concat(lines,
        { tag: "all", text: qsTr("All addresses"), more: true, stays: true, does: { what: "all" } });
}

// The Wi-Fi networks, and switching Wi-Fi.
function wifi(facts) {
    if (!facts.hasWifi)
        return [];
    const heading = { heading: true, text: qsTr("Wi-Fi") };
    if (!facts.wifiFree)
        return [heading, { text: qsTr("Off by a switch of the computer"), off: true }];
    if (!facts.wifiOn)
        return [heading, { tag: "radio", text: qsTr("Turn Wi-Fi on"), does: { what: "radio", on: true } }];
    const names = Rules.titles(facts.held.map(one => one.network));
    const lines = facts.held.map(one => {
        const network = one.network, ask = !one.gone && asks(one, facts.troubles[one.key] === "password");
        const detail = [network.changing ? qsTr("Working...")
            : network.connected ? (facts.portal ? qsTr("No internet") : "")
            : network.known ? qsTr("Known") : "",
            Rules.lockOf(network) === "open" ? qsTr("Open") : "",
            one.gone ? qsTr("Gone") : Math.round(network.strength * 100) + "%"].filter(part => part).join(", ");
        const what = ask ? "choose" : network.connected || network.changing ? "disconnect" : "connect";
        return { tag: "wifi " + one.key, text: names[one.key] + (ask ? "..." : ""), keys: detail,
            checked: network.connected, off: one.gone,
            does: what === "connect" ? { what: what, key: one.key, name: names[one.key] }
                : { what: what, key: one.key } };
    });
    if (lines.length === 0)
        lines.push({ text: qsTr("Looking for networks..."), off: true });
    const more = facts.list.filter(network => !facts.held.some(one => one.key === network.key)).length;
    if (more > 0)
        lines.push({ tag: "more", text: qsTr("More (%1)...").arg(more), does: { what: "network" } });
    return [heading].concat(lines, { tag: "radio", text: qsTr("Turn Wi-Fi off"), does: { what: "radio", on: false } });
}

function cables(facts) {
    return facts.cables.map(cable => {
        const used = facts.addresses.order[0] === cable.key;
        const detail = cable.changing ? qsTr("Working...") : cable.connected
            ? (cable.speed > 0 ? qsTr("%1 Mb/s").arg(cable.speed) : qsTr("Connected"))
                + (used ? ", " + qsTr("in use") : "")
            : cable.hasLink ? qsTr("Not connected") : qsTr("No cable");
        return { tag: "cable " + cable.key, text: cable.name, keys: detail, checked: cable.connected,
            off: !cable.hasLink && !cable.connected,
            does: { what: cable.connected || cable.changing ? "disconnect" : "connect", key: cable.key } };
    });
}

function vpns(facts) {
    if (facts.vpns.length === 0)
        return [];
    return [{ heading: true, text: qsTr("VPN") }].concat(facts.vpns.map(vpn => ({
        tag: "vpn " + vpn.uuid,
        text: Rules.cut(vpn.shown) + (vpnAsks(vpn) && !vpn.foreign ? "..." : ""),
        keys: vpn.state === "changing" ? qsTr("Working...") : "",
        checked: vpn.state === "up",
        off: vpn.foreign,
        does: { what: vpn.state !== "down" ? "vpnDown" : vpnAsks(vpn) ? "vpnChoose" : "vpnUp", uuid: vpn.uuid }
    })));
}

/** Returns what a notice says of the connection `name`: `reason`, which is a sentence. */
function told(name, reason) {
    // A name can have "%2" in it.
    return Files.Listing.fill(qsTr("%1: %2"), name, reason);
}

/**
 * Returns what says when the lines of an open menu have changed in a way that a click aimed at one should wait for:
 * which they are, in their order, and what each does.
 */
function steps(lines) {
    return JSON.stringify(lines.map(line => [line.tag ?? "", line.does?.what ?? ""]));
}

/**
 * Returns the VPNs that are still on their way of those in `pending`, by uuid the state that each is to reach. Those
 * of `list` that have reached it are left out, and so is `failed`, a uuid or "".
 */
function onTheWay(pending, list, failed) {
    return Object.keys(pending).reduce((left, uuid) => {
        if (uuid !== failed && list.find(vpn => vpn.uuid === uuid)?.state !== pending[uuid])
            left[uuid] = pending[uuid];
        return left;
    }, {});
}

// The addresses that NetworkManager can be set to ask for which a login page is offered: GNOME's, and that of
// Fedora's package NetworkManager-config-connectivity-fedora.
const checks = ["http://nmcheck.gnome.org/check_network_status.txt", "http://fedoraproject.org/static/hotspot.txt"];

// What is opened for a login. The network can only step in on plain http, and browsers go to both of the above by https
// alone. example.com is reserved for good (RFC 2606) and on no such list.
var loginAddress = "http://example.com/";

/** Whether the login page is offered where `property` is NetworkManager's address to ask, as busctl prints it. */
function offersLogin(property) {
    return checks.some(address => property.trim() === "s \"" + address + "\"");
}

// What is to be known before all else.
function state(facts) {
    if (facts.portal)
        return [{ heading: true, text: qsTr("No internet yet") }].concat(facts.loginPage
            ? { tag: "login", text: qsTr("Open the login page..."), does: { what: "login" } } : []);
    const none = !facts.cables.some(cable => cable.connected || cable.changing) && facts.links.length === 0
        && !facts.list.some(network => network.connected || network.changing)
        && !facts.vpns.some(vpn => vpn.state !== "down");
    return none ? [{ heading: true, text: qsTr("Not connected") }] : [];
}

/**
 * Returns the lines of the menu, as MenuLine takes them, each with what it `does` and a `tag` that says which it is.
 * `facts` has `hasWifi`, `wifiOn`, `wifiFree`, the Wi-Fi networks as `list` and those that the menu has, `held`, as
 * `hold` returns them, `troubles` by their keys, the `links`, each Wi-Fi card that is connected with the `shown` name
 * of its network, the `cables`, the `vpns`, the `addresses` as `addresses` returns them, `portal`, `loginPage`,
 * whether that can be opened, and `copied`, the address that was copied. `page` is "" or "addresses".
 */
function lines(facts, page) {
    const sections = page === "addresses" ? allAddresses(facts)
        : [state(facts), wifi(facts), cables(facts), vpns(facts), shortAddresses(facts),
            [{ tag: "network", text: qsTr("Network..."), does: { what: "network" } },
                { tag: "vpns", text: qsTr("VPN..."), does: { what: "vpnWindow" } }]];
    return [].concat(...sections.filter(section => section.length > 0).map((section, place) =>
        place > 0 ? [{ line: true }].concat(section) : section));
}
