// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Bluetooth
import Mgem.Toolkit
import "../qml/Mgem/Toolkit/Drawings.js" as Drawings

TestCase {
    name: "BluetoothMenu"

    function device(number, changes) {
        return Object.assign({ key: "/org/bluez/hci0/dev_" + number, address: "AA:00:00:00:00:0" + number,
            icon: "audio-headphones", name: "Device " + number, connected: false, paired: true, changing: false,
            battery: -1 }, changes);
    }

    // What the menu is told, with the devices of `list` held as a menu that has just opened has them.
    function facts(list, changes) {
        return Object.assign({ on: true, blocked: false, list: list,
            held: LineRules.hold([], list.filter(one => one.paired), "device", () => ({}), Infinity) }, changes);
    }

    // The lines as they read, a line between sections as "-".
    function read(given) {
        return BluetoothMenuRules.lines(given).map(line => line.line ? "-" : [line.checked ? "*" : "", line.text,
            line.keys ? "| " + line.keys : ""].filter(part => part).join(" "));
    }

    function line(given, text) {
        return BluetoothMenuRules.lines(given).find(one => one.text === text);
    }

    function test_the_sign_data() {
        return [
            { tag: "on", on: true, list: [device(1)], sign: "on" },
            { tag: "no device at all", on: true, list: [], sign: "on" },
            { tag: "off", on: false, list: [], sign: "off" },
            { tag: "off, whatever the devices say", on: false, list: [device(1, { connected: true })], sign: "off" },
            { tag: "connected", on: true, list: [device(1), device(2, { connected: true })], sign: "connected" },
            { tag: "one that is not paired", on: true, list: [device(1, { connected: true, paired: false })],
                sign: "on" },
            { tag: "one on its way", on: true, list: [device(1, { changing: true })], sign: "on" }
        ];
    }

    function test_the_sign(row) {
        const sign = BluetoothMenuRules.sign(row.on, row.list);
        compare(sign, row.sign);
        verify(BluetoothMenuRules.spoken(sign) !== "");
    }

    function test_the_menu() {
        const list = [device(1, { name: "Keyboard", connected: true, battery: 0.354 }),
            device(2, { name: "Ears", connected: true }), device(3, { name: "Speaker", changing: true }),
            device(4, { name: "Mouse", battery: 0.5 }), device(5, { name: "Stranger", paired: false })];
        compare(read(facts(list)), ["Bluetooth", "* Keyboard | 35%", "* Ears", "Speaker | Working...", "Mouse",
            "-", "Turn Bluetooth off", "Bluetooth..."]);
        const does = text => line(facts(list), text).does;
        compare(does("Keyboard"), { what: "disconnect", key: list[0].key, name: "Keyboard" });
        compare(does("Mouse"), { what: "connect", key: list[3].key, name: "Mouse" });
        compare(does("Speaker").what, "disconnect", "one on its way can be given up");
        compare(does("Turn Bluetooth off"), { what: "radio", on: false });
        compare(does("Bluetooth..."), { what: "window" });
        compare(line(facts(list), "Ears").tag, "device " + list[1].key, "known by its path, not its name");
    }

    function test_without_devices_off_and_held_off() {
        compare(read(facts([])), ["Bluetooth", "No paired devices", "-", "Turn Bluetooth off", "Bluetooth..."]);
        verify(line(facts([]), "No paired devices").off);
        const off = facts([device(1)], { on: false });
        compare(read(off), ["Bluetooth", "Turn Bluetooth on", "Bluetooth..."], "no line with nothing above it");
        compare(line(off, "Turn Bluetooth on").does, { what: "radio", on: true });
        const blocked = facts([device(1)], { on: false, blocked: true });
        compare(read(blocked), ["Bluetooth", "Off by a switch of the computer", "-", "Bluetooth..."]);
        verify(line(blocked, "Off by a switch of the computer").off);
    }

    function test_the_pictures_of_the_devices_data() {
        const device = kind => "mgem-device-" + kind + "-symbolic", other = "mgem-bluetooth-on-symbolic";
        return [
            { tag: "audio-headphones", picture: device("headphones") },
            { tag: "audio-headset", picture: device("headset") }, { tag: "audio-card", picture: device("speaker") },
            { tag: "input-keyboard", picture: device("keyboard") }, { tag: "input-mouse", picture: device("mouse") },
            { tag: "input-gaming", picture: device("gaming") }, { tag: "phone", picture: device("phone") },
            { tag: "computer", picture: device("computer") }, { tag: "", picture: other },
            { tag: "printer", picture: other }, { tag: "constructor", picture: other },
            { tag: "__proto__", picture: other }, { tag: "../../x", picture: other }
        ];
    }

    // The name of the icon comes from the device.
    function test_the_pictures_of_the_devices(row) {
        const picture = line(facts([device(1, { icon: row.tag })]), "Device 1").picture;
        compare(picture, row.picture);
        verify(Drawings.has(picture), picture);
    }

    function test_names_that_look_alike() {
        const texts = list => read(facts(list)).slice(1, 1 + list.length);
        compare(texts([device(1, { name: "Ears" }), device(2, { name: "Ears" })]),
            ["Ears (00:01)", "Ears (00:02)"]);
        compare(texts([device(1, { name: "Ears" }), device(2, { name: "Ears\u200b" })]),
            ["Ears (00:01)", "Ears\u200b (00:02)"], "what takes no room tells none apart");
        compare(texts([device(1, { name: "Ears " })]), ["Ears\u2423"]);
        compare(texts([device(1, { name: "Open..." })]), ["\u201cOpen...\u201d"]);
        const long = "Living Room Soundbar with Subwoofer, Second Floor Edition";
        const [one, other] = texts([device(1, { name: long }), device(2, { name: long })]);
        verify(one.length <= 52 && one.endsWith("Edition (00:01)") && other.endsWith("(00:02)"), one);
        const alike = facts([device(1, { name: "Ears" }), device(2, { name: "Ears" })]);
        compare(line(alike, "Ears (00:02)").does.name, "Ears (00:02)", "a notice calls it what its line did");
    }

    function test_a_device_that_goes_keeps_its_place() {
        const first = [device(1), device(2)];
        const given = facts(first);
        given.held = LineRules.hold(given.held, [device(3), device(2, { connected: true })], "device", () => ({}),
            Infinity);
        compare(read(given).slice(1, 4), ["Device 1 | Gone", "* Device 2", "Device 3"]);
        verify(line(given, "Device 1").off);
    }

    function test_a_connected_device_that_goes() {
        const given = facts([device(1, { connected: true, battery: 0.5 })]);
        given.held = LineRules.hold(given.held, [], "device", () => ({}), Infinity);
        compare(read(given).slice(1, 2), ["Device 1 | Gone"], "neither marked nor with its battery");
    }

    // Names are cut by the width of the menu, and the end tells two alike apart.
    function test_the_end_of_a_name_is_kept() {
        verify(line(facts([device(1)]), "Device 1").keepsEnd);
    }

    // Anyone near by can fill the list, and the bar sorts it again for each that comes.
    function test_thousands_of_strangers() {
        const many = [];
        for (let number = 0; number < 3000; number++)
            many.push({ key: "k" + number, address: "x", icon: "", name: "Stranger " + number % 1500, connected: false,
                paired: false, changing: false, battery: -1 });
        const since = Date.now();
        const sorted = PairingRules.sorted(many);
        const took = Date.now() - since;
        verify(took < 1000, took + " ms");
        verify(sorted.length === 3000 && sorted.every(one => one.twin), "each has its twin");
    }

    // The battery of one that is not connected is what it was then.
    function test_the_battery() {
        const keys = changes => line(facts([device(1, changes)]), "Device 1").keys;
        compare(keys({ battery: 0.8 }), "");
        compare(keys({ battery: 0.8, connected: true }), "80%");
        compare(keys({ battery: 0, connected: true }), "0%");
        compare(keys({ connected: true }), "");
    }
}
