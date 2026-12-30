// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Bluetooth
import Mgem.Network
import Mgem.Toolkit

Item {
    id: scene
    width: 480
    height: 520

    property list<string> log: []

    ListPanel {
        id: panel
        anchors.fill: parent
        label: "Wi-Fi"
        onSwitched: on => scene.log.push("switch " + on)
        onPicked: value => { chosen = value; scene.log.push("pick " + value); }
        onActed: id => scene.log.push(id + " " + entry)
    }

    TestCase {
        name: "Network"
        when: windowShown

        function network(name, changes) {
            return Object.assign({ key: "wlan0/" + name, name, shown: name, strength: 0.5, lock: "password",
                connected: false, known: false, changing: false }, changes);
        }

        function init() {
            panel.items = [{ name: "Attic", value: "a", detail: "50%" }, { name: "Barn", value: "b", marked: true }, { name: "Cellar", value: "c" }];
            panel.deeds = [];
            panel.chosen = "";
            panel.asked = "";
            panel.searchable = false;
            panel.search = "";
            panel.actions = [];
            wait(0);
            waitForRendering(panel);
            scene.log = [];
        }

        function shown(): string {
            const list = findChild(panel, "list");
            return list.items.map(item => item.name).join();
        }

        function test_search() {
            panel.items = [{ name: "Attic", value: "a", detail: "Ed25519", words: "SHA256:abC" }, { name: "Barn", value: "b", detail: "RSA" },
                { name: "Old barn", value: "o", detail: "Ed25519" }];
            panel.searchable = true;
            const search = findChild(panel, "search"), list = findChild(panel, "list");
            verify(search.visible);
            panel.find();
            keyClick("b"); keyClick("A"); keyClick("r");
            compare(shown(), "Barn,Old barn");
            panel.search = "ed255 barn";
            compare(shown(), "Old barn", "all the words, in any order");
            panel.search = "256:ABC";
            compare(shown(), "Attic", "also by what is not shown in the list");
            panel.search = "  ";
            compare(shown(), "Attic,Barn,Old barn");
            panel.chosen = "a";
            panel.search = "attic";
            compare(panel.chosen, "a");
            panel.search = "barn";
            compare([panel.chosen, panel.heading], ["", ""], "one that is not seen is not the chosen one");
            panel.find();
            keyClick(Qt.Key_Down);
            verify(list.activeFocus);
            keyClick(Qt.Key_Return);
            compare(scene.log, ["pick b"]);
            panel.search = "cellar";
            compare(shown(), "");
            verify(panel.endSearch());
            verify(!panel.endSearch());
            compare(shown(), "Attic,Barn,Old barn");
        }

        function rows(): var {
            const list = findChild(panel, "list");
            tryVerify(() => list.itemAtIndex(list.count - 1) !== null);
            waitForPolish(panel.Window.window);
            return list.items.map(item => (item.bold ? "bold " : "") + item.name).concat(list.parting);
        }

        function test_what_can_be_done_besides() {
            compare(rows(), ["Attic", "Barn", "Cellar", 0]);
            panel.deeds = [{ name: "New barn...", value: "+" }];
            compare(rows(), ["bold Attic", "bold Barn", "bold Cellar", "New barn...", 3]);
            const name = Array.from(findChild(panel, "item0").children).find(child => String(child.text ?? "").includes("Attic"));
            verify(name.font.bold);
            mouseClick(findChild(panel, "item3"));
            compare([scene.log.pop(), panel.chosen], ["pick +", "+"]);
            panel.searchable = true;
            panel.search = "barn";
            compare(rows(), ["bold Barn", "New barn...", 1]);
            compare(panel.chosen, "+", "it is still seen");
            panel.search = "new";
            compare(rows(), ["New barn...", 0]);
            panel.search = "attic";
            compare(rows(), ["bold Attic", 1]);
            compare(panel.chosen, "");
            panel.search = "";
            panel.items = [];
            compare(rows(), ["New barn...", 0]);
        }

        function test_order() {
            const names = list => NetworkRules.sorted(list).map(one => one.name + (one.known ? "*" : ""));
            compare(names([network("Far", { strength: 0.1 }), network("Near", { strength: 0.9 }), network("Home", { known: true, strength: 0.2 }),
                network("Used", { connected: true, strength: 0.1 })]), ["Used", "Home*", "Near", "Far"]);
            compare(NetworkRules.detail(network("Cafe", { known: true, saved: "open" })), "Known, Open, 50%", "a twin with a password hides nothing");
            compare(names([network("Same", {}), network("Same", { known: true }), network("Same", { strength: 1 })]), ["Same*"]);
            compare(names([network("  ", {}), network("", {})]), [], "one without a name");
        }

        function test_offers() {
            const ids = offer => offer.actions.map(action => action.id + (action.off ? "-" : "")).join(",");
            const offer = (changes, refused, typed) => {
                const one = network("Home", changes);
                return NetworkRules.offer(one, refused ?? false, typed ?? "", NetworkRules.lockOf(one));
            };
            compare(ids(NetworkRules.offer(null, false, "")), "");
            compare([offer({}).asked, ids(offer({})), ids(offer({}, false, "x"))], ["Password", "connect-", "connect"]);
            compare([offer({ known: true }).asked, ids(offer({ known: true }))], ["", "forget,connect"], "its password is known");
            compare([offer({ known: true }, true).asked, offer({ known: true }, true).words], ["Password", "The password was not accepted."]);
            compare(ids(offer({ connected: true, known: true })), "forget,disconnect");
            compare(ids(offer({ changing: true })), "disconnect");
            compare([offer({ lock: "open" }).asked, ids(offer({ lock: "open" }))], ["", "connect"]);
            verify(offer({ lock: "open" }).words.includes("open"));
            const twin = NetworkRules.offer(network("Home", { lock: "open" }), false, "", "password");
            compare([twin.asked, ids(twin)], ["", ""], "a twin with other security has to be chosen again");
            const saved = offer({ known: true, saved: "open" });
            verify(saved.words.includes("other security") && saved.words.includes("open"));
            compare(offer({ known: true, saved: "other" }, true).asked, "", "a password is not written into what is not made for one");
            compare([ids(offer({ lock: "other" })), ids(offer({ lock: "other", known: true }))], ["", "forget,connect"]);
        }

        function test_bluetooth_devices() {
            const device = (name, changes) => Object.assign({ name, address: "AA", icon: "", connected: false, paired: false, changing: false, battery: -1 }, changes);
            const sorted = PairingRules.sorted([device("zebra", {}), device("Apple", {}), device("AA-BB-CC-DD-EE-FF", {}), device("", {}),
                device("11:22:33:44:55:66", { paired: true }), device("Stranger", { connected: true }), device("Mouse", { paired: true, connected: true })]);
            compare(sorted.map(one => one.name), ["Mouse", "11:22:33:44:55:66", "Stranger", "Apple", "zebra"], "a stranger is never above one's own");
            compare(PairingRules.detail(device("Mouse", { paired: true, connected: true, battery: 0.5 })), "Connected, Battery 50%");
            compare(PairingRules.detail(device("X", { connected: true })), "Connected, not paired");
            compare(PairingRules.sorted([device("Ears", { address: "A1", icon: "audio-headphones" }), device("ears ", { address: "A2", icon: "input-keyboard" })])
                .map(PairingRules.detail), ["A1, Headphones", "A2, Keyboard"], "two with one name");
            verify(PairingRules.warning(device("X", { icon: "input-keyboard" })).includes("type"));
        }

        function test_bluetooth_questions() {
            compare(PairingRules.question('{"id": 3, "kind": "confirm", "code": "012345"}'), { id: 3, kind: "confirm", code: "012345" });
            compare(PairingRules.question('{"id": 4, "kind": "show", "code": "1\\u202e2\\n3"}').code, "1\ufffd2\ufffd3");
            compare(PairingRules.logged("org.bluez.Error.Failed: \u202ella\u001b[2J"), "Pairing: org.bluez.Error.Failed: \ufffdlla\ufffd[2J");
            verify(PairingRules.failure(true).includes("pairing mode"));
            verify(PairingRules.failure(false).includes("mgem-helpers") && !PairingRules.failure(false).includes("pairing mode"));
            for (const line of ["", "nonsense", "null", '{"kind": "none"}', '{"kind": "other"}'])
                compare(PairingRules.question(line), null, line);
            for (const [kind, text, fits] of [["confirm", "yes", true], ["confirm", "y", false], ["pin", "0000", true], ["pin", "a\nb", false],
                    ["pin", "", false], ["pin", "12345678901234567", false], ["passkey", "123456", true], ["passkey", "12a", false]])
                compare(PairingRules.fits(kind, text), fits, kind + " " + text);
        }

        function test_choosing_and_typing() {
            const list = findChild(panel, "list");
            mouseClick(list, 60, 15);
            compare(scene.log, ["pick a"]);
            compare(panel.chosen, "a");
            scene.log = [];
            panel.actions = [{ id: "forget", name: "Forget" }, { id: "connect", name: "Connect", primary: true }];
            panel.asked = "Password";
            for (const letter of "secret")
                keyClick(letter);
            compare(panel.entry, "secret");
            keyClick(Qt.Key_Return);
            compare(scene.log, ["connect secret"], "Return stands for the primary one");
            compare(panel.heading, "Attic");
            compare(panel.entry, "secret");
            panel.secret = true;
            keyClick(Qt.Key_Return);
            compare(panel.entry, "", "a password does not stay");
            panel.secret = false;
            keyClick("x");
            panel.chosen = "b";
            compare(panel.entry, "", "nothing typed for one goes to another");
            scene.log = [];
            panel.actions = [{ id: "connect", name: "Connect", primary: true, off: true }];
            keyClick("x");
            keyClick(Qt.Key_Return);
            compare(scene.log, []);
            mouseClick(findChild(panel, "off"));
            compare(scene.log, ["switch false"]);
        }

        function test_another_order() {
            const list = findChild(panel, "list");
            list.currentIndex = -1;
            list.forceActiveFocus();
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Down);
            compare(list.currentIndex, 1);
            panel.items = [panel.items[2], panel.items[0], { name: "Den", value: "d" }, panel.items[1]];
            tryCompare(list, "currentIndex", 3, 1000, "the lit one is still lit");
            panel.items = [{ name: "Den", value: "d" }];
            tryCompare(list, "currentIndex", -1);
        }
    }
}
