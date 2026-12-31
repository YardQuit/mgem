// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Hyprland/ShortcutRules.js" as Rules

TestCase {
    name: "Shortcuts"
    readonly property var none: Rules.read("")

    function test_the_menus_have_a_key_that_is_free() {
        compare(Rules.usual.menus, ["SUPER + X"]);
        const others = Object.keys(Rules.usual).filter(name => name !== "menus"
            && Rules.usual[name].some(keys => Rules.same(keys, "SUPER + X")));
        compare(others, []);
    }

    function test_an_own_use_of_the_menus_key_wins() {
        const saved = Rules.read(JSON.stringify({ own: [{ keys: "SUPER + X", command: "true" }] }));
        compare(saved.keys.menus, []);
    }

    function test_keys_have_one_form_data() {
        return [{ tag: "SUPER + F", found: "SUPER + F" }, { tag: "shift+super+e", found: "SUPER + SHIFT + E" }, { tag: " ", found: "" },
            { tag: "XF86AudioMute", found: "XF86AudioMute" }, { tag: "SUPER + code:59", found: "SUPER + code:59" },
            { tag: "HYPER + F", found: null }, { tag: "SUPER + ", found: null }, { tag: 'SUPER + F", x', found: null }];
    }

    function test_keys_have_one_form(row) {
        compare(Rules.canonical(row.tag), row.found);
    }

    function test_a_tap_of_super_data() {
        return [{ tag: "SUPER" }, { tag: " super " }, { tag: "SUPER + Super_L" }, { tag: "Super_R" }];
    }

    function test_a_tap_of_super(row) {
        compare(Rules.canonical(row.tag), Rules.tap);
    }

    function test_a_tap_among_other_keys() {
        compare(Rules.canonical("SHIFT + Super_L"), "SHIFT + Super_L", "with another key it is none");
        compare(Rules.spoken(Rules.tap), "Super alone");
        verify(!Rules.isTyping(Rules.tap));
        verify(!Rules.isOfPrograms(Rules.tap));
        for (const name of Object.keys(Rules.usual))
            verify(!Rules.usual[name].includes(Rules.tap), "it is not on from the start");
        let saved = Rules.assigned(none, "launch", ["SUPER + Space", Rules.tap]);
        compare(Rules.read(Rules.written(saved)).keys, { launch: ["SUPER + Space", "SUPER"] });
        verify(Rules.lua(saved).includes('launch = { "SUPER + Space", "SUPER" },'));
        saved = Rules.added(saved, "mine", Rules.tap);
        compare([saved.keys, saved.own], [{}, [{ keys: ["SUPER"], command: "mine" }]], "only one thing has it");
        const bind = (said, key) => ({ description: said, modmask: 64, key: key, keycode: 0, submap: "" });
        const holder = binds => Rules.holder(Rules.all(none, JSON.stringify(binds)), Rules.tap, "");
        compare(holder([bind("Mine", "Super_L")]).said, "Mine", "nor is it taken from one's own config");
        compare(holder([bind("mgem: tap", "Super_L"), bind("mgem: launch", "Super_R")]), null);
    }

    function test_what_a_tap_begins_with_data() {
        return [{ tag: "left", key: Qt.Key_Super_L, held: 0, found: true },
            { tag: "right", key: Qt.Key_Super_R, held: 0, found: true },
            { tag: "as Meta, which it is itself", key: Qt.Key_Meta, held: Qt.MetaModifier, found: true },
            { tag: "with Shift", key: Qt.Key_Super_L, held: Qt.ShiftModifier, found: false },
            { tag: "with Ctrl", key: Qt.Key_Super_L, held: Qt.ControlModifier, found: false },
            { tag: "with Alt", key: Qt.Key_Super_L, held: Qt.AltModifier, found: false },
            { tag: "Ctrl", key: Qt.Key_Control, held: 0, found: false }];
    }

    function test_what_a_tap_begins_with(row) {
        compare(Rules.isSuperAlone(row.key, row.held), row.found);
    }

    function test_a_tap_is_as_short_for_hyprland() {
        const request = new XMLHttpRequest();
        request.open("GET", Qt.resolvedUrl("../hyprland/tap.lua"), false);
        request.send();
        compare(Number(/^local LONGEST = ([0-9]+)$/m.exec(request.responseText)[1]), Rules.tapTime);
    }

    function test_the_usual_ones_have_that_form() {
        for (const name of Object.keys(Rules.usual))
            compare(Rules.usual[name].map(Rules.canonical), Rules.usual[name], name);
    }

    function test_spoken() {
        compare(Rules.spoken("SUPER + SHIFT + E"), "Super+Shift+E");
        compare(Rules.spoken("SUPER + left"), "Super+Left");
        compare(Rules.spoken("SUPER + SHIFT + code:10"), "Super+Shift+1");
        compare(Rules.spoken("CTRL + code:59"), "Ctrl+Key 59");
        compare(Rules.spoken("XF86AudioMute"), "Mute");
        compare(Rules.spoken(""), "");
        compare(Rules.spoken("SUPER + constructor"), "Super+Constructor");
    }

    function test_read() {
        const found = Rules.read(JSON.stringify({ keys: { files: "super+p", close: "", lock: "SUPER + Escape", nothing: "SUPER + X", mode: 3 },
            own: [{ keys: "SUPER + T", command: "kitty htop" }, { keys: "SUPER + U", command: "two\nlines" }, { command: "x" }, 7] }));
        compare([found.keys, found.own, found.broken], [{ files: ["SUPER + P"], close: [] }, [{ keys: ["SUPER + T"], command: "kitty htop" }], false]);
        const kept = JSON.parse(Rules.written(Rules.assigned(found, "mode", ["SUPER + F9"])));
        compare(kept.keys, { nothing: "SUPER + X", mode: ["SUPER + F9"], files: ["SUPER + P"], close: [] }, "what is not known stays in the file");
        compare(kept.own.length, 4);
        compare(kept.own[0], { keys: ["SUPER + T"], command: "kitty htop" });
        compare(JSON.parse(Rules.written(Rules.read('{"later": 1}'))).later, 1);
        verify(Rules.read("{").broken);
        verify(Rules.read("[]").broken);
        const again = Rules.read(Rules.written(found));
        compare([again.keys, again.own], [found.keys, found.own]);
    }

    function test_an_older_file_data() {
        const usual = ["SUPER + left", "SUPER + H"];
        return [{ tag: "nothing", keys: {}, found: usual },
            { tag: "first changed", keys: { focus_left: "SUPER + F9" }, found: ["SUPER + F9", "SUPER + H"] },
            { tag: "second changed", keys: { focus_left_too: "SUPER + F9" }, found: ["SUPER + left", "SUPER + F9"] },
            { tag: "first emptied", keys: { focus_left: "" }, found: ["SUPER + H"] },
            { tag: "both emptied", keys: { focus_left: "", focus_left_too: "" }, found: [] },
            { tag: "doubled", keys: { focus_left: "SUPER + H" }, found: ["SUPER + H"] },
            { tag: "both changed", keys: { focus_left: "SUPER + F8", focus_left_too: "SUPER + F9" }, found: ["SUPER + F8", "SUPER + F9"] },
            { tag: "wrong second", keys: { focus_left_too: "HYPER + F" }, found: usual },
            { tag: "list", keys: { focus_left: ["SUPER + F9"] }, found: ["SUPER + F9"] },
            { tag: "list and a second name", keys: { focus_left: ["SUPER + F9"], focus_left_too: "SUPER + F8" }, found: ["SUPER + F9", "SUPER + F8"] },
            { tag: "list and a wrong second", keys: { focus_left: ["SUPER + F9"], focus_left_too: "HYPER + F" }, found: ["SUPER + F9"] },
            { tag: "empty list", keys: { focus_left: [] }, found: [] },
            { tag: "wrong list", keys: { focus_left: ["HYPER + F", 4] }, found: usual },
            { tag: "partly wrong", keys: { focus_left: ["HYPER + F", "SUPER+F9", "super + f9"] }, found: ["SUPER + F9"] }];
    }

    function test_an_older_file(row) {
        const saved = Rules.read(JSON.stringify({ keys: row.keys })), has = read => read.keys.focus_left ?? Rules.usual.focus_left;
        compare(has(saved), row.found);
        compare(has(Rules.read(Rules.written(saved))), row.found, "and after it was written");
    }

    function test_what_is_wrong_stays() {
        const text = JSON.stringify({ keys: { focus_left: ["bad +", "SUPER + F9"], focus_up_too: "bad +", mode: 3, lock: ["bad +"] },
            own: [{ keys: ["SUPER + T", "bad +"], command: "x" }, { keys: ["bad +"], command: "y" }] });
        let saved = Rules.read(text);
        compare(saved.own, [{ keys: ["SUPER + T"], command: "x", odd: ["bad +"] }]);
        saved = Rules.assigned(Rules.assigned(saved, "focus_left", []), "own:0", []);
        const kept = JSON.parse(Rules.written(saved));
        compare(kept.keys, { focus_up_too: "bad +", mode: 3, lock: ["bad +"], focus_left: ["", "bad +"] });
        compare(kept.own, [{ keys: ["", "bad +"], command: "x" }, { keys: ["bad +"], command: "y" }]);
        const again = Rules.read(JSON.stringify(kept));
        compare([again.keys.focus_left, again.own[0].keys], [[], []], "no keys stay none");
    }

    function test_one_without_usual_keys() {
        compare(Rules.usual.notices, []);
        const saved = Rules.assigned(Rules.read(""), "notices", ["SUPER + I"]);
        compare(saved.keys, { notices: ["SUPER + I"] });
        compare(Rules.assigned(saved, "notices", []).keys, {});
    }

    function test_new_usual_keys_take_nothing_away() {
        const found = Rules.read(JSON.stringify({ keys: { files: "SUPER + L" }, own: [{ keys: "SUPER + H", command: "mine" }] }));
        compare(found.keys, { files: ["SUPER + L"], focus_left: ["SUPER + left"], focus_right: ["SUPER + right"] });
        compare(Rules.usual.move_down, ["SUPER + SHIFT + down", "SUPER + SHIFT + J"]);
        const own = [{ keys: "SUPER + SHIFT + P", command: "mine" }];
        compare(Rules.read(JSON.stringify({ own })).keys, { record_part: ["SUPER + SHIFT + Print"] });
        compare(Rules.read('{"own": [{"keys": "SUPER + Z", "command": "mine"}]}').keys, { whole_screen: ["SUPER + F11"] });
        compare(Rules.read('{"keys": {"focus_up_too": "SUPER + K"}, "own": [{"keys": "SUPER + K", "command": "x"}]}').keys, {},
            "but what the file says of both is left as it is");
    }

    function test_keys_of_one_that_is_gone_are_free() {
        const saved = Rules.read('{"keys": {"demo": "SUPER + F9"}}');
        const taken = Rules.assigned(saved, "files", ["SUPER + Y"]);
        compare(taken.keys, { files: ["SUPER + Y"] }, "nothing else has Super+Y");
        compare(JSON.parse(Rules.written(taken)).keys.demo, "SUPER + F9", "what the file says of it stays");
        const bind = { description: "mgem: demo", modmask: 64, key: "Y", keycode: 0, submap: "" };
        compare(Rules.holder(Rules.all(saved, JSON.stringify([bind])), "SUPER + Y", ""), null, "a session that still has it");
    }

    function test_keys_that_came_later_data() {
        return [{ tag: "share", keys: "SUPER + W" }, { tag: "dark", keys: "SUPER + D" },
            { tag: "page_down", keys: "SUPER + V" }, { tag: "page_up", keys: "SUPER + SHIFT + V" }];
    }

    function test_keys_that_came_later(row) {
        compare(Rules.usual[row.tag], [row.keys]);
        compare(Object.keys(Rules.usual).filter(name => Rules.usual[name].includes(row.keys)), [row.tag]);
        compare(Rules.read(JSON.stringify({ own: [{ keys: row.keys, command: "mine" }] })).keys, { [row.tag]: [] },
            "one's own keys stay");
        compare(Rules.read(JSON.stringify({ keys: { files: row.keys } })).keys, { files: [row.keys], [row.tag]: [] },
            "also when another of MGEM's has them");
    }

    function test_no_code_gets_into_the_lua() {
        const text = Rules.lua(Rules.read(JSON.stringify({ keys: { files: '", x = "' }, own: [{ keys: "SUPER + T", command: 'a "b" \\' }] })));
        verify(text.includes('files = "SUPER + F",'));
        verify(text.includes('command = "a \\"b\\" \\\\" }'));
    }

    function test_the_lua() {
        const text = Rules.lua(Rules.read(JSON.stringify({ keys: { focus_left: ["SUPER + F7", "SUPER + F8", "SUPER + F9"], close: [] },
            own: [{ keys: ["SUPER + T", "SUPER + Y"], command: "x" }, { keys: [], command: "none" }] })));
        verify(text.includes('focus_left = { "SUPER + F7", "SUPER + F8", "SUPER + F9" },'));
        verify(text.includes('focus_left = "SUPER + F7",\n        focus_left_too = "SUPER + F8",'), "for a keys.lua of before");
        verify(text.includes('close = "",'));
        verify(text.includes('close = {  },'));
        verify(text.includes('{ keys = "SUPER + T", command = "x" },\n        { keys = "SUPER + Y", command = "x" },'));
        verify(!text.includes('none'));
    }

    function test_assigned() {
        let saved = Rules.assigned(none, "files", ["SUPER + C"]);
        compare(saved.keys, { files: ["SUPER + C"], control: [] }, "the one that had them has none");
        saved = Rules.assigned(saved, "files", ["SUPER + F"]);
        compare(saved.keys, { control: [] });
        compare(Rules.assigned(saved, "control", Rules.usual.control).keys, {});
        saved = Rules.assigned(none, "files", ["SUPER + F", "SUPER + H", "super+h"].map(Rules.canonical));
        compare(saved.keys, { files: ["SUPER + F", "SUPER + H"], focus_left: ["SUPER + left"] }, "only that key goes from another");
        saved = Rules.assigned(saved, "files", ["SUPER + H"]);
        compare(saved.keys.files, ["SUPER + H"], "one is deleted");
        compare(Rules.assigned(saved, "files", []).keys.files, [], "and the last one");
        saved = Rules.added(none, "kitty htop", "SUPER + F");
        compare(saved.own, [{ keys: ["SUPER + F"], command: "kitty htop" }]);
        compare(saved.keys, { files: [] });
        compare(Rules.assigned(saved, "files", ["SUPER + F"]).own[0].keys, []);
        compare(Rules.assigned(saved, "own:0", ["SUPER + F", "SUPER + T"]).own[0].keys, ["SUPER + F", "SUPER + T"]);
        compare(Rules.removed(Rules.added(saved, "two", "SUPER + 2"), "own:0").own.map(one => one.command), ["two"]);
        compare(none.own.length, 0, "nothing is changed in place");
    }

    function test_restored() {
        let saved = Rules.added(Rules.assigned(none, "focus_left", ["SUPER + F9"]), "mine", "SUPER + H");
        saved = Rules.assigned(saved, "own:0", ["SUPER + H", "SUPER + T"]);
        let list = Rules.all(saved, "[]"), wish = Rules.restored(saved, list, ["focus_left"]);
        compare([wish.saved.keys, wish.saved.own[0].keys], [{}, ["SUPER + T"]]);
        compare(wish.lost.map(one => one.keys + " " + one.from.value), ["SUPER + H own:0"]);
        compare(wish.kept, []);
        list = Rules.all(saved, JSON.stringify([{ description: "Theirs", modmask: 64, key: "left", keycode: 0, submap: "" }]));
        wish = Rules.restored(saved, list, Object.keys(Rules.usual));
        compare(wish.saved.keys, { focus_left: ["SUPER + H"] }, "keys of one's own config stay there");
        compare(wish.kept.map(one => one.keys), ["SUPER + left"]);
        compare(wish.lost.map(one => one.from.value), ["own:0"]);
    }

    // Someone without any other key needs these, so they are not to be given away.
    function test_the_way_back_stays() {
        const list = Rules.all(Rules.read(""), JSON.stringify([{
            description: "mgem: usual", modmask: 69, key: "BackSpace", keycode: 0, submap: "" }]));
        const holder = Rules.holder(list, "SUPER + CTRL + SHIFT + BackSpace", "files");
        compare([holder?.name, holder && Rules.isFixed(holder)], ["usual", true]);
        compare(Rules.spoken(holder.keys[0]), "Super+Ctrl+Shift+Backspace");
    }

    function test_all() {
        const bind = (description, modmask, key, other) => Object.assign({ description, modmask, key, keycode: 0, submap: "" }, other);
        const list = Rules.all(Rules.read('{"keys": {"files": ["SUPER + P", "SUPER + F9"]}}'), JSON.stringify([bind("mgem: files", 64, "P"),
            bind("mgem: focus_left_too", 64, "H"), bind("mgem: power", 0, "XF86PowerOff"), bind("", 65, "x"), bind("Mine", 4, "", { keycode: 10 }),
            bind("", 64, "r", { submap: "resize" })]));
        const files = list.find(one => one.value === "files");
        compare([files.keys, files.changed], [["SUPER + P", "SUPER + F9"], true]);
        compare(list.filter(one => one.kind === "fixed").map(one => one.name), ["power"]);
        compare(list.filter(one => one.kind === "file").map(one => one.keys + one.said), ["SUPER + SHIFT + x", "CTRL + code:10Mine"]);
        compare(Rules.holder(list, "SUPER + f9", "").value, "files");
        compare(Rules.holder(list, "SUPER + P", "files"), null);
        compare(Rules.holder(list, "SUPER + J", "").value, "focus_down");
        compare(Rules.holder(list, "SUPER + SHIFT + code:12", "").value, "send_3");
        const twice = Rules.all(none, JSON.stringify([bind("", 64, "Q")]));
        compare(Rules.holder(twice, "SUPER + Q", "files").kind, "file", "one that cannot give them away counts first");
        compare(Rules.all(none, "no session").length, Object.keys(Rules.usual).length);
    }

    function test_pressed_data() {
        const meta = Qt.MetaModifier, shift = Qt.ShiftModifier;
        return [{ key: Qt.Key_P, held: meta, found: "SUPER + P" }, { key: Qt.Key_E, held: meta | shift, found: "SUPER + SHIFT + E" },
            { key: Qt.Key_Left, held: meta | Qt.ControlModifier, found: "SUPER + CTRL + left" }, { key: Qt.Key_F5, held: 0, found: "F5" },
            { key: Qt.Key_Backtab, held: Qt.AltModifier | shift, found: "ALT + SHIFT + Tab" }, { key: Qt.Key_3, held: meta, found: "SUPER + 3" },
            { key: Qt.Key_Comma, held: meta, found: "SUPER + comma" }, { key: Qt.Key_VolumeUp, held: 0, found: "XF86AudioRaiseVolume" },
            { key: Qt.Key_MicMute, held: 0, found: "XF86AudioMicMute" }, { key: Qt.Key_MonBrightnessUp, held: 0, found: "XF86MonBrightnessUp" },
            { key: Qt.Key_MonBrightnessDown, held: 0, found: "XF86MonBrightnessDown" }, { key: Qt.Key_PageDown, held: meta, found: "SUPER + Next" },
            { key: Qt.Key_Print, held: 0, found: "Print" }, { key: Qt.Key_Menu, held: 0, found: "Menu" }, { key: Qt.Key_Return, held: meta, found: "SUPER + Return" },
            { key: Qt.Key_Space, held: meta, found: "SUPER + Space" }, { key: Qt.Key_Delete, held: meta, found: "SUPER + Delete" }]
            .map(row => Object.assign({ tag: row.found }, row));
    }

    function test_pressed(row) {
        compare(Rules.pressed(row.key, row.held, 0), row.found);
        verify(Rules.canonical(row.found) === row.found);
    }

    function test_pressed_oddities() {
        for (const key of [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Meta, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_CapsLock])
            compare(Rules.pressed(key, Qt.MetaModifier, 50), "");
        compare(Rules.pressed(Qt.Key_Exclam, Qt.MetaModifier | Qt.ShiftModifier, 10), "SUPER + SHIFT + code:10");
        compare(Rules.pressed(Qt.Key_Aring, Qt.MetaModifier, 34), "SUPER + code:34");
        compare(Rules.pressed(Qt.Key_1, Qt.MetaModifier | Qt.KeypadModifier, 87), "SUPER + code:87");
        compare(Rules.pressed(Qt.Key_Aring, Qt.MetaModifier, 0), null);
        compare(Rules.pressed(Qt.Key_End, Qt.MetaModifier | Qt.KeypadModifier, 87), "SUPER + code:87");
        compare(Rules.pressed(Qt.Key_Enter, Qt.MetaModifier | Qt.KeypadModifier, 104), "SUPER + KP_Enter");
        compare(Rules.pressed(Qt.Key_PowerOff, 0, 124), "XF86PowerOff");
    }

    function test_the_keys_of_a_command_follow_its_name() {
        const code = "mgem layout 'Code'", work = "mgem layout 'Work'";
        const saved = { changed: {}, own: [{ keys: ["SUPER + ALT + 1", "F5"], command: code },
            { keys: ["SUPER + ALT + 2"], command: "mgem files" }, { keys: ["SUPER + ALT + 3"], command: code }] };
        compare(Rules.keysOf(saved, code), ["SUPER + ALT + 1", "F5", "SUPER + ALT + 3"]);
        compare(Rules.keysOf(saved, work), []);
        const next = Rules.recommanded(saved, code, work);
        compare(next.own.map(one => one.command), [work, "mgem files", work]);
        compare(Rules.keysOf(next, work), Rules.keysOf(saved, code));
        compare(Rules.recommanded(saved, code, "").own, [saved.own[1]]);
        compare(Rules.recommanded(saved, work, ""), null);
        compare(saved.own[0].command, code, "what was given stays as it was");
    }

    function test_what_is_needed_for_typing() {
        for (const keys of ["E", "SHIFT + E", "Return", "SHIFT + left", "BackSpace"])
            verify(Rules.isTyping(keys), keys);
        for (const keys of ["SUPER + E", "CTRL + ALT + E", "F5", "SHIFT + F5", "XF86AudioMute", "Print"])
            verify(!Rules.isTyping(keys), keys);
        verify(Rules.isOfPrograms("CTRL + C"));
        verify(Rules.isOfPrograms("F5"));
        verify(!Rules.isOfPrograms("SUPER + CTRL + C"));
        verify(!Rules.isOfPrograms("Print"));
    }

}
