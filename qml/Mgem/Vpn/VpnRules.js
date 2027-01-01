// SPDX-License-Identifier: GPL-3.0-or-later
// What the VPN window says of a VPN and of a file with one, and what can be set. vpn.py says what a VPN has.
.pragma library

/** Returns the VPNs in the order they are shown: those in use, then the others, by name. */
function sorted(vpns) {
    const used = vpn => vpn.state === "down" ? 0 : 1, plain = vpn => vpn.name.toLowerCase();
    return [...vpns].sort((a, b) => used(b) - used(a) || (plain(a) < plain(b) ? -1 : 1));
}

function kindOf(kind) {
    return { wireguard: "WireGuard", openvpn: "OpenVPN" }[kind] ?? "VPN";
}

/** Returns what is written beside a VPN. */
function detail(vpn) {
    const state = vpn.state === "changing" ? qsTr("Working...") : vpn.state === "up"
        ? vpn.silent ? qsTr("No answer") : qsTr("Connected") : "";
    return [state, kindOf(vpn.kind)].filter(part => part).join(", ");
}

/** Returns whether Tailscale can be inside or outside a VPN, for one of its kind. */
function hasTailscale(vpn, tailscale) {
    return tailscale !== "" && vpn.everything && vpn.kind !== "other" && !vpn.foreign;
}

/**
 * Returns what goes through a VPN, what is stopped and what goes past it, in some sentences. It takes a VPN, or a file
 * as vpn.py tells of it.
 */
function carrying(vpn) {
    if (!vpn.everything)
        return qsTr("Only what is for certain networks goes through it.");
    const families = ["IPv4", "IPv6"], stopped = [], past = [], unsure = [];
    families.forEach((family, place) => {
        const stops = vpn.stops[place];
        if (vpn.carries[place] === null)
            (stops ? unsure : past).push(family);
        else if (!vpn.carries[place])
            (stops ? stopped : past).push(family);
    });
    const known = !vpn.carries.includes(null), both = qsTr(" and "), either = qsTr(" or ");
    return [
        qsTr("Everything goes through it, but for what is on the network that you are on. When it ends or is cut " +
            "off, all goes outside again."),
        stopped.length > 0 ? qsTr("It has no %1, which is stopped while it is connected.").arg(stopped.join(both)) : "",
        vpn.kind === "openvpn" && stopped.includes("IPv4")
            ? qsTr("But UDP over IPv4 from the system itself goes past it.") : "",
        unsure.length > 0 ? qsTr("If the server does not give %1, that is stopped.").arg(unsure.join(either)) : "",
        past.length === 0 ? "" : known ? qsTr("But %1 goes past it.").arg(past.join(both))
            : qsTr("But if the server does not give %1, that goes past it.").arg(past.join(either)),
        vpn.dns === false ? qsTr("It has no server for names (DNS): the network that you are on is still asked, and " +
            "sees which names you look for.") : "",
        vpn.dns === false && vpn.kind === "openvpn"
            ? qsTr("If its server for names has a public address, names do not work.") : "",
        vpn.dns === null ? qsTr("If the server names none for DNS, the network that you are on still sees which " +
            "names you look for.") : ""
    ].filter(part => part !== "").join(" ");
}

/** Returns what is to be known of a VPN, in some sentences. "tailscale" is as Vpns has it. */
function facts(vpn, tailscale) {
    if (vpn.foreign)
        return qsTr("Another program made this one and looks after it.");
    const parts = [];
    if (vpn.silent)
        parts.push(vpn.kind === "wireguard"
            ? qsTr("The server does not answer. WireGuard does not say why: the address or a key can be wrong.")
            : qsTr("The server does not answer."));
    if (vpn.silent && vpn.named)
        parts.push(qsTr("If the server is reached by IPv6, the firewall can keep its answers out as well: the file " +
            "needs the address then instead of the name."));
    if (vpn.kind !== "other")
        parts.push(carrying(vpn));
    if (hasTailscale(vpn, tailscale))
        parts.push(tailscale === "exit"
            ? (vpn.inside ? qsTr("But an exit node of Tailscale is in use and takes the traffic: the VPN carries " +
                    "Tailscale alone.")
                : qsTr("But an exit node of Tailscale is in use and takes the traffic, past the VPN."))
            : vpn.inside ? qsTr("Tailscale goes through it too.") : qsTr("Tailscale goes past it."));
    return parts.join(" ");
}

/**
 * Returns what can be set for a VPN: each with its \c id, its \c name, the \c value that it has, what is to be known in
 * \c says, the text of the \c button that changes it, and what vpn.py is to \c change. A name is shown by "shown".
 */
