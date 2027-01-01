// SPDX-License-Identifier: GPL-3.0-or-later
// What "mgem settings", "get", "set" and "unset" answer. The commands themselves are in settings_command.sh.
import QtQuick
import QtTest
import Mgem.Settings
import Mgem.Toolkit

TestCase {
    name: "Command"

    readonly property var usual: Look.settings("{}").values

    function ask(command, name, value, text, form) {
        const asked = { command: command, name: name ?? "", value: value ?? "", form: form ?? "" };
        return Command.answer(asked, text ?? "{}");
    }

    function typed(value) {
        return typeof value === "string" ? value : JSON.stringify(value);
    }

    // The settings that a file with this text has after a command that is not refused.
    function after(command, name, value, text) {
        const found = ask(command, name, value, text);
        compare(found.errors.join("\n"), "", name);
        verify(!found.failed);
        const saved = Look.changed(text ?? "", found.changes);
        compare(Look.settings(saved).problems.join("\n"), "", name);
        return { values: Look.settings(saved).values, file: JSON.parse(saved) };
    }

    function test_every_setting_says_what_it_can_be() {
        for (const name of Look.names()) {
            const rule = Look.ruleOf(name);
            verify(Look.right(name) !== "", name);
            // A pattern or a function cannot be told from the words alone.
            if ((rule.form || rule.each) && !rule.words)
                verify(rule.says, name + " has no sentence");
        }
    }

    function test_every_setting_takes_its_usual_value_back() {
        for (const name of Look.names()) {
            if (Look.ruleOf(name).kept)
                continue;
            compare(after("set", name, typed(usual[name])).values[name], usual[name], name);
        }
    }

    function test_every_word_is_taken_and_others_are_not() {
        for (const name of Look.names()) {
            const words = Look.ruleOf(name).kept ? [] : Look.wordsOf(name);
            for (const word of words)
                compare(typed(after("set", name, word).values[name]), word, name);
            if (words.length) {
                const refused = ask("set", name, "nothing of the kind");
                verify(refused.failed && refused.changes === null, name);
                verify(refused.errors[0].endsWith("It is " + Look.right(name) + "."), refused.errors[0]);
            }
        }
    }

    function test_refused_data() {
        const most = Array.from({ length: 10 }, (_, at) => ({ name: String(at + 1), layout: "a" }));
        const strange = (name, why) => `${name} ${why}. It is ${Look.right(name)}.`;
        return [
            { tag: "true or false", name: "dark", given: "yes", says: 'dark cannot be "yes". It is true or false.' },
            { tag: "above", name: "fontSize", given: "21", says: strange("fontSize", "cannot be 21") },
            { tag: "below", name: "fontSize", given: "9" },
            { tag: "a part", name: "corners", given: "2.5" },
            { tag: "no number", name: "corners", given: "" },
            { tag: "almost a number", name: "corners", given: "3px" },
            { tag: "neither a size nor 0", name: "barFontSize", given: "3",
                says: "barFontSize cannot be 3. It is a whole number from 10 to 20, or 0." },
            { tag: "word", name: "firstMenu", given: "desk", says: 'firstMenu cannot be "desk". It is logo, name or both.' },
            { tag: "no colour", name: "frameColour", given: "#12345",
                says: 'frameColour cannot be "#12345". It is theme, ink or a colour written as #rrggbb.' },
            { tag: "more after it", name: "dark", given: "true\n" },
            { tag: "theme name", name: "theme", given: "../x" },
            { tag: "font", name: "font", given: 'a"b' },
            { tag: "path", name: "wallpaper", given: "picture.png" },
            { tag: "keyboard", name: "layouts", given: "us;se" },
            { tag: "server", name: "keyServer", given: "http://a b" },
            { tag: "no JSON", name: "notices", given: "[", says: strange("notices", "is not changed, as that is no list in JSON") },
            { tag: "one entry alone", name: "notices", given: '{"name": "a"}' },
            { tag: "no entry", name: "notices", given: "[4]" },
            { tag: "no name", name: "notices", given: '[{"show": "keep"}]' },
            { tag: "a name twice", name: "notices", given: '[{"name": "a"}, {"name": "a"}]' },
            { tag: "a word in an entry", name: "notices", given: '[{"name": "a", "show": "no"}]',
                says: strange("notices", 'is not changed: In "notices", "show" cannot be "no"') },
            { tag: "a word too many", name: "pointers", given: '[{"name": "a", "speed": 1}]',
                says: strange("pointers", 'is not changed, as an entry has "speed", which is not known') },
            { tag: "limit in an entry", name: "depth", given: '[{"name": "dark", "gap": 20}]' },
            { tag: "widths", name: "stripLayouts", given: '[{"name": "a", "widths": []}]' },
            { tag: "too many", name: "stripUses", given: JSON.stringify(most) },
            { tag: "not text", name: "font", given: "a\ufffd" },
            { tag: "half a sign", name: "collections", given: '[{"name": "a", "programs": ["\\ud800"]}]',
                says: "collections is not changed, as that is not text." },
            { tag: "half a sign in a name", name: "notices", given: '[{"name": "\\udc00"}]' },
            { tag: "half a sign after a whole one", name: "notices", given: '[{"name": "\\ud83d\\ude00\\ude00"}]' },
            { tag: "what stands for bytes, in JSON", name: "notices", given: '[{"name": "\\ufffd"}]' },
            { tag: "a text for an entry", name: "notices", given: '["abc"]',
                says: strange("notices", "is not changed, as an entry is not in { }") },
            { tag: "a list for an entry", name: "notices", given: "[[]]" }
        ];
    }

    function test_refused(data) {
        const found = ask("set", data.name, data.given);
        verify(found.failed);
        compare(found.changes, null);
        compare(found.errors.length, 1);
        if (data.says)
            compare(found.errors[0], data.says);
    }

    function test_lists_come_back_as_they_are_shown() {
        const file = JSON.stringify({
            depth: [{ name: "dark", others: 20 }, { name: "light-strip", gap: 3 }],
            stripLayouts: [
                { name: "Code", widths: [60, 40], programs: ["editor", ""], below: [[{ program: "shell", height: 50 }]] },
                { name: "Two", widths: [50, 50] }
            ],
            stripUses: [{ name: "2", layout: "Code" }],
            collections: [{ name: "Mine", programs: ["editor"] }],
            programCategories: [{ name: "editor", category: "office" }],
            barParts: [{ name: "clock", zone: "centre" }, { name: "applet:weather", zone: "hidden" }],
            background: [{ name: "steam", place: "list" }],
            notices: [{ name: "chat", show: "keep" }],
            pointers: [{ name: "a mouse", pointerSpeed: 3 }],
            stripScreens: [{ name: "DP-1", windows: 3 }]
        });
        const values = Look.settings(file).values;
        for (const name of Look.names().filter(one => Look.ruleOf(one).each && !Look.ruleOf(one).kept)) {
            const shown = ask("get", name, "", file).out[0];
            compare(after("set", name, shown, "{}").values[name], values[name], name);
        }
    }

    function test_a_list_is_what_was_given() {
        const file = JSON.stringify({ depth: [{ name: "dark", others: 20, later: 1 }],
            pointers: [{ name: "a", pointerSpeed: 5 }] });
        const depth = after("set", "depth", '[{"name": "dark", "gap": 2}]', file).file.depth;
        compare(depth, [{ name: "dark", gap: 2, later: 1 }], "known and not given goes, what is not known stays");
        compare(after("set", "pointers", '[{"name": "a"}]', file).values.pointers[0].pointerSpeed, 0);
        compare(after("set", "pointers", "[]", file).file.pointers, []);
    }

    // What the limits and words are: a setting that changes one changes what scripts can count on.
    function test_limits_and_words() {
        const limits = {
            fontSize: [10, 20], barFontSize: [10, 20, 0], terminalFontSize: [10, 20, 0], fixedFontSize: [10, 20, 0],
            documentFontSize: [10, 20, 0], corners: [0, 20], iconSize: [32, 96], sheets: [1, 3], gap: [0, 32],
            stripWindows: [1, 6], frameWidth: [1, 8], screenshotDelay: [0, 60], volumeStep: [1, 10],
            pointerSpeed: [-10, 10], hidePointer: [0, 30], repeatDelay: [150, 1000], repeatRate: [10, 60],
            mainsDim: [0, 60], mainsOff: [0, 60], mainsSleep: [0, 120], batteryDim: [0, 60], batteryOff: [0, 60],
            batterySleep: [0, 120], lockAfter: [0, 120], promptFolders: [1, 5], promptLines: [1, 2]
        };
        const titles = "lines fine bars double slanted crossed dots bricks coloured ink accent plain";
        const words = {
            firstMenu: "logo name both", titleStyle: titles, tiledTitleStyle: titles, deskColour: "theme",
            accentColour: "theme", frameColour: "theme ink", otherFrames: "theme ink none", stackActive: "theme ink",
            stackOther: "theme ink", fileView: "icons list details", fileOrder: "name date size type",
            pickerForm: "hex rgb hsl hsv oklch unit",
            layoutSwitch: " grp:alt_shift_toggle grp:ctrl_shift_toggle grp:caps_toggle",
            capsLock: " none ctrl:nocaps caps:escape", composeKey: " none compose:ralt compose:menu",
            powerKey: " sleep none", lid: " none", clockHours: " 12 24", weekStart: " monday saturday sunday"
        };
        for (const name of Look.names()) {
            if (typeof usual[name] === "number")
                verify(name in limits, name + " has no limits here");
            else if (typeof usual[name] === "string" && Look.ruleOf(name).words)
                verify(name in words, name + " has no words here");
        }
        for (const [name, [from, to, off]] of Object.entries(limits)) {
            compare(Look.right(name), `a whole number from ${from} to ${to}` + (off === 0 ? ", or 0" : ""), name);
            for (const number of off === 0 ? [from, to, 0] : [from, to])
                compare(after("set", name, String(number)).values[name], number, name);
            for (const number of [from - 1, to + 1].filter(one => !(off === 0 && one === 0)))
                verify(ask("set", name, String(number)).failed, `${name} ${number}`);
        }
        for (const [name, all] of Object.entries(words))
            compare(Look.wordsOf(name).join(" "), all, name);
    }

    function many(count, made) {
        return Array.from({ length: count }, (_, at) => made(at));
    }

    // The numbers that each sentence names, what it says is taken, and what is one past it.
    function test_sentences_data() {
        const named = count => many(count, at => ({ name: "n" + at }));
        const layout = more => [Object.assign({ name: "a", widths: [50, 50] }, more)];
        const font = length => "f".repeat(length);
        const fonts = ["barFont", "terminalFont", "fixedFont", "documentFont"].map(name => ({
            tag: name, numbers: "100", taken: [font(100), ""], refused: [font(101)] }));
        return fonts.concat([
            { tag: "font", numbers: "1 100", taken: [font(1), font(100)], refused: ["", font(101)] },
            { tag: "barParts", numbers: "64", taken: [many(64, at => ({ name: "applet:" + at }))],
                refused: [many(65, at => ({ name: "applet:" + at }))] },
            { tag: "background", numbers: "64", taken: [named(64)], refused: [named(65)] },
            { tag: "notices", numbers: "64", taken: [named(64)], refused: [named(65)] },
            { tag: "pointers", numbers: "64 -10 10", taken: [named(64), [{ name: "a", pointerSpeed: -10 }],
                [{ name: "a", pointerSpeed: 10 }]], refused: [named(65), [{ name: "a", pointerSpeed: -11 }],
                [{ name: "a", pointerSpeed: 11 }]] },
            { tag: "depth", numbers: "8 0 60 0 8",
                taken: [[{ name: "dark", shadow: 0, others: 60, behind: 60, gap: 8 }], [{ name: "light", gap: 0 }]],
                refused: [[{ name: "dark", shadow: -1 }], [{ name: "dark", others: 61 }],
                    [{ name: "dark", behind: 61 }],
                    [{ name: "dark", gap: 9 }]] },
            { tag: "stripScreens", numbers: "16 1 6", taken: [many(16, at => ({ name: "DP-" + at, windows: 1 })),
                [{ name: "a", windows: 6 }]], refused: [many(17, at => ({ name: "DP-" + at })),
                [{ name: "a", windows: 0 }], [{ name: "a", windows: 7 }]] },
            { tag: "stripLayouts", numbers: "40 60 20 5 100",
                taken: [many(40, at => ({ name: "n" + at, widths: [50, 50] })), layout({ name: "n".repeat(60) }),
                    layout({ widths: many(20, () => 5) })],
                refused: [many(41, at => ({ name: "n" + at, widths: [50, 50] })), layout({ name: "n".repeat(61) }),
                    layout({ name: "-a" }), layout({ name: " a" }), layout({ widths: many(21, () => 5) }),
                    layout({ widths: [96, 4] }), layout({ widths: [33.3, 33.3, 33.4] }),
                    layout({ widths: [50, 49] })] },
            { tag: "stripUses", numbers: "9 1 9", taken: [many(9, at => ({ name: String(at + 1), layout: "a" }))],
                refused: [[{ name: "0", layout: "a" }], [{ name: "10", layout: "a" }]] },
            { tag: "collections", numbers: "64", taken: [many(64, at => ({ name: "n" + at, programs: ["a"] }))],
                refused: [many(65, at => ({ name: "n" + at, programs: ["a"] })),
                    [{ name: "a", programs: ["b", "b"] }]] },
            { tag: "programCategories", numbers: "500",
                taken: [many(500, at => ({ name: "n" + at, category: "games" }))],
                refused: [many(501, at => ({ name: "n" + at, category: "games" }))] },
            { tag: "windowSizes", numbers: "6 1000 700", taken: [], refused: [] },
            { tag: "wallpaper", numbers: "4000", taken: ["/" + font(4000), ""], refused: ["/", "/" + font(4001)] },
            { tag: "layouts", numbers: "4", taken: ["us,se,de(nodeadkeys),no", ""], refused: ["us,se,de,no,fi"] }
        ]);
    }

    function test_sentences(data) {
        compare((Look.right(data.tag).match(/-?[0-9]+/g) ?? []).join(" "), data.numbers);
        for (const value of data.taken)
            compare(after("set", data.tag, typed(value)).values[data.tag] !== undefined, true);
        for (const value of data.refused)
            verify(ask("set", data.tag, typed(value)).failed, typed(value).slice(0, 100));
    }

    function test_every_sentence_with_numbers_is_tried() {
        const tried = test_sentences_data().map(row => row.tag);
        for (const name of Look.names().filter(one => Look.ruleOf(one).says))
            verify(tried.includes(name) || !/[0-9]/.test(Look.ruleOf(name).says), name);
    }

    function test_unset() {
        compare(after("unset", "fontSize", "", '{"fontSize": 18, "gap": 3}').file, { gap: 3 });
        compare(after("unset", "barParts", "", '{"barParts": [{"name": "clock", "zone": "left"}]}').file, {});
        compare(after("unset", "sizeFramed", "", '{"sizeFramed": true}').file, {}, "what a window keeps too");
        // Older settings must not speak again.
        compare(after("unset", "firstMenu", "", '{"deskWord": true}').values.firstMenu, "logo");
        compare(after("unset", "depth", "", '{"shadow": 5, "dimOthers": 30}').values.depth, []);
    }

    function test_what_a_window_keeps_is_not_set() {
        for (const name of ["windowSizes", "sizeFramed"]) {
            const found = ask("set", name, typed(usual[name]));
            verify(found.failed && found.changes === null);
            verify(found.errors[0].includes('is kept by the box that "mgem size" opens'), found.errors[0]);
        }
    }

    function test_unknown_names() {
        const said = name => ask("get", name).errors[0];
        verify(said("fontsiz").includes("Near it: fontSize"), said("fontsiz"));
        verify(said("wallpapers").includes("Near it: wallpaper"), said("wallpapers"));
        verify(said("volume").includes("in the Control Panel, under Sound"), said("volume"));
        verify(said("screens").includes("under Displays"), said("screens"));
        verify(said("wifi").includes("by mgem-network"), said("wifi"));
        for (const name of ["constructor", "__proto__", "toString", "hasOwnProperty", ""]) {
            for (const command of ["get", "set", "unset"]) {
                const found = ask(command, name, "1");
                verify(found.failed && found.changes === null, command + " " + name);
                verify(found.errors[0].startsWith("there is no setting"), found.errors[0]);
            }
        }
    }

    function test_listing() {
        const found = ask("settings", "", "", '{"fontSize": 16}');
        compare(found.out.length, Look.names().length);
        compare(found.out.filter(line => line.startsWith("*")), ["* fontSize            16"]);
        verify(found.out.includes('  wallpaper           ""'));
        verify(found.out.includes('  sizeFramed          false  (kept by the box that "mgem size" opens)'));
        const json = JSON.parse(ask("settings", "", "", '{"fontSize": 16}', "json").out[0]);
        compare(json.fontSize, { value: 16, usual: 14, changed: true });
        compare(Object.keys(json), Look.names());
    }

    function test_get() {
        compare(ask("get", "theme").out, ["green"]);
        compare(ask("get", "theme", "", "{}", "json").out, ['"green"']);
        compare(ask("get", "barParts").out, ["[]"]);
        compare(ask("get", "dark", "", "{}", "values").out, ["true", "false"]);
        compare(ask("get", "fontSize", "", "{}", "values").out, []);
    }

    function test_mistakes_in_the_file_are_told() {
        const wrong = ask("get", "fontSize", "", '{"fontSize": 99, "gap": -1}');
        compare(wrong.out, ["20"]);
        compare(wrong.errors, ['"fontSize" cannot be 99, so it is 20']);
        verify(!wrong.failed);
        compare(ask("settings", "", "", '{"fontSize": 99, "gap": -1}').errors.length, 2);
        compare(ask("get", "gap", "", "{ no").errors, ["settings.json is not valid JSON and is not used"]);
        compare(ask("get", "gap", "", "  \n").errors, [], "an empty file is not one");
    }

    function test_no_control_signs_are_printed() {
        // Also what takes no room, so that two names do not look alike: a soft hyphen, a space of no width, a word
        // joiner, a byte order mark and a sign of the tags.
        const all = "a\u001b[2J\u0007\u009b\u007f\u202e\n\u00ad\u200b\u2060\ufeff\udb40\udc41b";
        const clean = "a\\u001b[2J\\u0007\\u009b\\u007f\\u202e\\u000a\\u00ad\\u200b\\u2060\\ufeff\\udb40\\udc41b";
        compare(ask("get", "font", "", JSON.stringify({ font: all.replace("\n", "") })).out.length, 1);
        compare(ask("set", all, "1").errors[0].includes(clean), true, ask("set", all, "1").errors[0]);
        const file = JSON.stringify({ pointers: [{ name: all }], font: all });
        const answers = [ask("settings", "", "", file), ask("get", "pointers", "", file), ask("get", "font", "", file),
            ask("settings", "", "", file, "json"), ask("set", "dark", all), ask("set", all, "1"), ask("get", all)];
        for (const found of answers)
            for (const line of found.out.concat(found.errors))
                verify(!/[\u0000-\u001f\u007f-\u009f\u00ad\u200b\u202e\u2060\ufeff\udb40]/.test(line),
                    JSON.stringify(line));
        const name = JSON.parse(ask("get", "pointers", "", file).out[0])[0].name;
        compare(name, all, "JSON says the same with them written out");
    }
}
