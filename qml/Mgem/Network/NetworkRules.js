// SPDX-License-Identifier: GPL-3.0-or-later
// What the Network window shows of a network, and what can be done with it.
.pragma library
.import Mgem.Files as Files

/** Returns a name cut to a length that a menu can have. Both ends stay, as two names can differ at either. */
function cut(name) {
    return Files.Listing.cut(name, 48, 31);
}

/**
 * Returns what each of `networks` is called, by its key, as Listing.toldApart gives it: two that would look alike on
 * different cards are told apart by the card. Each has a `key`, its name as `shown` and its `device`.
 */
function titles(networks) {
    return Files.Listing.toldApart(networks, network => network.device, cut);
}

/**
 * Returns the networks in the order they are shown: those in use, those known, then by
 * strength. Each is a plain object with \c key, \c name, \c strength from 0 to 1, \c lock
 * ("open", "password" or "other"), \c saved, the lock that a known one had, \c connected,
 * \c known and \c changing. Of several with one
 * name on one device only the best is kept. One without a name cannot be chosen.
 */
function sorted(networks) {
    const best = new Map();
    for (const network of networks) {
        const other = best.get(network.key);
        if (network.name.trim() !== "" && (!other || rank(network) > rank(other)))
            best.set(network.key, network);
    }
    return [...best.values()].sort((a, b) => rank(b) - rank(a) || (a.name < b.name ? -1 : 1));
}

function rank(network) {
    // In steps, so that the list does not change its order all the time.
    return (network.connected || network.changing ? 200 : 0) + (network.known ? 100 : 0) + Math.round(network.strength * 5);
}

/** Returns the lock that a connection would have: a known network is used as it was saved. */
function lockOf(network) {
    return network.known && network.saved ? network.saved : network.lock;
}

/** Returns what is written beside a network. */
function detail(network) {
    const state = network.changing ? "Working..." : network.connected ? "Connected" : network.known ? "Known" : "";
    return [state, lockOf(network) === "open" ? "Open" : "", Math.round(network.strength * 100) + "%"].filter(part => part).join(", ");
}

/**
 * Returns what the window asks and offers for a network: the \c words, what is \c asked, and
 * the \c actions. \a refused says that its password was not accepted, \a typed is what is in
 * the box, and \a agreed is the lock that the network had when it was chosen.
 */
function offer(network, refused, typed, agreed) {
    if (!network)
        return { words: "", asked: "", actions: [] };
    const forget = { id: "forget", name: "Forget" };
    if (network.changing)
        return { words: "", asked: "", actions: [{ id: "disconnect", name: "Stop" }] };
    if (network.connected)
        return { words: "", asked: "", actions: [...(network.known ? [forget] : []), { id: "disconnect", name: "Disconnect" }] };
    const lock = lockOf(network), known = network.known ? [forget] : [];
    if (lock !== agreed)
        return { words: "Another network with this name has come up, with other security. Choose it again.", asked: "", actions: known };
    // The name is anyone's to take: what is there now is not what was saved.
    const other = network.known && network.saved && network.saved !== network.lock
        ? "It has other security than the known one. " : "";
    if (lock === "other" && !network.known)
        return { words: "This network wants more than a password, such as a name. It can be set up with nmtui in a terminal.",
            asked: "", actions: [] };
    if (lock === "password" && (refused || !network.known)) {
        return {
            words: refused ? "The password was not accepted." : "It wants a password.",
            asked: "Password",
            actions: [...known, { id: "connect", name: "Connect", primary: true, off: typed.length < 1 || typed.length > 128 }]
        };
    }
    return {
        words: other + (lock === "open" ? "It is open: others near can see which places are visited."
            : refused ? "The network has refused what is saved for it." : ""),
        asked: "",
        actions: [...known, { id: "connect", name: "Connect", primary: true }]
    };
}
