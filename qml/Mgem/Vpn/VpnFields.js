// SPDX-License-Identifier: GPL-3.0-or-later
// What the VPN window asks for to make a VPN. vpnmake.py checks what was typed.
.pragma library

const login = values => values.login !== "certificate", certificate = values => values.login !== "password";

/*
 * For each kind of VPN its fields: the id, the name and what is to be known. One is typed unless it is a "file", has
 * "options", each with a value and a name, or is only "shown". A "secret" is not shown. "usual" is what it has at
 * first. One that may be empty is "free", one that few need is "rare", and "when" says whether it is wanted.
 */
const all = {
    wireguard: [
        { id: "name", name: qsTr("Name"),
            says: qsTr("A name for the VPN, for you to know it by.") },
        { id: "own", name: qsTr("This computer's key"), shown: true,
            says: qsTr("The public key of this computer. Whoever runs the server needs it, and gives you what the " +
                "other lines ask for. There is nothing secret in it.") },
        { id: "address", name: qsTr("Address here"),
            says: qsTr("The address of this computer in the VPN, such as 10.0.0.2/24. Several have commas between " +
                "them.") },
        { id: "public", name: qsTr("Server's key"),
            says: qsTr("The public key of the server.") },
        { id: "endpoint", name: qsTr("Server"),
            says: qsTr("The name or address of the server and its port, such as vpn.example.org:51820.") },
        { id: "dns", name: qsTr("DNS"), free: true,
            says: qsTr("The server in the VPN that knows names, such as 10.0.0.1. Without one, the network that you " +
                "are on is asked, and sees which names you look for.") },
        { id: "private", name: qsTr("Private key"), secret: true, free: true, rare: true,
            says: qsTr("A new one is made for this VPN. If you were given one, paste it here.") },
        { id: "shared", name: qsTr("Preshared key"), secret: true, free: true, rare: true,
            says: qsTr("A second secret that some servers want. Paste it here.") },
        { id: "allowed", name: qsTr("What goes through it"), usual: "0.0.0.0/0, ::/0", rare: true,
            says: qsTr("The networks that are reached by the VPN. 0.0.0.0/0, ::/0 is everything.") },
        { id: "keepalive", name: qsTr("Keep alive"), free: true, rare: true,
            says: qsTr("Seconds after which something is sent, so that a router on the way does not forget the VPN. " +
                "25 does for most. Empty for never.") }
    ],
    openvpn: [
        { id: "name", name: qsTr("Name"),
            says: qsTr("A name for the VPN, for you to know it by.") },
        { id: "server", name: qsTr("Server"),
            says: qsTr("The name or address of the server.") },
        { id: "login", name: qsTr("Log in with"), usual: "certificate",
            says: qsTr("How the server knows you."),
            options: [["certificate", qsTr("Certificate")], ["password", qsTr("Password")], ["both", qsTr("Both")]] },
        { id: "ca", name: qsTr("Server's authority"), file: true,
            says: qsTr("The certificate by which the server is known, often called ca.crt.") },
        { id: "cert", name: qsTr("Your certificate"), file: true, when: certificate,
            says: qsTr("The certificate that was made for you, often in .crt.") },
        { id: "key", name: qsTr("Your key"), file: true, when: certificate,
            says: qsTr("The key that belongs to your certificate, often in .key. A copy is made that only you can " +
                "read.") },
        { id: "username", name: qsTr("Username"), when: login,
            says: qsTr("The name that you have at the server. The password is asked for when you connect.") },
        { id: "port", name: qsTr("Port"), usual: "1194", rare: true,
            says: qsTr("The port of the server. 1194 is the usual one.") },
        { id: "protocol", name: qsTr("Protocol"), usual: "udp", rare: true,
            says: qsTr("UDP is faster. TCP gets through where UDP is blocked, if the server has it."),
            options: [["udp", "UDP"], ["tcp", "TCP"]] },
        { id: "guard", name: qsTr("TLS key"), file: true, free: true, rare: true,
            says: qsTr("A key that everybody at the server shares, often called ta.key or tc.key. Not all servers " +
                "have one.") },
        { id: "guardkind", name: qsTr("Kind of TLS key"), usual: "tls-crypt", rare: true,
            when: values => values.guard !== "",
            says: qsTr("What the server uses it for. Whoever runs it knows."),
            options: ["tls-crypt", "tls-crypt-v2", "tls-auth"].map(kind => [kind, kind]) }
    ]
};

/** Returns what the fields of a kind of VPN have at first, by their ids. */
function usual(kind) {
    return Object.assign({}, ...all[kind].map(field => ({ [field.id]: field.usual ?? "" })));
}

/** Returns the fields that are wanted for these values, the rare ones only if "whole" is true. */
function fields(kind, values, whole) {
    return all[kind].filter(field => (whole || !field.rare) && (field.when?.(values) ?? true));
}

/**
 * Returns what is shown as the value of a field. "shown" makes the path of a file and what was typed fit for that.
 */
function valueOf(field, values, shown) {
    const value = values[field.id];
    if (field.secret)
        return value !== "" ? qsTr("Typed") : field.id === "private" ? qsTr("Made here") : "";
    return field.options ? field.options.find(option => option[0] === value)[1]
        : shown(field.file ? value.replace(/^.*\//, "") : value);
}

/** Returns the first of the fields that still has to be filled in, or null. */
function missing(kind, values) {
    return fields(kind, values, true).find(field => !field.free && values[field.id].trim() === "") ?? null;
}
