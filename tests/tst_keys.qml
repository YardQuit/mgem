// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Keys
import Mgem.Toolkit

TestCase {
    id: test
    name: "Keys"
    when: windowShown
    visible: true
    width: 600
    height: 500

    readonly property int now: 1800000000
    readonly property int day: 86400

    function key(id: string, more: var): var {
        return Object.assign({ kind: "gpg", id: id, name: id, address: "", others: [], unnamed: 0,
            uses: ["sign", "encrypt", "certify"],
            begins: 0, ends: null, secret: "here", fingerprint: "0123 4567 89AB CDEF 0123 4567 89AB CDEF 0123 4567",
                make: "Ed25519",
            state: "good", trusted: true, typed: id, end: id.slice(-8), own: (more?.secret ?? "here") !== "none", comparable: true,
            shared: [],
            actions: ["renew", "export", "delete"] }, more);
    }

    function ssh(id: string, more: var): var {
        return key(id, Object.assign({ kind: "ssh", make: "Ed25519", uses: ["login"], fingerprint: "SHA256:" + id,
            file: "id_" + id, locked: true, loaded: null, hosts: [], admitted: false, weak: false, exposed: false,
            linked: false, links: [], mismatched: false, crowded: false, certificate: false, trusted: false,
            actions: ["copy", "export", "remake", "password", "backup", "delete"] }, more));
    }

    function date(seconds: real): string {
        return "day " + Math.floor(seconds / day);
    }

    function test_order() {
        const keys = [key("theirs", { secret: "none", ends: now + 5 * day }), key("Later", { ends: now + 20 * day }),
            key("mine"),
            key("ended", { ends: now - 90 * day }), key("back", { ends: now, state: "revoked" }),
                key("card", { secret: "card", ends: now + 30 * day }),
            key("unsaid", { own: false, ends: now })];
        compare(KeyRules.sorted(keys, now).map(one => one.id), ["ended", "Later", "back", "card", "mine", "unsaid", "theirs"]);
        compare(keys[0].id, "theirs", "the list that is given stays as it is");
    }

    function test_ending_data() {
        return [
            { tag: "never", ends: null, text: "Does not end" },
            { tag: "long", ends: 40 * day, text: "Ends day 20873" },
            { tag: "on the thirtieth day", ends: 30 * day, text: "Ends day 20863" },
            { tag: "before it", ends: 30 * day - 1, text: "Ends in 29 days" },
            { tag: "soon", ends: 1.5 * day, text: "Ends in 1 day" },
            { tag: "today", ends: 60, text: "Ends within a day" },
            { tag: "just now", ends: -1, text: "Ended day 20833" }
        ];
    }

    function test_ending(data) {
        compare(KeyRules.ending(key("a", { ends: data.ends === null ? null : now + data.ends }), now, date), data.text);
    }

    function test_detail() {
        const said = more => KeyRules.detail(key("a", more), now, date);
        compare(said({}), "GPG, yours");
        compare(said({ ends: now + 3 * day }), "GPG, ends in 3 days");
        compare(said({ secret: "none" }), "GPG, trusted");
        compare(said({ own: false }), "GPG, yours? Say so", "a secret part does not say it");
        compare(said({ own: false, secret: "part", trusted: false }), "GPG, yours? Say so");
        compare(said({ secret: "none", trusted: false }), "GPG, not verified");
        compare(said({ secret: "none", ends: now - 1 }), "GPG, ended day 20833");
        compare(said({ state: "revoked", ends: now - 1 }), "GPG, taken back");
        compare(said({ state: "unusable" }), "GPG, cannot be used");
    }

    function test_hostile_names() {
        const evil = key("x", { name: "A\u202e\n\u200bb<b>", address: "a@b.c\u0007",
            others: [{ name: "c\nd", trusted: true }],
            typed: "89ABCDEF", fingerprint: "" });
        compare(KeyRules.wholeName(evil), "A\ufffd\ufffd\ufffdb<b> <a@b.c\ufffd>");
        verify(!/[\u202e\u200b\u0007]/.test(KeyRules.facts(evil, now, date)));
        verify(KeyRules.facts(evil, now, date).includes("Also: c\ufffdd."));
        verify(KeyActions.deleting(evil, "Does not end").includes("Type \"89ABCDEF\""));
        verify(!/[\u202e\u200b\u0007]/.test(KeyActions.deleting(evil, "Does not end")
            + KeyActions.question("trust", evil, "") + KeyActions.question("send", evil, "s")));
        compare(KeyRules.nameOf(key("x", { name: "", address: "" })), "Without a name");
    }

    function test_facts() {
        const told = KeyRules.facts(key("Anna", { address: "a@b.c", unnamed: 3,
            others: [{ name: "One", trusted: true }, { name: "Two", trusted: false }] }), now,
            date).split("\n");
        compare(told, ["a@b.c", "For signing and encrypting. Ed25519. Does not end.", "The secret part is here.",
            "0123 4567 89AB CDEF 0123 4567 89AB CDEF 0123 4567",
            "Also: One, Two (not verified) and 3 more."]);
        const told_of = more => KeyRules.facts(key("a", more), now, date).split("\n")
            .filter(line => line.startsWith("Not verified:"));
        compare(told_of({ secret: "none", trusted: false, own: false }), ["Not verified: its fingerprint has not been "
            + "compared with its owner. If it is your own, take in a backup that has the secret part, then choose "
            + "\"This key is mine\"."]);
        compare(told_of({ secret: "none", own: false }), [], "one that is trusted");
        compare(told_of({ own: false, trusted: false }), [], "a secret part is here already");
        compare(told_of({ secret: "none", trusted: false, own: false, known: false }), [], "one that is not taken in");
        compare(told_of({ secret: "none", trusted: false, own: false, state: "revoked" }), []);
        const unsaid = KeyRules.facts(key("Anna", { own: false }), now, date);
        verify(unsaid.includes("your word that it is yours"), unsaid);
        verify(KeyRules.facts(key("a", { secret: "none", comparable: false }), now, date).includes("cannot be trusted"));
        verify(!KeyRules.facts(key("a", { secret: "none" }), now, date).includes("cannot be trusted"));
        // A certificate that takes back a key has less to tell.
        compare(KeyRules.facts({ kind: "gpg", id: "A", name: "", fingerprint: "ABCD", state: "revoked",
            known: false }, now, date),
            "It was taken back and is not to be used any more.\nABCD");
    }

    function test_names_that_look_like_marks() {
        const odd = "%1 %2 %3 %4 %5 %6", evil = key("0123ABCDEF", { name: odd, address: "%2@b.c", typed: odd,
            others: [{ name: "%1 other", trusted: false }], unnamed: 2 });
        const whole = odd + " <%2@b.c>", print = KeyRules.toCompare(evil);
        verify(KeyActions.question("send", evil, "%1.org")
            .startsWith("Send the public part of " + whole + " to %1.org?"));
        compare(KeyActions.question("trust", evil, "").split("\n\n").slice(1),
            [print, whole + "\n%1 other"]);
        verify(KeyActions.question("own", evil, "", []).includes("\n\n" + whole + "\n" + print + "\n\n"));
        verify(KeyActions.question("backup", evil, "").startsWith("Save the secret part of " + whole + " to a file?"));
        const asked = KeyActions.deleting(evil, "Ends %1");
        verify(asked.startsWith("Delete the key " + whole + "?\nEnds %1.\n" + print + "\n\nIts secret part"), asked);
        verify(asked.endsWith("Type \"" + odd + "\" to delete it, or the end of the fingerprint, 23ABCDEF:"), asked);
        verify(KeyRules.beforeTaking([key("a", { name: odd, address: "%2@b.c", known: true, private: false,
            changes: { names: { count: 1, some: ["%2 %1"] }, dropped: { count: 1, some: ["%1"] } } })], date)
            .startsWith(whole + ":\nNew names: %2 %1. Names that are taken back: %1."));
    }

    function test_deleting_says_what_stays() {
        const mine = key("b", { name: "Anna", address: "a@b.c", fingerprint: "AAAA BBBB" });
        const boss = key("c", { name: "Boss", own: false, secret: "part", fingerprint: "CCCC DDDD" });
        const deleting = one => KeyActions.deleting(one, "", [one, mine, mine, boss]);
        const used = key("a", { shared: ["b", "ssh"] }), unsaid = key("a", { own: false });
        const uses = "for your key Anna <a@b.c> (AAAA BBBB) and logging in with SSH";
        verify(deleting(used).includes("also used " + uses + " stays."), deleting(used));
        verify(deleting(used).includes("never be read again"));
        verify(!deleting(used).includes("first"), "one's own keys and SSH are not to go");
        verify(KeyActions.sentence("password", used, "", [mine]).endsWith("new one " + uses + "."));
        verify(!deleting(key("a")).includes("stays"));
        verify(deleting(unsaid).includes("stays, as you have not said that the key is yours"));
        verify(!deleting(unsaid).includes("never be read again"));
        // A key of somebody else holds a part of one's own.
        const held = deleting(key("a", { shared: ["c"] }));
        verify(held.includes("also used for the key Boss (not said to be yours, CCCC DDDD) stays. " +
            "Delete what is not said to be yours first, and nothing of this key stays."), held);
        const both = deleting(key("a", { shared: ["b", "c", "mail"] }));
        verify(both.includes("used for the key Boss (not"), both);
        verify(both.includes(" and your key Anna <a@b.c> (AAAA BBBB) and a certificate for mail (S/MIME) stays. " +
            "Delete what is not said to be yours first, and nothing stays for that."), both);
        // Nobody is told to say that such a key is theirs.
        const theirs = deleting(key("a", { own: false, secret: "part", shared: ["b"] }));
        verify(theirs.includes("stays. It is also used for your key Anna"), theirs);
        verify(!theirs.includes("say so first"), theirs);
        verify(KeyActions.all.delete.doneKept.includes("still here"));
    }

    function test_a_secret_part_that_is_not_only_its_own() {
        const mine = key("b", { name: "Anna", address: "a@b.c", fingerprint: "AAAA BBBB" });
        const asked = shared => KeyActions.question("own", key("new", { name: "Boss", own: false, secret: "part",
            shared: shared }), "", [mine]);
        verify(asked(["b"]).includes("also used for your key Anna <a@b.c> (AAAA BBBB). Anybody can"), asked(["b"]));
        for (const what of ["most likely not yours", "a new password for it is also", "signed are trusted"])
            verify(asked(["b"]).includes(what), what);
        verify(asked(["ssh"]).includes("also used for logging in with SSH. "), asked(["ssh"]));
        verify(asked(["mail"]).includes("also used for a certificate for mail (S/MIME). "));
        // One's own key from a backup can have been given to SSH already.
        verify(asked(["ssh", "mail"]).includes("so this key may not be yours. If you say that it is, a new"));
        verify(asked(["ssh", "b"]).includes("so this key is most likely not yours. If"));
        verify(!asked([]).includes("also used"));
        const many = Array.from({ length: 30 }, (_, at) => key("k" + at, { name: "N".repeat(300),
            address: "n".repeat(300), own: at === 29, fingerprint: at === 29 ? "MINE" : "F" }));
        const long = KeyActions.question("own", key("new", { own: false, shared: many.map(one => one.id) }), "", many);
        verify(long.includes("your key ") && long.includes("MINE") && long.includes("28 more keys"), long);
        verify(long.length < 1000, long.length);
    }

    function test_what_is_missing_for_a_key_to_be_ones_own() {
        const told = more => KeyRules.facts(key("a", Object.assign({ own: false }, more)), now, date);
        verify(told().includes("Both parts are here. All that is missing is your word that it is yours."), told());
        verify(told({ secret: "card" }).includes("on a card. All that is missing is your word"),
            told({ secret: "card" }));
        const part = told({ secret: "part" });
        verify(part.includes("not all of it") && !part.includes("Both parts"), part);
        // Such a key is most likely somebody else's, so it is not made to sound like a formality.
        const shared = told({ shared: ["ssh"] });
        verify(shared.includes("also used elsewhere") && !shared.includes("All that is missing"), shared);
    }

    function test_which_keys_are_asked_about_after_taking_in() {
        const found = id => ({ id: id, private: true });
        const here = [key("unsaid", { own: false, actions: ["own", "delete"] }),
            key("second", { own: false, secret: "part", actions: ["own", "delete"] }),
            key("mine"), key("public", { secret: "none" }), key("older", { own: false, actions: ["own"] })];
        compare(KeyRules.toBeAsked([found("second"), found("unsaid"), found("mine"), found("gone")], here),
            ["second", "unsaid"]);
        compare(KeyRules.toBeAsked([{ id: "older", private: false }, { id: "public", private: false }], here), [],
            "only what came with a secret part");
    }

    function test_another_key_with_the_same_name() {
        const print = "AAAA BBBB CCCC DDDD EEEE FFFF 0000 1111 2222 3333";
        const mine = key("mine", { name: "Anna Lind", address: "anna@example.org", fingerprint: print });
        const asked = (more, keys) => KeyActions.question("own", key("new", Object.assign({ own: false }, more)), "", keys);
        verify(asked({ name: "Anna", address: "Anna@Example.org" }, [mine]).includes(KeyRules.toCompare(mine)));
        verify(asked({ name: "anna lind", address: "x@y.z" }, [mine]).includes("another key by that name"));
        verify(!asked({ name: "Bo", address: "" }, [mine, key("none", { name: "", address: "" })]).includes("another key"));
        verify(!asked({ name: "Anna Lind" }, [Object.assign({}, mine, { own: false })]).includes("another key"));
        verify(asked({ secret: "part" }, []).includes("Not all of its secret part"));
    }

    function test_an_ssh_key_tells_where_else_it_is_and_how_ssh_finds_it() {
        const told = more => KeyRules.facts(ssh("a", more), now, date);
        verify(!told().includes("also in") && !told().includes("config"), told());
        verify(told({ also: ["Kim.pub"] }).includes("Its public part is also in Kim.pub."),
            told({ also: ["Kim.pub"] }));
        const lost = told({ setting: "IdentityFile ~/.ssh/keys/work" });
        verify(lost.includes("ssh does not find it by itself. For that, ~/.ssh/config needs the line:\n"
            + "IdentityFile ~/.ssh/keys/work"), lost);
        verify(KeyActions.deleting(ssh("a", { also: ["Kim.pub"] }), "Does not end", [])
            .includes("Its public part is also in Kim.pub, which stays."));
    }

    function test_taking_a_last_copy_from_the_agent_is_asked_about() {
        const asked = more => KeyActions.question("unload", ssh("a", more), "", []);
        compare(asked({}), "", "the key stays in its file");
        for (const secret of ["none", "unsure", "unread"]) {
            const told = asked({ secret: secret, own: false });
            verify(told.includes("No file here has its secret part") && told.includes("last copy"), secret);
            verify(!KeyActions.sentence("unload", ssh("a", { secret: secret }), "", []).includes("stays in its file"));
        }
    }

    function test_a_key_whose_file_has_moved_is_the_same() {
        const old = ssh("print/kim", { fingerprint: "SHA256:k" });
        const moved = ssh("print/keys%2Fkim", { fingerprint: "SHA256:k" });
        const other = ssh("other", { fingerprint: "SHA256:o" });
        compare(KeyRules.sameKey(old, [other, moved]).id, "print/keys%2Fkim");
        compare(KeyRules.sameKey(old, [moved, old]).id, "print/kim", "the file that it was, when that is there");
        compare(KeyRules.sameKey(old, [other]), undefined);
        compare(KeyRules.sameKey(ssh("x", { fingerprint: "" }), [ssh("y", { fingerprint: "" })]), undefined);
        compare(KeyRules.sameKey(undefined, [old]), undefined);
    }

    function test_taking_in_a_key_tells_of_the_copy_that_is_made() {
        const found = more => ssh("a", Object.assign({ secret: "none", known: false, private: true, here: "",
            copy: "id_ed25519", changes: null }, more));
        const told = KeyRules.beforeTaking([found({})], date);
        verify(told.includes("A copy is made as ~/.ssh/id_ed25519. The file that you chose stays where it is."), told);
        verify(KeyRules.facts(found({}), now, date).includes("A copy is made as ~/.ssh/id_ed25519."));
        verify(KeyRules.beforeTaking([found({ copy: "" })], date)
            .includes("A copy is made in ~/.ssh, under a name that no file there has."));
        const here = found({ here: "keys/private.key", copy: "" });
        compare(KeyRules.beforeTaking([here], date), "", "nothing is asked of what is not taken in");
        verify(KeyRules.facts(here, now, date).includes("It is here already, as keys/private.key."));
        compare(KeyRules.refusal("present", { name: "keys/private.key" }),
            "That key is here already, as keys/private.key.");
        compare(KeyRules.refusal("present"), "That key is here already.");
    }

    function test_a_key_that_ssh_does_not_find_is_told_of() {
        const line = "IdentityFile ~/.ssh/work/mine";
        const told = KeyRules.unfound(ssh("a", { setting: line }));
        verify(told.includes("~/.ssh/config") && told.endsWith("\n" + line), told);
        compare(KeyRules.unfound(ssh("a", { setting: "" })), "");
        compare(KeyRules.unfound(undefined), "");
        for (const problem of ["nofolder", "inuse", "reserved", "pubname", "slash", "leading", "control", "long"])
            verify(KeyRules.refusal(problem) !== KeyRules.refusal("failed"), problem);
    }

    function test_a_folder_has_a_short_button() {
        compare(KeyRules.folderName(""), "~/.ssh");
        compare(KeyRules.folderName("work"), "work");
        const told = KeyRules.folderName("a-folder-with-a-long-name/and-one-below");
        compare(told.length, 18);
        verify(told.startsWith("\u2026") && told.endsWith("and-one-below"), told);
        for (const problem of ["certname", "odd", "included", "untold", "halfway", "unfinished"])
            verify(KeyRules.refusal(problem) !== KeyRules.refusal("failed"), problem);
    }

    function test_long_names_leave_room() {
        const long = "Anna " + "x".repeat(300) + " Lind";
        const evil = key("k", { name: long, address: long, others: Array(19).fill({ name: long, trusted: false }),
            unnamed: 7 });
        compare(KeyRules.brief("a".repeat(60)).length, 60);
        const cut = KeyRules.brief(long);
        compare(cut.length, 60);
        verify(cut.startsWith("Anna x") && cut.endsWith("x Lind") && cut.includes("\u2026"));
        const names = { count: 26, some: [long, long, long] };
        const asked = KeyRules.beforeTaking([key("k", { name: long, address: long, known: true, private: false,
            changes: { names: names } })], date);
        verify(asked.length < 500, asked);
        verify(asked.includes(" and 23 more."), asked);
        for (const action of ["send", "own", "backup"])
            verify(KeyActions.question(action, evil, "server", []).length < 700, action);
        verify(KeyActions.deleting(evil, "Does not end").length < 700);
        // Those that are to be trusted are all there, and after the fingerprint.
        const trust = KeyActions.question("trust", evil, "", []);
        compare(trust.split(long).length - 1, 21);
        verify(trust.indexOf(KeyRules.toCompare(evil)) < 250);
        const lines = KeyRules.facts(evil, now, date).split("\n");
        compare(lines[3], evil.fingerprint);
        verify(lines[4].endsWith(" and 23 more."), lines[4]);
    }

    function test_found() {
        const as = more => KeyRules.foundAs(key("a", Object.assign({ known: false, private: false, changes: null,
            own: false }, more)));
        compare(as({}), "New");
        compare(as({ known: true }), "Here already");
        compare(as({ known: true, changes: { added: 1 } }), "Changes the one here");
        compare(as({ known: true, private: true }), "With the secret part");
        compare(as({ state: "revoked", private: true }), "Taken back");
    }

    function test_before_taking() {
        const asks = (...more) => KeyRules.beforeTaking(more.map((one, at) => key("k" + at, Object.assign({ known: true,
            private: false, changes: null }, one))), date);
        compare(asks({}), "", "nothing is asked when nothing changes");
        verify(asks({ changes: { revoked: true } }).includes("cannot be undone"));
        compare(asks({ changes: { lost: 1, ends: [now], added: 2 } }),
            "k0:\nParts that are taken back: 1. This cannot be "
            + "undone. New parts: 2. Its new end is day 20833.\n\nTake it in?");
        verify(asks({ changes: { ends: [null] } }).includes("does not end any more"));
        verify(asks({ known: false, private: true }).includes("backup of your own"));
        // The one that does most is not among those that are left out.
        const many = asks(...Array(5).fill({ changes: { added: 1 } }), { changes: { revoked: true } });
        verify(many.startsWith("k5:\nThe key here is taken back."), many);
        verify(many.endsWith("Others that change: 2.\n\nTake them in?"), many);
    }

    function test_file_names() {
        compare(KeyRules.fileName(key("Åsa Öberg"), "export"), "asa-oberg.asc");
        compare(KeyRules.fileName(key("../../etc/x y"), "backup"), "etc-x-y-secret.asc");
        compare(KeyRules.fileName(key("Анна"), "revocation"), "key-revocation.asc");
    }

    function test_ssh_facts() {
        const told = more => KeyRules.facts(ssh("a", more), now, date).split("\n");
        compare(told({}), ["Ed25519. The file id_a in ~/.ssh.", "SHA256:a",
            "The secret part is here. It is locked with a password."]);
        compare(told({ hosts: ["work", "*"], loaded: true }).slice(2),
            ["The secret part is here. It is locked with a password. ssh-agent has it.", "Used for: work, *."]);
        verify(told({ locked: false })[3].startsWith("It has no password"));
        verify(told({ weak: true })[3].startsWith("Its kind is weak"));
        compare(told({ exposed: true }), ["Others on this computer can read the file of this key, so ssh does not use it.", "SHA256:a"]);
        verify(told({ mismatched: true })[3].includes("another key"));
        verify(told({ crowded: true })[3].includes("more in it than one key"));
        verify(told({ fingerprint: "", make: "" })[1].includes("of an old form"));
        const beside = told({ secret: "unsure", own: false, locked: null });
        verify(beside[2].includes("may be the secret part") && !beside[2].includes("is here"), beside[2]);
        compare(told({ certificate: true, secret: "none", locked: null }),
            ["Certificate for Ed25519. The file id_a in ~/.ssh.", "SHA256:a"]);
        const found = KeyRules.facts(ssh("a", { file: undefined, secret: "none", known: false, private: true,
            changes: null }), now, date);
        verify(found.includes("backup of your own") && !found.includes("undefined"), found);
        verify(!/[\u202e\n]/.test(KeyRules.wholeName(ssh("a", { name: "x\u202e", file: "y\n" }))));
    }

    function test_ssh_in_the_list() {
        const as = more => KeyRules.detail(ssh("a", more), now, date);
        compare([as({}), as({ weak: true }), as({ secret: "none", own: false }), as({ certificate: true }),
            as({ state: "unusable" })], ["SSH, yours", "SSH, weak", "SSH, public part", "SSH, certificate",
            "SSH, cannot be used"]);
        compare(KeyRules.due([ssh("a", { ends: null })], now, []), [], "the reminder leaves them out");
        compare(KeyRules.wholeName(ssh("a", { name: "Anna" })), "Anna (id_a)");
        compare(KeyRules.wholeName(ssh("a", { name: "id_a" })), "id_a");
        compare(KeyRules.fileName(ssh("a b"), "export"), "a-b.pub");
        compare(KeyRules.fileName(ssh("a b"), "backup"), "a-b-secret.key");
    }

    function test_ssh_actions() {
        const known = ssh("a", { hosts: ["work"], admitted: true });
        for (const id of ["copy", "export", "load", "unload", "remake", "password", "backup", "delete"]) {
            verify(KeyActions.sentence(id, known, "", []).length > 20, id);
            verify(KeyActions.outcome(id, known, false).length > 10, id);
            // Taking a key from the agent is asked about only when the agent may have the last copy.
            compare(KeyActions.question(id, known, "", []) !== "",
                Boolean(KeyActions.about(id, known).agrees) && id !== "unload", id);
            // Nothing is said of an SSH key that holds for GPG alone.
            for (const text of [KeyActions.sentence(id, known, "", []), KeyActions.outcome(id, known, false),
                    KeyActions.question(id, known, "", [])])
                verify(!/encrypt|sign/.test(text), id + text);
        }
        for (const text of [KeyActions.question("remake", known, "", []), KeyActions.outcome("remake", known, false)]) {
            verify(text.includes("use this key for: work. It may log in to this account."), text);
            verify(text.includes("Other places that have it are not known here"), text);
        }
        verify(KeyActions.question("remake", ssh("a"), "", []).includes("does not know which places have it"));
        for (const [stays, words] of [["", "The key is deleted."], ["link", "still in the file that it led to"],
                ["agent", "ssh-agent still has the key"], ["unsure", "cannot be told"]])
            verify(KeyActions.outcome("delete", known, stays).includes(words), stays);
        verify(KeyActions.sentence("load", known, "", []).includes("sshcontrol"));
        for (const problem of ["crowded", "occupied", "placeless"])
            verify(KeyRules.refusal(problem) !== KeyRules.refusal("failed"), problem);
        verify(KeyActions.question("remake", ssh("a", { name: "%1 %2" }), "", []).includes("place of %1 %2 (id_a)?"));
    }

    function test_putting_a_key_on_a_computer() {
        const states = ["there", "done", "password", "unlocked", "closed", "cancelled", "prompt", "odd", "keysonly", "nokeys",
            "refused", "ended", "untrusted", "unsure", "unkept", "unreached", "cutoff", "heldoff", "failed", "settings", "broken"];
        const told = (state, more) => StepRules.outcome(Object.assign({ state: state, port: "2222" }, more), "atelier");
        for (const state of states) {
            const one = told(state, { text: "%1 <b>x</b>" });
            verify(one.title.length > 5 && !/%[1-9]/.test(one.title), state);
            verify(one.words.startsWith("%1 <b>x</b>") || !/%[1-9]|undefined/.test(one.words), one.words);
            compare(one.quoted, one.words.endsWith("says:") ? "%1 <b>x</b>" : "", state);
            compare(one.wrong, !["there", "done", "ended"].includes(state), state);
            compare(one.actions.filter(action => action.primary).length, state === "broken" ? 0 : 1, state);
            verify(!["untrusted", "unsure"].includes(state) || one.actions.length === 1, "there is no way on past a fingerprint");
            // What asks the computer again is no way past a fingerprint.
            verify(one.actions.every(action => ["back", "again", "use", "done", "export"].includes(action.id)), state);
        }
        verify(told("unreached").words.endsWith("at port 2222."));
        verify(told("unreached", { text: "Connection refused" }).words.endsWith("\n\nssh or that computer says:"));
        compare(told("unreached", { text: "Connection refused" }).quoted, "Connection refused");
        compare(states.filter(state => told(state, { text: "x" }).quoted !== ""), ["odd", "untrusted", "unreached", "cutoff", "failed"]);
        for (const state of states)
            verify(!told(state, { text: "x" }).words.includes("ssh says"), "the words of that computer are not ssh's own");
        compare(told("odd", { text: "a\u202eb\nc" }).quoted, "a\ufffdb\nc");
        const changed = forgets => told("changed", { kept: [{ kind: "ED25519", print: "SHA256:old" }], shown: { kind: "ED25519", print: "SHA256:new" },
            forgets: forgets });
        compare(changed(true).actions.map(action => action.id), ["forget", "back"]);
        compare(changed(false).actions.map(action => action.id), ["back"]);
        verify(changed(true).actions[1].primary && !changed(true).actions[0].primary);
        verify(changed(true).words.includes("Kept here:\nSHA256:old\nShown now:\nSHA256:new"));
        const kinds = told("changed", { kept: [{ kind: "RSA", print: "SHA256:a" }, { kind: "ED25519", print: "SHA256:b" }],
            shown: { kind: "ED25519", print: "SHA256:c" }, forgets: true });
        verify(kinds.words.includes("Kept here:\nRSA SHA256:a\nED25519 SHA256:b\nShown now:\nED25519 SHA256:c"));
        const taken = StepRules.outcome({ state: "changed", shown: { kind: "ED25519", print: "SHA256:new" } }, "atelier");
        verify(!taken.words.includes("Kept here") && taken.actions.length === 1, "one that was taken back has none that is kept");
        verify(StepRules.meeting({ shown: { kind: "ED25519", print: "SHA256:new" } }, "a%2").includes("not met a%2 before"));
    }

    function test_where_a_computer_is() {
        const box = { account: "anna", address: "192.0.2.1", port: "22" };
        compare(StepRules.where(box), "anna at 192.0.2.1");
        compare(StepRules.where(Object.assign({}, box, { port: "" })), "anna at 192.0.2.1");
        compare(StepRules.whole("atelier", Object.assign({}, box, { port: "2222" })), "atelier: anna at 192.0.2.1, port 2222");
        compare(StepRules.whole("192.0.2.1", box), "anna at 192.0.2.1");
        const named = Object.assign({ name: "box" }, box);
        compare(StepRules.used(named, {}), "Programs that use SSH now reach anna at 192.0.2.1 by the name box, with this key.");
        verify(StepRules.used(named, { port: "99", key: "" }).endsWith("ssh uses the port 99, another key."));
        verify(StepRules.used(named, { said: "Bad" }).endsWith("It says: Bad"));
        verify(KeyRules.refusal("pointed", { name: "a%1" }).startsWith("a%1 is a link"));
        compare(["box.example.org", "192.0.2.1", "fe80::1", "box"].map(StepRules.proposed), ["box", "", "", "box"]);
    }

    function test_renaming_a_key() {
        const change = { moves: [["a", "b"], ["a.pub", "b.pub"]], doubtful: [], usual: false, lines: [
            { file: "~/.ssh/config", numbers: [4, 11], was: "IdentityFile ~/.ssh/a", becomes: "IdentityFile ~/.ssh/b" },
            { file: "~/.ssh/more", numbers: [2], was: "x", becomes: "y" }] };
        const asked = StepRules.renaming(change);
        verify(asked.startsWith("Rename a and a.pub to b and b.pub?\n\nIn ~/.ssh/config, lines 4 and 11 change from\n  IdentityFile ~/.ssh/a\nto\n"), asked);
        verify(asked.includes("In ~/.ssh/more, line 2 changes from"), asked);
        verify(asked.endsWith("\nto\n  y"), asked);
        const more = StepRules.renaming(Object.assign(change, { usual: true,
            doubtful: [{ file: "~/.ssh/config", number: 7, line: "IdentityFile ~/.ssh/%u" }] }));
        verify(more.includes("They stay as they are:\n  ~/.ssh/config, line 7: IdentityFile ~/.ssh/%u\n\n"), more);
        verify(more.endsWith("ssh tries a key by the name a without being told of it, and one by the name b only where " +
            "its settings name it."), more);
    }

    function test_the_page_of_a_step() {
        const page = createTemporaryObject(stepPage, test);
        const acted = signalSpy.createObject(test, { target: page, signalName: "acted" });
        page.fields = [{ id: "one", name: "One", text: "a" }, { id: "two", name: "Two", text: "" }];
        page.actions = [{ id: "back", name: "Back" }, { id: "go", name: "Go", primary: true }];
        page.begin();
        compare([page.entries.one, page.entries.two], ["a", ""]);
        keyClick(Qt.Key_Return);
        compare(acted.count, 0, "a Return that was meant for the step before does nothing");
        wait(550);
        keyClick("b");
        compare(page.entries.one, "ab");
        keyClick(Qt.Key_Tab);
        keyClick("c");
        compare(page.entries.two, "c");
        keyClick(Qt.Key_Return);
        compare(acted.signalArguments.map(all => all[0]), ["go"]);
        page.put("one", "z");
        compare(page.entries.one, "z");
        page.actions = [{ id: "go", name: "Go", primary: true, off: true }];
        keyClick(Qt.Key_Return);
        compare(acted.count, 1, "nor one while the button is off");
        page.fields = [];
        page.actions = [{ id: "done", name: "Done", primary: true }];
        page.begin();
        wait(550);
        keyClick(Qt.Key_Return);
        compare(acted.signalArguments.map(all => all[0]), ["go", "done"], "without boxes the page has the keyboard");
        page.height = 100;
        page.words = Array(30).fill("x").join("\n");
        verify(page.low, "what has no room scrolls");
        page.height = 400;
        page.words = "atelier says:";
        page.quoted = "MGEM asks:\n" + Array(300).fill("word").join(" ");
        const words = findChild(page, "words"), quoted = findChild(page, "quoted");
        verify(quoted.mapToItem(page, 0, 0).x > words.mapToItem(page, 0, 0).x + 10, "the words of others are set in");
        verify(quoted.lineCount > 3 && quoted.mapToItem(page, quoted.width, 0).x <= page.width - 18, "every line of them");
        page.actions = [{ id: "back", name: "Cancel", primary: true }, { id: "yes", name: "Yes", held: true }];
        page.begin();
        verify(!findChild(page, "act-yes").enabled, "a click that was meant for what was there before is no yes");
        tryVerify(() => findChild(page, "act-yes").enabled, 2000);
        page.quoted = "";
        acted.destroy();
    }

    Component { id: stepPage; StepPanel { width: 500; height: 400 } }
    Component { id: signalSpy; SignalSpy {} }

    function test_deleting_an_ssh_key() {
        const asked = (more, keys = []) => KeyActions.deleting(ssh("a", more), "Does not end", keys);
        verify(asked({}).includes("you cannot log in any more"), asked({}));
        verify(asked({}).endsWith("Type \"a\" to delete it:"), "the end of the fingerprint is the same here");
        verify(asked({ typed: "Anna", end: "" }).endsWith("Type \"Anna\" to delete it:"));
        verify(asked({ typed: "Anna" }).endsWith("Type \"Anna\" to delete it, or the end of the fingerprint, a:"));
        verify(asked({ linked: true }).includes("Only the link is deleted"));
        verify(!asked({ linked: true }).includes("cannot log in"));
        for (const secret of ["none", "unsure"])
            verify(asked({ secret: secret, own: false }).includes("Only this public part is deleted."), secret);
        verify(asked({ links: ["one", "two"] }).includes("will lead nowhere: one, two."));
        verify(!asked({}).includes("lead nowhere"));
        verify(asked({ fingerprint: "", end: "" }).includes("does not say which key it is"));
        verify(asked({ shared: ["b"] }, [ssh("b")]).includes("also in id_b, which stays."));
    }

    function test_due() {
        const ids = (more, told = []) => KeyRules.due([key("a", more)], now, told).map(one => one.id);
        compare(ids({ ends: now + 29 * day }), ["a"]);
        compare(ids({ ends: now + 31 * day }), []);
        compare(ids({ ends: null }), []);
        compare(ids({ ends: now - 5 * day }), ["a"], "one that has just ended");
        compare(ids({ ends: now - 40 * day }), [], "but not for ever");
        compare(ids({ ends: now, secret: "none" }), [], "never for others");
        compare(ids({ ends: now, state: "revoked" }), []);
        compare(ids({ ends: now, actions: ["export"] }), [], "one that is not to be renewed here");
        compare(ids({ ends: now + day }, ["a"]), [], "once a day");
        compare(ids({ ends: now + day }, ["b"]), ["a"]);
    }

    function test_remembered() {
        const text = KeyRules.remembered("2027-01-01", ["a", "b"]);
        compare(KeyRules.toldOn("2027-01-01", text), ["a", "b"]);
        compare(KeyRules.toldOn("2027-01-02", text), []);
        for (const odd of ["", "{", "null", "[]", '{"day":"2027-01-01"}'])
            compare(KeyRules.toldOn("2027-01-01", odd), [], odd);
    }

    function test_reminder() {
        const keys = Array.from({ length: 7 }, (_, at) => key("k" + at, { ends: now + at * day }));
        verify(KeyRules.reminder(keys.slice(0, 1), now, date).startsWith("A key of yours is to be renewed."));
        const lines = KeyRules.reminder(keys, now, date).split("\n");
        compare(lines.length, 8);
        compare(lines[4], "k2: ends in 2 days.");
        compare(lines[7], "And 2 more.");
    }

    function test_every_action_says_what_comes_after() {
        for (const [id, action] of Object.entries(KeyActions.all)) {
            verify(KeyActions.sentence(id, key("a"), "the server").length > 20, id);
            verify(KeyActions.outcome(id, key("a"), false).length > 10, id);
            compare(KeyActions.question(id, key("a"), "the server", []) !== "", Boolean(action.agrees), id);
        }
        for (const id of ["send", "backup", "trust", "own"])
            verify(KeyActions.question(id, key("a"), "the server", []) !== "", id);
        verify(KeyActions.question("send", key("a"), "keys.example").includes("keys.example"));
        verify(KeyActions.question("trust", key("a"), "").includes("0123 4567 89AB CDEF 0123\n"));
        verify(KeyActions.deleting(key("a"), "").includes("never be read again"));
        verify(!KeyActions.deleting(key("a", { secret: "none" }), "").includes("never be read again"));
    }

    function test_problems() {
        compare(KeyRules.refusal("wrong"), "The password was wrong, so it was not done.");
        compare(KeyRules.refusal("something new"), KeyRules.refusal("failed"));
    }

    Component { id: panels; ListPanel { width: 600; height: 500; asked: "Name" } }

    function test_room_for_words() {
        const usual = createTemporaryObject(panels, test), more = createTemporaryObject(panels, test, { wordLines: 4 });
        fuzzyCompare(findChild(more, "words").height - findChild(usual, "words").height, Theme.fontSize * 2.8, 0.01);
        for (const panel of [usual, more]) {
            panel.words = "one\ntwo\nthree\nfour\nfive";
            const words = findChild(panel, "words");
            compare(words.lineCount, 5);
            verify(words.height >= words.implicitHeight, "none is cut");
            verify(findChild(panel, "entry").y >= words.y + words.height);
        }
    }

    // As in a grid of four windows on a small screen.
    Component {
        id: tile
        ListPanel {
            width: 412
            height: 300
            label: "Reminder"
            searchable: true
            wordLines: 11
            choices: ["Super+Return", "Super+Shift+Return", "Ctrl+Alt+Return"]
            choiceLines: 2
            items: ["a", "b", "c", "d", "e"].map(name => ({ name: name.repeat(60), value: name }))
            chosen: "a"
            words: "What can be done with this one. ".repeat(12)
            actions: ["Delete...", "Settings...", "Back", "Another key", "Do it"].map((name, at) => ({ id: "a" + at, name: name }))
        }
    }

    function test_low_and_narrow() {
        const panel = createTemporaryObject(tile, test);
        verify(panel.low);
        verify(findChild(panel, "list").height >= 4 * findChild(panel, "list").rowHeight, "the list keeps some rows");
        const parts = ["heading", "words", "choice0", "choice2", "act-a0", "act-a4"].map(name => findChild(panel, name));
        for (const part of parts) {
            const place = part.mapToItem(panel.contentItem, 0, 0);
            verify(place.x >= 0 && place.x + part.width <= panel.width, part.objectName + " is within the sides");
            verify(place.y >= 0 && place.y + part.height <= panel.contentHeight, part.objectName + " can be scrolled to");
        }
        verify(findChild(panel, "heading").lineCount > 1, "a long name is seen whole");
        verify(findChild(panel, "words").height >= findChild(panel, "words").implicitHeight);
        panel.follow();
        findChild(panel, "act-a4").forceActiveFocus();
        tryVerify(() => {
            const button = findChild(panel, "act-a4");
            return Places.topIn(button, panel.contentItem) + button.height <= panel.contentY + panel.height;
        }, 1000, "what has the keyboard comes into view");
        panel.height = 900;
        verify(!panel.low);
        compare(panel.contentY, 0);
    }
}
