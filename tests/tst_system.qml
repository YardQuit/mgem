// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Firewall
import Mgem.Ssh
import Mgem.System
import Mgem.Users

TestCase {
    name: "System"

    function test_zone() {
        const active = { home: { interfaces: ["wlan0"] }, lab: { interfaces: ["eth0"] }, trusted: { sources: ["10.0.0.0/8"] } };
        compare(FirewallRules.zoneOf("home", active), "home");
        compare(FirewallRules.zoneOf("public", active), "home", "the usual one is not in use");
        compare(FirewallRules.zoneOf("public", {}), "public");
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
        compare(detail("sk-ssh-ed25519@openssh.com", 'command="x"'), "With limits, Security key");
        compare(detail("ssh-rsa", "no-pty,cert-authority"), "Lets in all it has signed, RSA");
        verify(KeyRules.looksRight("ssh-ed25519 AAAAC3 me"));
        verify(!KeyRules.looksRight("-----BEGIN OPENSSH PRIVATE KEY-----"));
    }

    function test_passwords() {
        for (const [text, fits] of [["1234567", false], ["12345678", true], ["\u20ac".repeat(85), true], ["\u20ac".repeat(86), false], ["abcdefgh\n", false]])
            compare(UserRules.fits(text), fits, text);
    }

    function test_accounts() {
        const user = (name, admin, changes) => Object.assign(UserRules.account("/" + name, { Uid: 1000, UserName: name, AccountType: admin ? 1 : 0 }), changes);
        const ids = (account, all) => UserRules.actions(account, all, "me").map(action => action.id).join(",");
        const me = user("me", true), other = user("other", true), child = user("child", false);
        compare(ids(me, [me, other]), "password", "not one's own");
        compare(ids(child, [me, child]), "remove,admin,password");
        compare(ids(other, [me, other]), "remove,standard,password");
        compare(ids(other, [child, other]), "password", "the last administrator");
        compare(ids(other, [user("gone", true, { locked: true }), other]), "password", "one who cannot log in does not count");
        compare(UserRules.detail(me, "me"), "You, Administrator");
        for (const [name, wrong] of [["anna", false], ["anna_2", false], ["Anna", true], ["", true], ["-x", true], ["a b", true], ["me", true], ["a".repeat(32), true]])
            compare(UserRules.wrongName(name, [me]) !== "", wrong, name);
    }

    function test_new_names() {
        for (const [real, name] of [["Anna Lind", "anna"], ["Zo\u00eb", "zoe"], ["  Me Too ", "me2"], ["\u65e5\u672c", ""], ["", ""], ["3 Pio", ""]])
            compare(UserRules.nameFor(real, [{ name: "me" }]), name, real);
        for (const [real, wrong] of [["", false], ["Anna Lind", false], ["a:b", true], ["Lind, Anna", true], ["a\nb", true], ["a".repeat(101), true]])
            compare(UserRules.wrongReal(real) !== "", wrong, real);
    }

    function test_groups() {
        const found = UserRules.groups("root:x:0:\nwheel:x:10:me\ndialout:x:18:\ndisk:x:6:\ndisk:x:6:\npolkitd:x:114:\nme:x:1000:\n-x:x:7:\nempower:x:958:\n",
            "root:x:0:0::/root:/bin/sh\npolkitd:x:114:114::/:/sbin/nologin\nme:x:1000:1000::/home/me:/bin/bash\n");
        compare(found, [{ name: "dialout", strong: false }, { name: "disk", strong: true }]);
    }
}