function settings(vpn, tailscale, shown) {
    const list = [{
        id: "autoconnect", name: qsTr("Connect by itself"), value: vpn.autoconnect ? qsTr("Yes") : qsTr("No"),
        says: vpn.login && !vpn.keep
            ? qsTr("Connects when you log in. It needs a password that is kept, as nobody is asked then.")
            : qsTr("Connects when you log in and there is a network."),
        button: vpn.autoconnect ? qsTr("Do not") : qsTr("Connect by itself"), change: { autoconnect: !vpn.autoconnect }
    }];
    if (vpn.kind === "openvpn")
        list.push({
            id: "everything", name: qsTr("What goes through it"),
            value: vpn.everything ? qsTr("Everything") : qsTr("Certain networks"),
            says: qsTr("The server says which networks it has. The VPN can carry what is for those, or everything."),
            button: vpn.everything ? qsTr("Certain networks") : qsTr("Everything"),
            change: { everything: !vpn.everything }
        });
    if (hasTailscale(vpn, tailscale))
        list.push({
            id: "tailscale", name: qsTr("Tailscale"), value: vpn.inside ? qsTr("Inside the VPN") : qsTr("Outside it"),
            says: qsTr("Tailscale's own packets can go through the VPN like all else, or past it. Your computers in " +
                "Tailscale are reached either way. Inside, only what is for a computer on the network that you are " +
                "on goes past the VPN."),
            button: vpn.inside ? qsTr("Outside it") : qsTr("Inside the VPN"), change: { tailscale: !vpn.inside }
        });
    if (vpn.username !== null)
        list.push({
            id: "username", name: qsTr("Username"), value: shown(vpn.username),
            says: qsTr("The name that you have at the server."), button: qsTr("Change..."), change: null
        });
    if (vpn.login)
        list.push({
            id: "keep", name: qsTr("Password"), value: vpn.keep ? qsTr("Kept") : qsTr("Asked each time"),
            says: vpn.keep
                ? qsTr("NetworkManager keeps it in a file that only administrators can read. Programs of yours can " +
                    "ask NetworkManager for it.")
                : qsTr("It can be kept from the next time that you type it, by NetworkManager, in a file that only " +
                    "administrators can read. Programs of yours could ask NetworkManager for it."),
            button: vpn.keep ? qsTr("Forget it") : qsTr("Keep it"), change: { keep: !vpn.keep }
        });
    if (vpn.kind === "wireguard")
        list.push({
            id: "public", name: qsTr("Public key"), value: "",
            says: qsTr("The key by which the server knows this computer. There is nothing secret in it."),
            button: qsTr("Copy"), change: null
        });
    return list;
}

/** Returns the question before a file is added. "found" is what vpn.py says of it, "name" its name to be shown. */
function adding(found, name) {
    const names = list => list.slice(0, 8).map(one => one === "?" ? qsTr("something unknown") : one).join(", ")
        + (list.length > 8 ? ", ..." : "");
    return [
        qsTr("Add %1, a VPN of the kind %2?").arg(name).arg(kindOf(found.kind)),
        carrying(found),
        found.login ? qsTr("It asks for a password when you connect.") : "",
        found.left.commands.length > 0
            ? qsTr("The file wants to run commands on this computer. They are left out: %1.")
                .arg(names(found.left.commands)) : "",
        found.left.others.length > 0
            ? qsTr("This is left out too, as NetworkManager has no use for it: %1.").arg(names(found.left.others)) : "",
        qsTr("It is for you alone, and does not connect by itself. The file is not needed any more afterwards. " +
            "Delete it, if it has a key in it.")
    ].filter(part => part !== "").join("\n\n");
}

/** Returns the question before a VPN is removed. */
function removing(vpn) {
    return [
        qsTr("Remove %1? It can only be had back from its file or from whoever runs the server.").arg(vpn.shown),
        vpn.apart ? qsTr("Files with its keys that were not made for it here stay.")
            : qsTr("Its keys are deleted with it.")
    ].join(" ");
}

/**
 * Returns why something was not done, by an answer with a problem. What comes from a file is shown by "shown".
 */
function refusal(answer, shown) {
    const what = shown(String(answer.part ?? answer.line ?? ""));
    return {
        unknown: qsTr("This is no file for WireGuard or OpenVPN."),
        unread: qsTr("The file cannot be read."),
        large: qsTr("The file is too large for this."),
        garbled: qsTr("The file has characters in it that do not belong there."),
        line: qsTr("The file cannot be understood, at line %1.").arg(what),
        meaning: qsTr("NetworkManager does not understand the file. Something in it is missing or wrong."),
        missing: qsTr("The file needs another one, %1, which has to lie beside it.").arg(what),
        elsewhere: qsTr("The file names one in another place, %1. For safety that is not read: put it beside this " +
            "one, and name it there without a folder.").arg(what),
        part: qsTr("%1 is no key or certificate as it should be.").arg(what),
        plugin: qsTr("This is for OpenVPN, which needs the package NetworkManager-openvpn."),
        name: qsTr("It needs a name."),
        field: qsTr("This is not as it should be. Look at it once more."),
        key: qsTr("This is no key for WireGuard."),
        gone: qsTr("It is not there any more."),
        foreign: qsTr("Another program looks after this one."),
        denied: qsTr("NetworkManager does not allow it without an administrator."),
        broken: qsTr("The helper for this has ended. It needs python3-gobject and NetworkManager-libnm.")
    }[answer.problem] ?? qsTr("NetworkManager could not do it.");
}

/** Returns why a VPN did not stay connected, by the reason that vpn.py gives. */
function failure(reason) {
    return {
        login: qsTr("The server did not let you in."),
        secrets: qsTr("Without the password it does not connect."),
        slow: qsTr("The server did not answer in time."),
        service: qsTr("The program for this kind of VPN did not start."),
        network: qsTr("The network under it is gone.")
    }[reason] ?? qsTr("The connection failed.");
}

/** Returns what a secret is called that NetworkManager asks for. */
function secretOf(secret) {
    return { "password": qsTr("Password"), "cert-pass": qsTr("Password of the key"),
        "http-proxy-password": qsTr("Password of the proxy") }[secret] ?? qsTr("What the server asks for");
}

/** Returns whether a line of "gdbus monitor" about NetworkManager can mean that a VPN came up or went down. */
function concerns(line) {
    return /'ActiveConnections'|\.Connection\.Active|NetworkManager is owned|does not have an owner/.test(line);
}

/** Returns whether a line of "gdbus monitor" about NetworkManager can mean that an address or a route has changed. */
function touches(line) {
    return concerns(line) || /IP[46]Config|Ip[46]Config/.test(line);
}

/** Returns whether a VPN is up, by the lines of nmcli with the kind and the state of each connection in use. */
function isUp(text) {
    return /^(vpn|wireguard):activated$/m.test(text);
}
