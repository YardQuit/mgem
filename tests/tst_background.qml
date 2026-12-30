// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Background
import Mgem.Toolkit

Item {
    id: scene
    width: 300
    height: 100

    OneColour { id: shown; name: "Émile"; size: 32 }

    TestCase {
        name: "Background"
        when: windowShown

        function program(key, more) {
            return Object.assign({ key: key, place: "bar", passive: false, attention: false }, more);
        }

        function test_what_the_helper_tells() {
            compare([BackgroundRules.told("{"), BackgroundRules.told("null"), BackgroundRules.told("[1]").programs], [{}, {}, undefined]);
            const picture = "a".repeat(64) + "-48x48.png";
            const found = BackgroundRules.programs([{ number: 3, key: "a", name: "x\ny\u202e<b>", program: "p", id: "i", icon: "steam",
                picture: picture, passive: true, attention: false, menu: true, only: 1, more: "no" }, null, 4, { number: "5" }]);
            compare(found, [{ number: 3, key: "a", name: "x\ufffdy\ufffd<b>", program: "p", id: "i", icon: "steam", picture: picture,
                passive: true, attention: false, menu: true, only: false }]);
            const odd = BackgroundRules.programs([{ number: 1, key: {}, name: "x".repeat(1000000), icon: "../x", picture: "../" + picture }])[0];
            compare([odd.key, odd.name.length, odd.icon, odd.picture], ["", 41, "", ""], "neither a path nor any length");
            compare(BackgroundRules.programs(new Array(5000).fill({ number: 1 })).length, 32);
            compare(BackgroundRules.programs({ length: 5 }), []);
        }

        function test_menus_from_the_helper() {
            compare(BackgroundRules.menu({ number: 1, line: 0, lines: null }), { number: 1, line: 0, lines: null });
            compare(BackgroundRules.menu({ number: 1, line: 2, lines: [{ divides: true }, { id: 4, text: "A", more: true }, null] }).lines,
                [{ divides: true }, { id: 4, text: "A", off: false, ticked: false, more: true },
                    { id: undefined, text: "", off: false, ticked: false, more: false }]);
            compare(BackgroundRules.menu({ lines: new Array(5000).fill({}) }).lines.length, 500);
            const signs = "\ud83d\ude00".repeat(60) + "\u2026";
            compare(BackgroundRules.menu({ lines: [{ text: signs }] }).lines[0].text, signs, "it is as long as the helper leaves it");
        }

        function test_our_own_drawing() {
            const found = name => BackgroundRules.drawingFor(name, Drawings);
            compare(["steam", "Discord", "com.valvesoftware.Steam", "com.discordapp.Discord"].map(found),
                ["steam-symbolic", "discord-symbolic", "steam-symbolic", "discord-symbolic"]);
            compare(["folder", "", "constructor", "__proto__", "python"].map(found), ["", "", "", "", ""], "a coloured drawing is none");
        }

        function test_icons_that_are_ours() {
            for (const name of ["audio-volume-high", "audio-volume-high-symbolic", "dialog-password"])
                verify(BackgroundRules.isOurs(name, Drawings), "it looks like a part of MGEM: " + name);
            for (const name of ["", "nm-signal-75", "mail-unread-symbolic"])
                verify(!BackgroundRules.isOurs(name, Drawings), name);
        }

        function test_what_is_remembered() {
            const known = new Map();
            let asked = 0;
            for (let i = 0; i < 1000; i++)
                BackgroundRules.remembered(known, "p" + i, () => { asked++; return i; });
            verify(known.size <= 100);
            compare([BackgroundRules.remembered(known, "p999", () => asked++), asked], [999, 1000]);
            compare(BackgroundRules.remembered(known, "none", () => undefined), null);
        }

        function test_split_data() {
            const all = ["a", "b", "c", "d", "e"].map(key => program(key, { program: key }));
            const many = ["a", "b", "c", "d"].map(key => program(key, { program: "many" }));
            const scripts = ["e", "f", "g"].map(key => program(key, { program: "python" }));
            return [
                { tag: "none", programs: [], room: 9, shown: "", rest: "" },
                { tag: "all fit", programs: all.slice(0, 4), room: 4, shown: "abcd", rest: "" },
                { tag: "at most four", programs: all, room: 20, shown: "abcd", rest: "e" },
                { tag: "the arrow needs room too", programs: all.slice(0, 4), room: 3, shown: "ab", rest: "cd" },
                { tag: "only the arrow", programs: all, room: 1, shown: "", rest: "abcde" },
                { tag: "no room", programs: all.slice(0, 1), room: -3, shown: "", rest: "a" },
                { tag: "one with many", programs: many.concat(all.slice(4)), room: 9, shown: "abce", rest: "d" },
                { tag: "one with many and little room", programs: many.concat(all.slice(4)), room: 3, shown: "ae", rest: "bcd" },
                { tag: "each script is a program", programs: many.concat(scripts), room: 9, shown: "aefg", rest: "bcd" },
                { tag: "places", programs: [program("a", { place: "hidden" }), program("b", { place: "list" }), program("c"),
                    program("d", { passive: true })], room: 9, shown: "c", rest: "bd" },
                { tag: "hidden, nothing is there", programs: [program("a", { place: "hidden" })], room: 9, shown: "", rest: "" }
            ];
        }
        function test_split(row) {
            const found = BackgroundRules.split(row.programs, row.room), keys = list => list.map(one => one.key).join("");
            compare([keys(found.shown), keys(found.rest)], [row.shown, row.rest]);
        }

        function test_pages() {
            const line = { divides: true }, one = { text: "a" };
            const lines = (...given) => BackgroundRules.page(given, 0, 20).lines.length;
            compare(lines(line, one, line, line, one, line), 3, "lines that divide nothing are left out");
            const many = new Array(5000).fill(one);
            compare(BackgroundRules.page(many, 0, 20).next, 20);
            compare(BackgroundRules.page(many, 4980, 20).next, 0);
            compare(BackgroundRules.page(many, 4980, 20).lines.length, 20);
        }

        function test_seen() {
            let text = "";
            for (let i = 0; i < 100; i++)
                text = BackgroundRules.withSeen(text, [{ key: "p" + i, name: "Program " + i, item: scene }]);
            const programs = BackgroundRules.seen(text);
            compare([programs.length, programs[0].key, programs[63].name], [64, "p36", "Program 99"]);
            const again = BackgroundRules.withSeen(text, [{ key: "p36", name: "New" }]);
            compare(BackgroundRules.seen(again)[63], { key: "p36", name: "New" }, "one that runs now is the last to leave");
            compare(BackgroundRules.seen('[{"key": {"toString": 1}, "name": "x"}, {"key": "b", "name": {"toString": 1}}]'),
                [{ key: "b", name: "" }]);
            const twice = [{ key: "Safe_icon", name: "Safe" }, { key: "safe Safe_icon", name: "Safe" }];
            compare(BackgroundRules.seen(JSON.stringify(twice)), [twice[1]], "one is seen once");
            const two = [{ key: "icon", name: "One" }, { key: "two icon", name: "Two" }];
            compare(BackgroundRules.seen(JSON.stringify(two)), two, "of another program");
            compare(BackgroundRules.seen("{"), []);
            compare(BackgroundRules.seen('{"length": 3}'), []);
            compare(BackgroundRules.seen('[null, 3, {"key": ""}, {"key": "a"}, {"key": "a"}]'), [{ key: "a", name: "" }]);
        }

        // A picture of 32 by 32 points, of which `colourAt` gives red, green, blue and opacity.
        function drawn(colourAt) {
            const data = [];
            for (let y = 0; y < 32; y++)
                for (let x = 0; x < 32; x++)
                    data.push(...colourAt(x - 15.5, y - 15.5));
            return BackgroundRules.inked(data, 32);
        }

        function test_one_colour() {
            const none = [0, 0, 0, 0], blue = [40, 80, 220, 255], white = [255, 255, 255, 255];
            const inDisc = (x, y, size) => Math.hypot(x, y) < size;
            const disc = drawn((x, y) => inDisc(x, y, 5) ? white : inDisc(x, y, 15) ? blue : none);
            verify(disc.cut && disc.ground[2] > 0.8 && disc.ground[0] < 0.3 && disc.figure[0] > 0.9, "the ground is at the edge");
            verify(drawn((x, y) => Math.abs(x) < 4 ? white : blue).cut, "in a full square too");
            compare(drawn((x, y) => inDisc(x, y, 15) ? blue : none), null, "a disc alone is a spot");
            compare(drawn(() => blue), null);
            compare(drawn(() => none), null);
            compare(drawn((x, y) => inDisc(x, y, 15) ? [128 + 8 * x, 60, 128 - 8 * x, 255] : none), null, "one colour into another");
            compare(drawn((x, y) => inDisc(x, y, 15) && !inDisc(x, y, 11) ? white : none).cut, false, "a shape is as it is");
            compare(drawn((x, y) => x < 0 === y < 0 ? [0, 0, 0, 255] : [0xd9, 0, 0xd8, 255]), null, "Quickshell's sign for none");
        }

        function test_a_letter_without_a_picture() {
            const letter = findChild(shown, "letter");
            tryVerify(() => letter.visible);
            compare(letter.children[0].text, "É");
            shown.sign = { drawing: "", picture: "data:image/svg+xml," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" '
                + 'viewBox="0 0 8 8"><circle cx="4" cy="4" r="4" fill="#d02020"/><circle cx="4" cy="4" r="2" fill="#fff"/></svg>') };
            tryVerify(() => shown.look?.cut === true);
            verify(!letter.visible);
            shown.sign = { drawing: "", picture: Qt.resolvedUrl("icon.svg").toString() };
            tryVerify(() => letter.visible, 2000, "a disc alone is a spot");
            shown.sign = { drawing: "folder", picture: "" };
            tryVerify(() => !letter.visible);
            shown.sign = { drawing: "", picture: "" };
        }
    }
}
