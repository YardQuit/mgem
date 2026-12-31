// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Hyprland
import Mgem.Settings

TestCase {
    name: "Depth"

    readonly property var light: ({ shadow: 22, others: 8, behind: 25, gap: 0 })
    readonly property var dark: ({ shadow: 22, others: 14, behind: 40, gap: 0 })

    function read(settings: var): var {
        return Look.settings(JSON.stringify(settings));
    }

    // The values for all modes that a settings file gives, in light and in dark.
    function both(settings: var): var {
        const list = read(settings).values.depth;
        return [Depth.valuesIn(list, false, ""), Depth.valuesIn(list, true, "")];
    }

    function test_the_usual() {
        compare(both({}), [light, dark]);
        compare(Depth.valuesIn([], true, "strip"), dark, "a mode has those for all");
        compare(read({}).problems, []);
    }

    function test_older_settings_count_for_both() {
        compare(both({ dimOthers: 30 }), [Object.assign({}, light, { others: 30 }), Object.assign({}, dark, { others: 30 })]);
        compare(both({ dimOthers: 0 }).map(one => one.others), [0, 0], "off was chosen as well");
        compare(both({ shadow: 40 }).map(one => [one.shadow, one.others]), [[40, 8], [40, 14]]);
        compare(read({ shadow: 40, dimOthers: 5 }).problems, []);
        compare(both({ shadow: 40, depth: [] }), [light, dark], "what is set now goes before them");
        const once = Look.changed('{"shadow": 40}', { depth: Depth.changed(read({ shadow: 40 }).values.depth, true, "", { gap: 4 }) });
        compare(both(JSON.parse(once)).map(one => [one.shadow, one.gap]), [[40, 0], [40, 4]], "and is kept with the first change");
        const wrong = read({ shadow: "x", dimOthers: 90 });
        compare(wrong.problems, ['"shadow" cannot be "x", so it is left out', '"dimOthers" cannot be 90, so it is 60']);
        compare(Depth.valuesIn(wrong.values.depth, false, ""), Object.assign({}, light, { others: 60 }));
    }

    function test_a_mode_of_its_own() {
        let list = Depth.changed([], true, "strip", { gap: 4 });
        compare(list, [{ name: "dark-strip", gap: 4 }]);
        verify(Depth.isOwn(list, true, "strip", "gap"));
        verify(!Depth.isOwn(list, true, "strip", "shadow"));
        verify(!Depth.isOwn(list, false, "strip", "gap"));
        list = Depth.changed(list, true, "", { gap: 2, others: 20 });
        compare(Depth.valuesIn(list, true, "strip"), { shadow: 22, others: 20, behind: 40, gap: 4 }, "value by value");
        compare(Depth.valuesIn(list, true, "grid").gap, 2);
        compare(Depth.valuesIn(list, false, "strip"), light);
        const text = Look.changed("{}", { depth: list });
        const back = Depth.changed(Look.settings(text).values.depth, true, "strip", { gap: undefined });
        const after = Look.settings(Look.changed(text, { depth: back }));
        compare(Depth.valuesIn(after.values.depth, true, "strip").gap, 2, "it goes back to that for all, also in the file");
        compare(after.values.depth.length, 1);
        compare(after.problems, []);
        // One of two values is taken out of an entry that stays.
        const two = Look.changed("{}", { depth: Depth.changed([], true, "grid", { gap: 4, others: 0 }) });
        const one = Look.changed(two, { depth: Depth.changed(Look.settings(two).values.depth, true, "grid", { gap: undefined }) });
        compare(JSON.parse(one).depth, [{ name: "dark-grid", others: 0 }]);
    }

    function test_what_is_damaged_is_left_out_by_itself() {
        const found = read({ depth: [{ name: "dark", shadow: "x", others: 30, gap: 99 }, { name: "dark-tabs", gap: 3 }, 7,
            { name: "light-grid", behind: 10.4 }, { name: "dark", others: 1 }] });
        compare(Depth.valuesIn(found.values.depth, true, ""), { shadow: 22, others: 30, behind: 40, gap: 8 });
        compare(Depth.valuesIn(found.values.depth, false, "grid"), Object.assign({}, light, { behind: 10 }));
        compare(found.problems.length, 6);
        compare(both({ depth: "x" }), [light, dark]);
    }

    function test_what_hyprland_is_told() {
        const told = (settings, isDark) => {
            const values = read(Object.assign({ dark: isDark }, settings)).values;
            return Config.look(values, Look.theme("{}", isDark).values, Keyboard.computer("", "")).match(/ depth = .*/)[0];
        };
        const settings = { depth: [{ name: "dark-strip", gap: 4 }, { name: "light", others: 0 }] };
        compare(told(settings, true),
            " depth = { all = { 22, 14, 40, 0 }, desktop = { 22, 14, 40, 0 }, strip = { 22, 14, 40, 4 }, grid = { 22, 14, 40, 0 } },");
        compare(told(settings, false),
            " depth = { all = { 22, 0, 25, 0 }, desktop = { 22, 0, 25, 0 }, strip = { 22, 0, 25, 0 }, grid = { 22, 0, 25, 0 } },");
    }
}
