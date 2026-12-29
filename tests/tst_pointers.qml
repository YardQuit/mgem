// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Hyprland
import Mgem.Settings

TestCase {
    name: "Pointers"

    // A device as /proc/bus/input/devices has it.
    function device(title, more) {
        const { handlers, sysfs, prop, ev } = Object.assign(
            { handlers: "mouse0 event4", sysfs: "/devices/pci0000:00/usb1/input/input4", prop: "0", ev: "17" }, more);
        return `I: Bus=0003 Vendor=046d Product=c52b Version=0111\nN: Name="${title}"\nP: Phys=usb-1/input1\n`
            + `S: Sysfs=${sysfs}\nU: Uniq=\nH: Handlers=${handlers} \nB: PROP=${prop}\nB: EV=${ev}\n\n`;
    }

    function all(names, kernel, kept) {
        return PointerRules.all(JSON.stringify({ mice: names.map(name => ({ name: name })) }), kernel, kept ?? []);
    }

    function titles(names, kernel, kept) {
        return all(names, kernel, kept).map(device => device.title);
    }

    function test_names_are_those_of_the_hardware() {
        compare(all(["logitech-g502-hero"], device("Logitech G502 HERO")),
            [{ name: "logitech-g502-hero", title: "Logitech G502 HERO", pad: false, connected: true }]);
        compare(titles(["an-\"odd\"-\\-mouse®"], device("An \"Odd\" \\ Mouse®")), ["An \"Odd\" \\ Mouse®"]);
        compare(titles(["model-2"], device("Model 2") + device("Model")), ["Model 2"], "a number of its own stays");
    }

    // The names are written as Hyprland's deviceNameToInternalString does.
    function test_names_written_oddly_data() {
        return [
            { tag: "a space last", title: "USB OPTICAL MOUSE ", name: "usb-optical-mouse-", shown: "USB OPTICAL MOUSE" },
            { tag: "a comma", title: "Logitech, Inc. Mouse", name: "logitech--inc.-mouse", shown: "Logitech, Inc. Mouse" },
            { tag: "spaces", title: "  A   Mouse", name: "--a---mouse", shown: "A Mouse" },
            { tag: "a line separator", title: "A\u2028Mouse", name: "a\u2028mouse", shown: "A\ufffdMouse" },
            { tag: "a tab", title: "A\tMouse", name: "a\tmouse", shown: "A\ufffdMouse" },
            { tag: "a return", title: "A Mouse\r", name: "a-mouse\r", shown: "A Mouse\ufffd" },
            { tag: "large letters from elsewhere", title: "\u00c5 Mouse", name: "\u00c5-mouse", shown: "\u00c5 Mouse" }
        ];
    }

    function test_names_written_oddly(row) {
        compare(all([row.name], device(row.title)),
            [{ name: row.name, title: row.shown, pad: false, connected: true }]);
        const one = { name: row.name, pointerSpeed: 1, pointerAcceleration: true, leftHanded: false, natural: false };
        compare(own([one]).values.pointers, [one], "and it can have settings");
        const lines = look([one]).split("\n");
        compare(lines.length, look([]).split("\n").length);
        verify(!/[\x00-\x1f\x7f]/.test(lines.find(line => line.includes("pointers"))));
    }

    function test_unseen_characters_are_marked() {
        compare(titles(["a\u202emouse"], device("A\u202eMouse"), ["old\u200bmouse"]), ["A\ufffdMouse", "Old\ufffdmouse"]);
        // Both are shown alike then, so they have a number.
        compare(titles(["a\u200bmouse", "a\u200emouse"], device("A\u200bMouse") + device("A\u200eMouse")),
            ["A\ufffdMouse", "A\ufffdMouse (2)"]);
        compare(titles(["mouse", "mouse-1", "mouse-(2)"], device("Mouse") + device("Mouse") + device("Mouse (2)")).sort(),
            ["Mouse", "Mouse (2)", "Mouse (3)"], "a number that is in a name is not given again");
    }

    function test_two_alike_are_told_apart() {
        const two = device("Mouse") + device("Mouse", { handlers: "mouse1 event5" });
        const found = all(["mouse", "mouse-1"], two);
        compare(found.map(device => device.name), ["mouse", "mouse-1"]);
        compare(found.map(device => device.title), ["Mouse", "Mouse (2)"]);
        // The keyboard of the same receiver has the name without a number.
        compare(titles(["mouse-1"], device("Mouse", { handlers: "sysrq kbd event3" }) + device("Mouse")), ["Mouse"]);
    }

    function test_kinds_data() {
        return [
            { tag: "mouse", more: {}, pad: false },
            { tag: "touchpad", more: { prop: "5", ev: "b" }, pad: true },
            { tag: "stick between the keys", more: { prop: "21", ev: "7" }, pad: false },
            { tag: "tablet", more: { prop: "0", ev: "1f" }, pad: false }
        ];
    }

    function test_kinds(row) {
        compare(all(["thing"], device("Thing", row.more))[0].pad, row.pad);
    }

    function test_what_programs_make_up_is_left_out() {
        const made = device("ydotoold virtual device", { sysfs: "/devices/virtual/input/input30" });
        compare(titles(["ydotoold-virtual-device", "wl_pointer", "mouse"], made + device("Mouse")), ["Mouse"]);
        compare(titles(["mx-master"], device("MX Master", { sysfs: "/devices/virtual/misc/uhid/0005:046D:B012/input/input9" })),
            ["MX Master"], "but not what is connected by Bluetooth");
    }

    function test_one_with_settings_is_there_when_it_is_away() {
        const found = all(["mouse"], device("Mouse"), ["mouse", "old-touchpad"]);
        compare(found.map(device => [device.title, device.connected, device.pad]),
            [["Mouse", true, false], ["Old touchpad", false, true]]);
    }

    function test_nothing_is_said_of_what_is_not_known() {
        for (const answer of ["", "{", "null", "{}"])
            compare(PointerRules.all(answer, device("Mouse"), ["mouse"]),
                [{ name: "mouse", title: "Mouse", pad: false, connected: true }], answer);
    }

    function test_odd_answers() {
        for (const answer of ["", "{", "null", "{}", '{"mice": 3}', '{"mice": [null, {}, {"name": ""}]}'])
            compare(PointerRules.all(answer, device("a b"), []), [], answer);
        compare(titles(["mouse"], ""), []);
    }

    function own(entries) {
        return Look.settings(JSON.stringify({ pointers: entries }));
    }

    function test_settings_of_a_device() {
        const one = { name: "a", pointerSpeed: 3, pointerAcceleration: false, leftHanded: true, natural: true };
        compare(own([one]).values.pointers, [one]);
        compare(own([one]).problems.length, 0);
        compare(own([{ name: "a" }]).values.pointers,
            [{ name: "a", pointerSpeed: 0, pointerAcceleration: true, leftHanded: false, natural: false }]);
    }

    function test_wrong_settings_of_a_device_data() {
        return [
            { tag: "no list", given: "x", left: 0 }, { tag: "null", given: null, left: 0 },
            { tag: "no name", given: [{ pointerSpeed: 3 }], left: 0 },
            { tag: "too long a name", given: [{ name: "a".repeat(201) }], left: 0 },
            { tag: "nothing", given: [null, 3, "a", []], left: 0, problems: 4 },
            { tag: "twice", given: [{ name: "a" }, { name: "a" }], left: 1 },
            { tag: "code for a speed", given: [{ name: "a", pointerSpeed: "0, os.exit()" }], left: 1 },
            { tag: "too fast", given: [{ name: "a", pointerSpeed: 99 }], left: 1 }
        ];
    }

    function test_wrong_settings_of_a_device(row) {
        const found = own(row.given);
        compare(found.values.pointers.length, row.left);
        compare(found.problems.length, row.problems ?? 1);
        for (const one of found.values.pointers)
            verify(one.pointerSpeed === 0 || one.pointerSpeed === 10);
    }

    function test_a_long_list_ends() {
        const found = own(Array.from({ length: 5000 }, (_, index) => ({ name: "mouse-" + index, pointerSpeed: "x" })));
        compare(found.values.pointers.length, 64);
        verify(found.problems.length <= 65 && found.problems.some(problem => problem.includes("64")));
    }

    function test_what_is_not_known_of_an_entry_stays() {
        const text = JSON.stringify({ pointers: [{ name: "a", pointerSpeed: 1, note: "mine" }, { name: "b", note: "too" }] });
        const saved = changes => JSON.parse(Look.changed(text, { pointers: changes })).pointers;
        compare(saved([{ name: "a", pointerSpeed: 2 }, { name: "c" }]),
            [{ name: "a", pointerSpeed: 2, note: "mine" }, { name: "c" }], "but one that is taken out goes");
        compare(JSON.parse(Look.changed('{"pointers": 3}', { pointers: [{ name: "a" }] })).pointers, [{ name: "a" }]);
        compare(JSON.parse(Look.changed('{"pointers": [null, 3]}', { pointers: [{ name: "a" }] })).pointers, [{ name: "a" }]);
    }

    function look(entries) {
        return Config.look(own(entries).values, Look.theme("{}", false).values, Keyboard.computer("", ""));
    }

    function test_hyprland_is_told() {
        verify(look([]).includes("    pointers = {  },\n"));
        verify(look([{ name: "a mouse", pointerSpeed: -4, leftHanded: true }]).includes('    pointers = { { name = "a mouse", '
            + "speed = -4, acceleration = true, left_handed = true, natural = false } },\n"));
    }

    function test_a_name_adds_nothing() {
        const name = 'x" }, os.execute("y"), { name = "\\';
        const text = look([{ name: name }]);
        compare(text.split("\n").length, look([]).split("\n").length);
        verify(text.includes('name = "x\\" }, os.execute(\\"y\\"), { name = \\"\\\\", speed'), "each quote and backslash is marked");
        // Nor to the settings, where it is kept as it is.
        compare(JSON.parse(Look.changed("{}", { pointers: [{ name: name }] })), { pointers: [{ name: name }] });
    }
}
