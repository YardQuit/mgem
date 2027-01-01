// SPDX-License-Identifier: GPL-3.0-or-later
// What the Network window shows of a network, and what can be done with it.
.pragma library
.import Mgem.Files as Files

// What Unicode calls Default_Ignorable_Code_Point, all of which takes no room, from DerivedCoreProperties.txt of
// Unicode 18.0.0. Qt's engine has no name for the property, and matches those past U+FFFF by their two halves.
const unseen = "(?:[\\u00ad\\u034f\\u061c\\u115f\\u1160\\u17b4\\u17b5\\u180b-\\u180f\\u200b-\\u200f\\u202a-\\u202e"
    + "\\u2060-\\u206f\\u3164\\ufe00-\\ufe0f\\ufeff\\uffa0\\ufff0-\\ufff8]"
    + "|\\ud82f[\\udca0-\\udca3]|\\ud834[\\udd73-\\udd7a]|[\\udb40-\\udb43][\\udc00-\\udfff])";
// Two spaces or more in a row, and one at either end, whatever stands unseen between them.
const blanks = new RegExp("(?:\\s" + unseen + "*){2,}|^" + unseen + "*\\s|\\s" + unseen + "*$", "g");

/** Returns a name cut to a length that a menu can have. Both ends stay, as two names can differ at either. */
function cut(name) {
    return Files.Listing.cut(name, 48, 31);
}

// Names that give the same here look the same. What is only unseen is kept in what is shown, where it joins the letters
// of some scripts and of emoji.
function look(title) {
    const all = new RegExp(unseen, "g");
    return title.replace(all, "").normalize("NFKC").replace(all, "").replace(/\s+/g, " ").trim();
}

/**
 * Returns what each of `networks` is called, by its key. Each has a `key`, its name as `shown` and its `device`. Spaces
 * that would not be noticed are drawn. Two that would look alike have the card or a number, which the first does
 * without. A name that ends in dots is set in quotation marks, so that it is not taken for a line that opens a window.
 */
function titles(networks) {
    const drawn = name => name.replace(blanks, run => run.replace(/\s/g, "\u2423"));
    const named = text => /(\.\.|\u2026)$/.test(look(text)) ? "\u201c" + text + "\u201d" : text;
    const list = networks.map(network => ({ key: network.key, device: network.device,
        title: named(cut(drawn(network.shown))) }));
    // Grouped by their look, which is worked out once for each: a window can hold very many.
    const groups = new Map();
    for (const one of list) {
        const shape = look(one.title);
        groups.set(shape, (groups.get(shape) ?? []).concat(one));
    }
    for (const alike of groups.values()) {
        for (const one of alike.some(other => other.device !== alike[0].device) ? alike : [])
            one.card = one.device;
    }
    for (const one of list)
        one.title += one.card ? " (" + one.card + ")" : "";
    // What is still alike gets a number that no name has already.
    const looks = list.map(one => look(one.title)), taken = new Set(looks), seen = new Set(), found = {};
    list.forEach((one, place) => {
        let title = one.title;
        if (seen.has(looks[place])) {
            let number = 2;
            while (taken.has(look(one.title + " (" + number + ")")))
                number++;
            title = one.title + " (" + number + ")";
            taken.add(look(title));
        }
        seen.add(looks[place]);
        found[one.key] = title;
    });
    return found;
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
