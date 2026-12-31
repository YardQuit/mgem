// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Firewall
import Mgem.Ssh
import Mgem.System
import Mgem.Users

TestCase {
    name: "System"

    function test_a_helper_that_ends() {
        let ends = [], now = 1e12;
        const end = after => {
            now += after;
            ends = HelperRules.remembered(ends, now);
            return HelperRules.pauseAfter(ends);
        };
        compare([1, 2, 3, 4, 5].map(() => end(2000)), [1000, 1000, 1000, 1000, 1000]);
        const long = end(2000);
        verify(long > 300000 && long <= 3600000, "it is tried again, and not at once");
        compare([1, 2, 3, 4, 5].map((_, i) => end(i === 0 ? long : 2000)), [1000, 1000, 1000, 1000, 1000]);
        compare(HelperRules.remembered([now + 5000], now), [now], "a clock that was put back");
    }

    function test_zone() {
        const active = { home: { interfaces: ["wlan0"] }, lab: { interfaces: ["eth0"] }, trusted: { sources: ["10.0.0.0/8"] } };
        compare(FirewallRules.zoneOf("home", active), "home");
        compare(FirewallRules.zoneOf("public", active), "home", "the usual one is not in use");
        compare(FirewallRules.zoneOf("public", {}), "public");
        compare(FirewallRules.zoneOf("home", active, "eth0"), "lab", "that of the network goes first");
        compare(FirewallRules.zoneOf("public", active, "tun0"), "home");
    }

    function test_network() {
        const head = "Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT\n";
        const read = (lines, routes = []) => FirewallRules.network(head
            + routes.map(([device, metric]) => `${device}\t00000000\t0100A8C0\t0003\t0\t0\t${metric}\t00000000\t0\t0\t0\n`).join("")
            + "\n" + lines.join("\n") + "\n");
        compare(read([]), null);
        compare(read(["1-a:tun:tailscale0:tailscale0", "2-b:loopback:lo:lo"]), null);
        const wifi = "3-c:802-11-wireless:wlan0:Caf\\: 5\\\\6";
        compare(read(["1-a:tun:tun0:tun0", wifi]), { uuid: "3-c", device: "wlan0", name: "Caf: 5\\6" });
        compare(read([wifi, "4-d:802-3-ethernet:eth0:Wired"]).uuid, "4-d", "without a route, a cable goes first");
        const several = [wifi, "4-d:802-3-ethernet:eth0:Wired", "5-e:bridge:br0:br0", "6-f:tun:tun0:tun0"];
        compare(read(several, [["eth0", 700], ["wlan0", 600]]).device, "wlan0", "the one that leads out goes first");
        compare(read(several, [["tun0", 50], ["br0", 425]]).device, "br0", "and never a tunnel");
    }

    function test_zones() {
        const items = FirewallRules.zoneItems(["work", "drop", "home"], "home", "drop");
        compare(items.map(item => [item.name, item.detail, item.marked]), [["drop", "Usual", false], ["home", "In use", true], ["work", "", false]]);
        compare(FirewallRules.allows({ target: "ACCEPT", services: ["ssh"], ports: [["1-65535", "tcp"]] }), "Lets in everything.");
        compare(FirewallRules.allows({ target: "default" }), "Answers only to ping.");
        compare(FirewallRules.allows({ target: "DROP" }), "Lets nothing in.");
        compare(FirewallRules.allows({ target: "default", services: ["ssh", "mdns"], ports: [["80", "tcp"]] }), "Allows mdns, ssh, port 80/tcp.");
        compare(FirewallRules.allows({ target: "DROP", rules_str: ["rule"] }), "It has rules that are not shown here.");
        compare(FirewallRules.allows({ target: "default", services: ["ssh"], ports: [["1025-65535", "udp"]] }),
            "Lets in ports 1025-65535/udp. Allows ssh.");
    }

    function test_open_zones_data() {
        const rule = text => ({ rules_str: [text] });
        return [
            { tag: "target", settings: { target: "ACCEPT" }, open: true },
            { tag: "protocol", settings: { protocols: ["tcp"] }, open: true },
            { tag: "gre", settings: { protocols: ["gre"] }, open: false },
            { tag: "all ports", settings: { ports: [["1-65535", "tcp"]] }, open: true },
            { tag: "a few ports", settings: { ports: [["22", "tcp"], ["6000-6010", "tcp"]] }, open: false },
            { tag: "rule for all", settings: rule('rule family="ipv4" source address="0.0.0.0/0" accept'), open: true },
            { tag: "short rule", settings: rule('rule priority="1" accept'), open: true },
            { tag: "source port", settings: rule('rule source-port port="1-65535" protocol="tcp" accept'), open: true },
            { tag: "rule for a service", settings: rule('rule service name="ssh" accept'), open: false },
            { tag: "rule for a port", settings: rule('rule port port="22" protocol="tcp" accept'), open: false },
            { tag: "refusal", settings: rule('rule family="ipv4" reject'), open: false }
        ];
    }

    function test_open_zones(data) {
        compare(FirewallRules.openings(data.settings).length > 0, data.open);
    }

    function test_firewall_list() {
        const items = FirewallRules.items(["ssh", "http", "Samba", "dns"], { services: ["ssh", "http"], ports: [["1025-65535", "tcp"]] },
            { services: ["ssh", "dns"], ports: [] });
        compare(items.map(item => [item.value, item.detail]), [["port:1025-65535/tcp", "Allowed until a restart"], ["service:dns", "Allowed after a restart"],
            ["service:http", "Allowed until a restart"], ["service:ssh", "Allowed"], ["service:Samba", ""]]);
        compare(items[0].name, "Port 1025-65535 (tcp)");
        compare(items.map(item => item.marked), [true, false, true, true, false]);
        compare(FirewallRules.parts("port:1025-65535/tcp"), { kind: "Port", given: ["1025-65535", "tcp"] });
        compare(FirewallRules.parts("service:ssh"), { kind: "Service", given: ["ssh"] });
        compare(FirewallRules.parts("port:x"), null);
    }

    function test_what_the_list_does_not_show() {
        compare(FirewallRules.beyond({ target: "default", rules_str: [], services: ["ssh"] }), "");
        verify(FirewallRules.beyond({ target: "ACCEPT" }).includes("everything"));
        verify(FirewallRules.beyond({}, { rules_str: ["rule"] }).includes("more rules"), "after a restart");
        const zone = { ports: [["1025-65535", "tcp"], ["53", "udp"]] };
        const reach = (ports, more) => FirewallRules.reach(Object.assign({ ports: ports }, more), zone);
        compare(reach([["9090", "tcp"]]), { ports: "9090/tcp", through: "1025-65535", partly: false, more: false });
        compare([reach([["9090", "tcp"], ["53", "tcp"]]).through, reach([["9090", "tcp"], ["53", "tcp"]]).partly], ["1025-65535", true]);
        compare(reach([["1000-2000", "tcp"]]).through, "");
        compare(reach([], { includes: ["other"] }).more, true);
    }

    function test_service() {
        const unit = (active, file, load) => `LoadState=${load ?? "loaded"}\nActiveState=${active}\nUnitFileState=${file}\n`;
        compare(ServiceRules.read(unit("active", "enabled")), { on: true, later: true, present: true });
        compare(ServiceRules.read(unit("inactive", "disabled") + "\n" + unit("active", "enabled")), { on: true, later: true, present: true }, "the socket waits");
        compare(ServiceRules.read(unit("failed", "enabled")), { on: false, later: true, present: true });
        compare(ServiceRules.read(unit("inactive", "", "not-found")), { on: false, later: false, present: false });
    }

    function test_keys() {
        compare(KeyRules.read("broken"), null);
        compare(KeyRules.read('{"keys": [], "odd": 1, "more": false}').odd, 1);
        const detail = (kind, options) => KeyRules.detail({ kind: kind, options: options });
        compare(detail("ssh-ed25519", ""), "Ed25519");
        compare(detail("sk-ssh-ed25519@openssh.com", 'command="x"'), "Security key, one command only");
        compare(detail("ssh-rsa", "no-pty,cert-authority"), "RSA, lets in all it has signed");
        compare(detail("ssh-rsa", 'from="x,command=y",no-pty'), "RSA, with limits", "what stands in quotes is no option");
        const one = (key, options) => ({ key: key, kind: "ssh-rsa", bits: 3072, print: "SHA256:x", name: "", options: options ?? "" });
        compare(KeyRules.facts(one("a")), "Can log in as you.\nRSA, 3072 bits.\nSHA256:x");
        verify(KeyRules.facts(one("a", 'command="x"')).startsWith("Can run one command as you"));
        compare(KeyRules.nameOf(one("a")), "Without a name");
        const last = (more, ...keys) => KeyRules.isLast(keys[0], { keys: keys, more: more });
        verify(last(false, one("a")));
        verify(last(false, one("a"), one("a", "no-pty")), "the same key on two lines is one");
        verify(!last(false, one("a"), one("b")));
        verify(!last(true, one("a")), "the other file may have more");
        verify(last(false, one("a"), one("b", "cert-authority")), "one that signs logs nobody in by itself");
        verify(!last(false, one("b", "cert-authority"), one("a")));
        for (const limit of ['command="x"', 'from="192.0.2.1"', 'no-pty,expiry-time="20200101"'])
            verify(last(false, one("a"), one("b", limit)), "the last without limits, beside " + limit);
        verify(!last(false, one("a", 'command="x"'), one("b")));
        verify(!last(false, one("a", 'command="x"'), one("b", 'command="y"')));
        verify(last(false, one("a", 'command="x"')));
        verify(last(false, one("a", "cert-authority")), "nobody else signs any");
        verify(last(false, one("a", "cert-authority"), one("b", 'command="x"')));
        verify(!last(false, one("a", "cert-authority"), one("b", "cert-authority")));
        verify(!last(true, one("a", "cert-authority")));
        compare(KeyRules.notes({ odd: 2, more: true }).length, 2);
        verify(KeyRules.looksRight("ssh-ed25519 AAAAC3 me"));
        for (const secret of ["-----BEGIN OPENSSH PRIVATE KEY-----", "ssh-ed25519 AAAAC3 me -----BEGIN OPENSSH PRIVATE KEY-----"]) {
            verify(!KeyRules.looksRight(secret));
            verify(KeyRules.refusal(secret).startsWith("That is the secret part"));
        }
        compare(["", " ", "ssh-ed25519 AAAAC3 me", "ssh-"].map(KeyRules.refusal), ["", "", "", "That is no public key"]);
    }

    function test_login() {
        compare(LoginRules.read(""), { root: null, passwords: null });
        compare(LoginRules.read("PubkeyAuthentication yes\nPermitRootLogin no\n"), { root: false, passwords: null });
        compare(LoginRules.read("PermitRootLogin prohibit-password\nPasswordAuthentication no\nKbdInteractiveAuthentication no\n"),
            { root: true, passwords: false });
        compare(LoginRules.read("PasswordAuthentication yes\n").passwords, true);
    }

    function test_passwords() {
        for (const [text, fits] of [["1234567", false], ["12345678", true], ["\u20ac".repeat(85), true], ["\u20ac".repeat(86), false], ["abcdefgh\n", false]])
            compare(UserRules.fits(text), fits, text);
    }

    readonly property var powers: UserRules.powers("root wheel sudo empower\ndisk input mock\n")

    function test_powers() {
        compare(powers, { closed: ["root", "wheel", "sudo", "empower"], strong: ["disk", "input", "mock"] });
        compare(UserRules.powers(""), { closed: [], strong: [] }, "before they are known");
    }

    function test_accounts() {
        const user = (name, admin, changes) => Object.assign(UserRules.account("/" + name, { Uid: 1000, UserName: name, Shell: "/bin/bash", AccountType: admin ? 1 : 0 }), { groups: [] }, changes);
        const me = user("me", true), other = user("other", true), child = user("child", false);
        const known = list => ({ list: list, own: "me", shells: ["/bin/bash"], active: [] });
        const kept = (account, all) => UserFacts.isKept(account, known(all));
        compare([kept(me, [me, other]), kept(me, [me])], [true, true], "one's own");
        compare([kept(child, [me, child]), kept(other, [me, other])], [false, false]);
        compare(kept(other, [child, other]), true, "the last administrator");
        for (const change of [{ locked: true }, { password: 2 }, { password: 1 }, { shell: "/opt/gone" }])
            compare(kept(other, [user("gone", true, change), other]), true, "one who cannot log in does not count: " + JSON.stringify(change));
        compare(UserRules.sorted([child, me, other], "me").map(one => one.name), ["me", "child", "other"]);
        compare(UserRules.detail(me, "me"), "You, Administrator");
        for (const [name, wrong] of [["anna", false], ["anna_2", false], ["Anna", true], ["", true], ["-x", true], ["a b", true], ["me", true],
                ["a".repeat(32), true], ["mock", true], ["sudo", true], ["mocker", false]])
            compare(UserRules.wrongName(name, [me], powers) !== "", wrong, name);
    }

    function test_facts() {
        const user = (name, changes) => Object.assign(UserRules.account("/" + name, { Uid: 1001, UserName: name, RealName: "Me Too", HomeDirectory: "/home/" + name,
            Shell: "/bin/bash" }), { groups: ["audio", "video"] }, changes);
        const me = user("me", { admin: true }), child = user("child"), last = user("last", { admin: true, id: 1002, lastLogin: 5 });
        const facts = (account, list) => UserFacts.facts(account, { list: list, own: "me", shells: ["/bin/bash"], active: [1001], faces: {} }, time => "at " + time);
        const said = (account, list, value) => facts(account, list).find(one => one.value === value);
        const details = (account, list) => facts(account, list).map(one => one.detail);
        compare(details(child, [me, child]), ["Me Too", "Letters", "child", "1001", "/home/child", "No", "audio, video", "bash", "Set", "Logged in now", "No"]);
        compare(details(user("child", { real: " ", groups: [], locked: true, password: 2, id: 5 }), [me]).filter((_, at) => [0, 6, 8, 9, 10].includes(at)),
            ["None", "None", "None that works", "Not known", "Yes"]);
        compare(said(last, [last], "last").detail, "at 5");
        compare(facts(child, [me, child]).filter(one => !one.action).map(one => one.value).slice(0, 3), ["name", "number", "home"]);
        compare(said(child, [me, child], "admin").action.id, "admin");
        compare(said(last, [me, last], "admin").action.id, "standard");
        compare([said(me, [me], "admin").action, said(me, [me], "admin").words], [null, "You are the only administrator. Make somebody else one first."]);
        compare([said(me, [me, last], "admin").action, said(me, [me, last], "admin").words], [null, "Another administrator can change this for you."]);
        compare([said(last, [child, last], "admin").action, said(last, [child, last], "admin").words],
            [null, "No other administrator can log in. Make somebody else one first."]);
        compare(said(me, [me], "real").words.includes("yourself"), true);
        compare(said(child, [me, child], "real").words.includes("administrator's password"), true);
        compare([child, user("gone", { locked: true })].map(one => said(one, [me, one], "password").words.includes("unlocks")),
            [false, true], "what a new password does to a lock");
    }

    function test_shells() {
        const known = { shells: ["/bin/sh", "/bin/bash", "/usr/bin/sh", "/usr/bin/bash", "/usr/bin/fish", "/usr/bin/fish", "/opt/own"] };
        const items = shell => UserFacts.shellItems({ shell: shell }, known);
        compare(items("/usr/bin/bash").map(one => one.name), ["/usr/bin/sh", "/usr/bin/bash", "/usr/bin/fish", "/opt/own"]);
        compare(items("/bin/bash").map(one => one.name), ["/bin/bash", "/usr/bin/sh", "/usr/bin/fish", "/opt/own"], "the one in use as it is spelled");
        compare(items("/bin/bash").filter(one => one.marked).map(one => one.name), ["/bin/bash"]);
        const kept = items("/opt/old/ksh");
        compare([kept[0].name, kept[0].detail, kept[0].marked, kept.length], ["/opt/old/ksh", "Not in /etc/shells", true, 5], "one that is not offered is not lost");
        compare(kept[3].detail, "Suggests as you type");
    }

    function test_locking() {
        const user = (name, changes) => Object.assign({ name: name, shell: "/bin/bash", password: 0, admin: false, locked: false, real: "", groups: [] }, changes);
        const me = user("me", { admin: true }), last = user("last", { admin: true }), child = user("child"), gone = user("gone", { locked: true });
        const lock = (account, list) => UserFacts.facts(account, { list: list, own: "me", shells: [], active: [], faces: {} }, String).find(one => one.value === "locked");
        compare(lock(child, [me, child]).action.id, "lock");
        compare(lock(gone, [me, gone]).action.id, "unlock");
        compare([lock(me, [me, last]).action, lock(me, [me, last]).words], [null, "You cannot lock your own account."]);
        compare([lock(last, [child, last]).action, lock(last, [child, last]).words], [null, "No other administrator can log in. Make somebody else one first."]);
    }

    function test_the_square_of_a_picture() {
        const near = (found, x, y, side) => [[found.x, x], [found.y, y], [found.side, side]].forEach(([one, other]) => fuzzyCompare(one, other, 1e-9));
        const wide = Square.whole(0.5), high = Square.whole(2);
        near(wide, 0.25, 0, 0.5);
        near(high, 0, 0.5, 1);
        near(Square.placed(wide, 0.9, 0.3), 0.5, 0, 0.5);
        near(Square.placed(high, -1, 9), 0, 1, 1);
        const small = Square.sized(high, 0.5);
        near(small, 0.25, 0.75, 0.5);
        near(Square.sized(small, 2), 0, 0.5, 1);
        near(Square.sized(small, 100), 0, 0.5, 1);
        near(Square.sized(Square.placed(small, 0, 0), 1.5), 0, 0, 0.75);
        compare(Square.sized(small, 0.001).side, 0.04);
        compare(Square.sized(Square.whole(0.01), 0.5).side, 0.01, "a very flat one");
    }

    function test_the_picture_of_an_account() {
        const user = { name: "bo", shell: "/bin/bash", password: 0, admin: false, locked: false, real: "", groups: [] };
        const detail = face => UserFacts.facts(user, { list: [user], own: "me", shells: [], active: [], faces: face ? { bo: face } : {} }, String)
            .find(one => one.value === "picture").detail;
        compare([detail(null), detail({ drawing: "fox", picture: "x" }), detail({ drawing: "", picture: "x" }), detail({ drawing: "dragon", picture: "x" }),
            detail({ drawing: "", picture: "", other: true })], ["Letters", "Fox", "Own picture", "Own picture", "One that MGEM cannot show"]);
    }

    function test_full_names() {
        const title = real => UserRules.title({ name: "me", real: real });
        compare(title(""), "me (no full name)");
        compare(title("  "), "me (no full name)", "blanks are no name");
        compare(title("<b>Anna</b>"), "<b>Anna</b> (me)", "markup is only text");
        compare(title("a".repeat(100)), "a".repeat(100) + " (me)");
        compare(title("a".repeat(5000)), "a".repeat(100) + "... (me)", "a long one set elsewhere is cut");
        for (const real of ["\u65e5\u672c \u592a\u90ce", "\u05d0\u05d1", "Zo\u00eb O'Brien-Lind", "<i>x</i>", "a".repeat(100)])
            compare(UserRules.wrongReal(real), "", real);
        for (const real of ["a\tb", "a\u0085b", "a\u2028b", "a\u007fb"])
            compare(UserRules.wrongReal(real), "A full name is one line of letters and signs.", real);
        compare(UserRules.wrongReal("a:b"), "A full name has no colon and no comma.");
    }

    function test_new_names() {
        for (const [real, name] of [["Anna Lind", "anna"], ["Zo\u00eb", "zoe"], ["  Me Too ", "me2"], ["\u65e5\u672c", ""], ["", ""], ["3 Pio", ""],
                ["Mock Lind", "mock2"], ["Wheel", "wheel2"]])
            compare(UserRules.nameFor(real, [{ name: "me" }], powers), name, real);
        for (const [real, wrong] of [["", false], ["Anna Lind", false], ["a:b", true], ["Lind, Anna", true], ["a\nb", true], ["a".repeat(101), true]])
            compare(UserRules.wrongReal(real) !== "", wrong, real);
    }

    function test_groups() {
        const found = UserRules.groups("root:x:0:\nwheel:x:10:me\ndialout:x:18:me,you,me\ndisk:x:6:\ndisk:x:6:\ninput:x:104:\npolkitd:x:114:\nme:x:1000:\n-x:x:7:\nempower:x:958:\n",
            "root:x:0:0::/root:/bin/sh\npolkitd:x:114:114::/:/sbin/nologin\nme:x:1000:1000::/home/me:/bin/bash\n", powers);
        compare(found, [{ name: "dialout", strong: false, members: ["me", "you"] }, { name: "disk", strong: true, members: [] },
            { name: "input", strong: true, members: [] }]);
    }

    function test_marking_groups() {
        const groups = [{ name: "audio", strong: false }, { name: "disk", strong: true }, { name: "own", strong: false }];
        compare(UserRules.groupItems(groups, ["disk"]).map(one => [one.name, one.marked, one.bold, one.icon]),
            [["audio", false, false, ""], ["disk", true, true, "mgem-key-symbolic"], ["own", false, false, ""]]);
        compare(UserRules.groupWords(groups, "disk"), "All drives, as root. Whoever is in it can become an administrator. Return or Space marks a group.");
        compare(UserRules.groupWords(groups, "own"), "Return or Space marks a group.");
        for (const [before, marks, changes] of [[["audio", "lp"], ["audio", "lp"], []], [["audio", "lp"], ["lp", "video"], ["video", "-audio"]],
                [[], ["disk"], ["disk"]], [["a", "b"], [], ["-a", "-b"]]])
            compare(UserRules.groupChanges(before, marks), changes);
    }

    function test_why_a_password_is_not_changed() {
        const words = (trouble, reason, least, detail) =>
            UserRules.passwordTrouble({ asks: "", trouble: trouble, reason: reason ?? "", least: least ?? 0, detail: detail ?? "", changed: false });
        compare(words(""), "");
        compare(words("refused", "short", 12), "That password is not taken. It needs 12 letters or more.");
        compare(words("refused", "short"), "That password is not taken. It is too short.");
        compare(words("refused", "other", 0, "It smells"), "That password is not taken. Choose another. The system says: It smells");
        // Every reason of mgem-password has words here.
        for (const reason of ["used", "same", "name", "short", "word", "regular", "kinds", "signs"])
            verify(!/Choose another/.test(words("refused", reason)), reason);
        for (const trouble of ["present", "differ", "early", "unable"])
            verify(words(trouble) !== "", trouble);
    }

    function test_names_of_computers_data() {
        return [
            { tag: "short", name: "a", valid: true }, { tag: "usual", name: "My-PC-2", valid: true },
            { tag: "63", name: "a".repeat(63), valid: true }, { tag: "64", name: "a".repeat(64), valid: false },
            { tag: "none", name: "", valid: false }, { tag: "option", name: "--help", valid: false },
            { tag: "hyphen first", name: "-a", valid: false }, { tag: "hyphen last", name: "a-", valid: false },
            { tag: "only a hyphen", name: "-", valid: false }, { tag: "space", name: "a b", valid: false },
            { tag: "dot", name: "a.b", valid: false }, { tag: "line break", name: "a\n", valid: false },
            { tag: "letter from elsewhere", name: "\u00e5", valid: false }, { tag: "code", name: "a;id", valid: false }
        ];
    }

    function test_names_of_computers(row) {
        compare(NameRules.isValid(row.name), row.valid);
    }

    function test_why_a_name_was_not_changed() {
        const password = "Without the password the name cannot be changed.";
        compare(NameRules.reason("Could not set pretty hostname: Access denied\n"), password);
        compare(NameRules.reason("Could not set static hostname: Interactive authentication required.\n"), password);
        compare(NameRules.reason("Could not set pretty hostname: Connection timed out\n"),
            "The name was not changed. The password was waited for too long.");
        compare(NameRules.reason("Could not set static hostname: Read-only file system\nHint: x\n"),
            "The name was not changed: Read-only file system");
        compare(NameRules.reason(""), "The name could not be changed.");
    }

    function test_the_release_file_is_read() {
        const text = "# Written by the package.\nversion=0.0.1\nbuild=12\ncommit=1a2b3c4\ndate=2026-12-29\n";
        const read = ReleaseRules.read(text);
        compare(read, { version: "0.0.1", build: "12", commit: "1a2b3c4", date: "2026-12-29" });
        compare(ReleaseRules.build(read), "12, commit 1a2b3c4, 2026-12-29");
        compare(ReleaseRules.read(""), { version: "", build: "", commit: "", date: "" });
        compare(ReleaseRules.build(ReleaseRules.read("version=1\nbuild=\nother=x\n__proto__=y")), "");
    }
}
