// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Hyprland
import Mgem.Settings

TestCase {
    name: "StripLayouts"

    function settings(text) {
        return Look.settings(text);
    }

    function sum(widths) {
        return widths.reduce((all, one) => all + one, 0);
    }

    function test_widths_are_shared_data() {
        return [
            { tag: "as they are", parts: [40, 25, 35], widths: [40, 25, 35] },
            { tag: "a third each", parts: [1, 1, 1], widths: [34, 33, 33] },
            { tag: "too much together", parts: [70, 30, 30], widths: [54, 23, 23] },
            { tag: "too little", parts: [20, 20], widths: [50, 50] },
            { tag: "one", parts: [7], widths: [100] },
            { tag: "one that is too narrow", parts: [98, 1, 1], widths: [90, 5, 5] },
            { tag: "one that becomes too narrow by another", parts: [89, 6, 5.2, 1], widths: [84, 6, 5, 5] }
        ];
    }

    function test_widths_are_shared(row) {
        compare(StripLayouts.shared(row.parts), row.widths);
    }

    function test_any_widths_fill_the_screen() {
        let seed = 7;
        const random = () => (seed = seed * 16807 % 2147483647) / 2147483647;
        for (let round = 0; round < 3000; round++) {
            const parts = Array.from({ length: 1 + Math.floor(random() * StripLayouts.places) },
                () => 0.01 + Math.pow(random(), 4) * 1000);
            const widths = StripLayouts.checked(parts);
            if (sum(widths) !== 100 || widths.some(one => one < StripLayouts.least || one !== Math.floor(one)))
                fail(JSON.stringify([parts, widths]));
            compare(StripLayouts.checked(widths), widths);
        }
    }

    function test_what_is_no_widths() {
        for (const given of [null, 40, "40", {}, [], [0, 100], [-20, 120], ["40", 60], [null], [[50], 50],
            [Infinity, 1], [1e300, 1],
                Array.from({ length: 21 }, () => 5)])
            compare(StripLayouts.checked(given), null, JSON.stringify(given));
    }

    function test_a_border_is_dragged() {
        compare(StripLayouts.dragged([40, 25, 35], 0, 5), [45, 20, 35]);
        compare(StripLayouts.dragged([40, 25, 35], 1, -5), [40, 20, 40]);
        compare(StripLayouts.dragged([40, 25, 35], 0, 90), [60, 5, 35], "it stops at the next border");
        compare(StripLayouts.dragged([40, 25, 35], 0, -90), [5, 60, 35]);
    }

    function test_a_width_is_typed() {
        compare(StripLayouts.resized([40, 25, 35], 0, 50), [50, 15, 35]);
        compare(StripLayouts.resized([40, 25, 35], 0, 30), [30, 35, 35]);
        compare(StripLayouts.resized([40, 25, 35], 0, 70), [70, 5, 25], "the one beyond gives the rest");
        compare(StripLayouts.resized([40, 25, 35], 0, 300), [90, 5, 5]);
        compare(StripLayouts.resized([40, 25, 35], 1, 60), [35, 60, 5], "then those before it");
        compare(StripLayouts.resized([40, 25, 35], 2, 30), [40, 30, 30], "the last one takes from the one before");
        compare(StripLayouts.resized([40, 25, 35], 2, 0), [40, 55, 5]);
        compare(StripLayouts.resized([100], 0, 50), [100]);
    }

    function test_places_come_and_go() {
        compare(StripLayouts.widened([100]), [50, 50]);
        compare(StripLayouts.widened([50, 50]), [34, 33, 33]);
        compare(StripLayouts.narrowed([50, 25, 25]), [67, 33]);
        compare(StripLayouts.narrowed([40, 60]), [100]);
        let widths = [100];
        while (widths.length < StripLayouts.places)
            widths = StripLayouts.widened(widths);
        compare(widths, StripLayouts.equal(20));
        compare(sum(widths), 100);
    }

    function test_names() {
        for (const name of ["Code", "a", "It's 40/25/35", "Räksmörgås \"två\"", "x".repeat(60), "\ud83d\ude80",
            "\u6587\u5b57"])
            verify(StripLayouts.isName(name), name);
        for (const name of ["", " ", " a", "a ", "-a", "a\nb", "a\u0007", "x".repeat(61),
            "\u200b", "\u200b\u200d\u2060", "\u00a0", "\u3164", "\u2800\u2800", "\ufeff", "\u202e"])
            verify(!StripLayouts.isName(name), JSON.stringify(name));
    }

    function test_settings_are_read() {
        const found = settings('{"stripLayouts": [{"name": "Code", "widths": [40, 25, 35]}], '
            + '"stripUses": [{"name": "2", "layout": "Code"}]}');
        compare(found.problems, []);
        compare(StripLayouts.usedOn(found.values, "2").widths, [40, 25, 35]);
        compare(StripLayouts.usedOn(found.values, "3"), null);
    }

    function test_odd_settings() {
        const found = settings(JSON.stringify({
            stripLayouts: [{ name: "Wide", widths: [70, 30, 30] }, { name: "Odd", widths: "none" },
                { name: "Wide", widths: [100] }, { name: "-x", widths: [100] }, { widths: [100] }, 7, { name: "Without" }],
            stripUses: [{ name: "2", layout: "Gone" }, { name: "12", layout: "Wide" }, { name: "3", layout: "Wide" }]
        }));
        compare(found.values.stripLayouts, [{ name: "Wide", widths: [54, 23, 23] }, { name: "Odd", widths: [50, 50] },
            { name: "Without", widths: [50, 50] }]);
        compare(StripLayouts.usedOn(found.values, "2"), null);
        verify(found.problems.length >= 5);
        const lua = Config.look(found.values, Look.theme("{}", false).values, Keyboard.computer("", ""));
        verify(lua.includes('strip_layouts = { ["3"] = { 54, 23, 23 } },'), lua);
        const named = settings('{"stripLayouts": [{"name": "One", "widths": [100], "programs": 7}]}');
        compare(named.values.stripLayouts, [{ name: "One", widths: [100] }]);
        compare(named.problems, ['In "stripLayouts", "programs" cannot be 7, so it is left out']);
        compare(settings('{"stripLayouts": {"name": "One", "widths": [1]}}').values.stripLayouts,
            [{ name: "One", widths: [100] }]);
        const many = Array.from({ length: 60 }, (_, place) => ({ name: "L" + place, widths: [100] }));
        compare(settings(JSON.stringify({ stripLayouts: many })).values.stripLayouts.length, StripLayouts.most);
    }

    function test_layouts_change() {
        let values = settings("{}").values;
        const put = changes => values = settings(Look.changed(JSON.stringify(values), changes)).values;
        put(StripLayouts.added(values, "Code", { widths: [40, 25, 35] }));
        put(StripLayouts.added(values, "Halves", { widths: [50, 50] }));
        put(StripLayouts.using(values, "2", "Code"));
        put(StripLayouts.using(values, "4", "Code"));
        compare(StripLayouts.workspacesOf(values, "Code"), ["2", "4"]);
        put(StripLayouts.using(values, "4", "Halves"));
        put(StripLayouts.stored(values, "Code", { widths: [30, 30, 40] }));
        put(StripLayouts.renamed(values, "Code", "Programs"));
        compare(StripLayouts.usedOn(values, "2"), { name: "Programs", widths: [30, 30, 40] });
        compare(StripLayouts.freeName(values, "Halves", 2), "Halves 2");
        compare(StripLayouts.freeName({ stripLayouts: [{ name: "Halves 2" }] }, "Halves 2", 2), "Halves 3");
        put(StripLayouts.using(values, "4", ""));
        compare(StripLayouts.usedOn(values, "4"), null);
        put(StripLayouts.removed(values, "Programs"));
        compare(values.stripLayouts.map(one => one.name), ["Halves"]);
        compare(values.stripUses, []);
    }

    function test_a_layout_is_stored_as_it_was_changed() {
        const two = { name: "Two", widths: [30, 70] };
        const values = settings(JSON.stringify({ stripLayouts: [{ name: "One", widths: [50, 50] }, two] })).values;
        const one = StripLayouts.named(values, "One");
        const changed = StripLayouts.given(StripLayouts.edited(one, [60, 40]), 1, "b");
        compare(one, { name: "One", widths: [50, 50] }, "what it was given stays");
        compare(StripLayouts.stored(values, "One", changed).stripLayouts,
            [{ name: "One", widths: [60, 40], programs: ["", "b"] }, two]);
        compare(StripLayouts.stored(values, "Three", changed).stripLayouts.map(one => one.name), ["One", "Two", "Three"],
            "one that is gone comes back");
    }

    function test_layouts_are_alike() {
        const one = { name: "One", widths: [50, 50] };
        verify(StripLayouts.alike(one, { name: "Two", widths: [50, 50], programs: [] }), "none is no program");
        verify(!StripLayouts.alike(one, { name: "One", widths: [50, 50], programs: ["", "b"] }));
        verify(!StripLayouts.alike(one, { name: "One", widths: [40, 60] }));
        verify(!StripLayouts.alike(one, { name: "One", widths: [100] }));
    }

    function test_programs_are_read() {
        const read = programs => settings(JSON.stringify({ stripLayouts: [{ name: "One", widths: [50, 50], programs }] }));
        const layout = programs => read(programs).values.stripLayouts[0];
        compare(layout(["org.kde.kate", ""]), { name: "One", widths: [50, 50], programs: ["org.kde.kate", ""] });
        compare(StripLayouts.programsOf(layout(["a"])), ["a", ""]);
        compare(StripLayouts.programsOf(layout(["a", "b", "c"])), ["a", "b"], "more than there are places");
        verify(!StripLayouts.starts(layout(["", ""])));
        for (const odd of ["a/b", "../a", "a\nb", "\u0000", "x".repeat(201), 7, null, ["a"], {}]) {
            compare(StripLayouts.programsOf(layout([odd, "b"])), ["", "b"], JSON.stringify(odd));
            verify(read([odd, "b"]).problems.length > 0, JSON.stringify(odd));
        }
        for (const odd of ["a", 7, null, {}])
            compare(layout(odd), { name: "One", widths: [50, 50] }, JSON.stringify(odd));
        const old = settings('{"stripLayouts": [{"name": "One", "widths": [50, 50]}]}');
        compare(old.values.stripLayouts, [{ name: "One", widths: [50, 50] }]);
        compare(old.problems, []);
    }

    function test_programs_go_with_their_places() {
        let values = settings("{}").values;
        const put = changes => values = settings(Look.changed(JSON.stringify(values), changes)).values;
        const code = () => StripLayouts.named(values, "Code");
        const store = layout => put(StripLayouts.stored(values, "Code", layout));
        const programs = () => StripLayouts.programsOf(code());
        put(StripLayouts.added(values, "Code", { widths: [40, 25, 35], programs: ["a", "", "c"] }));
        store(StripLayouts.given(code(), 1, "b"));
        compare(programs(), ["a", "b", "c"]);
        store(StripLayouts.edited(code(), [30, 30, 40]));
        compare(programs(), ["a", "b", "c"], "other widths keep them");
        store(StripLayouts.moved(code(), 2, -2));
        compare(StripLayouts.named(values, "Code"), { name: "Code", widths: [40, 30, 30], programs: ["c", "a", "b"] });
        put(StripLayouts.renamed(values, "Code", "Other"));
        put(StripLayouts.renamed(values, "Other", "Code"));
        compare(programs(), ["c", "a", "b"], "so does another name");
        store(StripLayouts.moved(code(), 1, 0));
        compare(StripLayouts.named(values, "Code"), { name: "Code", widths: [57, 43], programs: ["c", "b"] });
        for (const place of [1, 2]) {
            store(StripLayouts.moved(code(), place, 3));
            compare(StripLayouts.named(values, "Code").widths, [57, 43], "one that is gone, or the last, goes no further");
        }
        store(StripLayouts.edited(code(), [100]));
        store(StripLayouts.moved(code(), 0, 0));
        compare(StripLayouts.named(values, "Code").widths, [100], "the only one stays");
        store(StripLayouts.edited(code(), [50, 50]));
        compare(programs(), ["c", ""], "a place that went took its program along");
        store(StripLayouts.given(code(), 0, ""));
        verify(!StripLayouts.starts(StripLayouts.named(values, "Code")), "the last one goes from the file too");
    }

    function test_no_code_gets_into_the_lua_for_programs() {
        const lua = Config.filled("2", { name: 'a"]] os.exit() --', widths: [60, 40] },
            [null, { key: "k-1", classes: ['x" .. os.exit() .. "'] }]);
        verify(!lua.includes("os.exit() --"), "the name of the layout is not told: " + lua);
        verify(lua.includes('programs = { [2] = { key = "k-1", classes = { "x\\" .. os.exit() .. \\"" } } }'), lua);
    }

    function test_the_command_takes_any_name() {
        compare(StripLayouts.command("Code"), "mgem layout 'Code'");
        compare(StripLayouts.command("It's $(x)"), "mgem layout 'It'\\''s $(x)'");
        verify(ShortcutRules.isCommand(StripLayouts.command("'".repeat(60))));
    }

    // Windows on a screen of 1280, each with its gap of 10 around it and a line of 1.
    function told(edges, more) {
        const clients = edges.slice(1).map((edge, place) => ({
            pid: 100 + place, at: [edges[place] + 6, 38], size: [edge - edges[place] - 12, 670], monitor: 0, floating: false,
                workspace: { name: "2" }
        }));
        const monitor = Object.assign({ id: 0, x: 0, y: 0, width: 1280, height: 720, scale: 1, transform: 0,
            reserved: [0, 28, 0, 0] }, more);
        return JSON.stringify([[monitor], clients.concat({ at: [100, 100], size: [300, 300], monitor: 0,
            floating: true, workspace: { name: "2" } })]);
    }

    function widthsSeen(text, workspace, asking) {
        return StripRules.seen(text, workspace, asking)?.layout.widths ?? null;
    }

    function test_the_windows_are_told_with_the_widths() {
        const clients = JSON.parse(told([5, 513, 830, 1275]));
        clients[1].forEach((one, place) => one.class = "p" + place);
        compare(StripRules.seen(JSON.stringify(clients), "2").classes, ["p0", "p1", "p2"]);
        compare(StripRules.seen(JSON.stringify(clients), "2", 101).classes, ["p0", "p2"]);
        // A stack: the one that is seen is told, wherever it is in the list.
        clients[1][1].visible = false;
        clients[1].push(Object.assign({}, clients[1][1], { pid: 200, class: "front", visible: true }));
        compare(StripRules.seen(JSON.stringify(clients), "2").classes, ["p0", "front", "p2"]);
    }

    // A strip of three places on a screen of 1280 x 720: one window, two, and one.
    function toldRows(heights, more) {
        const list = JSON.parse(told([5, 513, 830, 1275], more));
        const middle = list[1].splice(1, 1)[0];
        let top = 38;
        heights.forEach((height, row) => {
            list[1].push(Object.assign({}, middle, { pid: 300 + row, class: "r" + row, at: [middle.at[0], top],
                size: [middle.size[0], height] }));
            top += height + 34;
        });
        return JSON.stringify(list);
    }

    function test_windows_above_each_other_are_read() {
        const found = StripRules.seen(toldRows([378, 258]), "2");
        compare(found.layout, { widths: [40, 25, 35], below: [[], [{ height: 41 }], []] });
        compare(found.classes, ["", "r0", "r1", ""]);
        const without = StripRules.seen(toldRows([300, 200, 100]), "2", 301);
        compare(without.layout.below[1].length, 1, "the window that asks is left out");
        compare(without.classes, ["", "r0", "r2", ""]);
        const eight = StripRules.seen(toldRows(Array(8).fill(50)), "2");
        compare(eight.layout.below[1].length, 5, "no more than a place has room for");
        compare(eight.classes.length, 8, "and a class for each of those");
        // A stack below another window: the one that is seen is told.
        const stack = JSON.parse(toldRows([378, 258])), last = stack[1][stack[1].length - 1];
        stack[1].push(Object.assign({}, last, { class: "front", visible: true }));
        last.visible = false;
        compare(StripRules.seen(JSON.stringify(stack), "2").classes, ["", "r0", "front", ""]);
    }

    readonly property var split: ({ name: "Code", widths: [40, 25, 35], programs: ["a", "b", ""],
        below: [[], [{ height: 40, program: "c" }], []] })

    function test_splits_are_read_data() {
        const two = (...heights) => heights.map(height => ({ height: height }));
        return [
            { tag: "as they are", given: [[], [{ height: 40, program: "a" }]],
                below: [[], [{ height: 40, program: "a" }]] },
            { tag: "no program", given: [[{ height: 50, program: "a b/c\n" }]], below: [two(50)] },
            { tag: "too low", given: [two(3)], below: [two(15)] },
            { tag: "too high", given: [two(97)], below: [two(85)] },
            { tag: "more than all", given: [two(80, 80)], below: [two(42, 43)] },
            { tag: "what is no window", given: [[null, 7, {}, { height: "4" }, { height: 30 }], 5, "x"],
                below: [two(30), [], []] }
        ];
    }

    function test_splits_are_read(row) {
        const layout = { widths: [40, 25, 35] }, below = StripLayouts.checkedBelow(row.given, layout);
        if (row.tag === "more than all")
            verify(below[0].every(one => one.height >= 15) && 100 - below[0][0].height - below[0][1].height >= 15);
        else
            compare(below, row.below);
        compare(StripLayouts.checkedBelow(below, layout), below, "what is read stays");
    }

    function test_no_more_windows_than_places() {
        const read = (count, below) => settings(JSON.stringify({ stripLayouts: [{ name: "A",
            widths: StripLayouts.equal(count), below: below }] })).values.stripLayouts[0];
        compare(StripLayouts.windowsOf(read(20, [[{ height: 40 }]])).length, StripLayouts.places,
            "also with fewer lists than places");
        compare(StripLayouts.windowsOf(read(19, [[{ height: 40 }, { height: 30 }]])).length, StripLayouts.places);
        const layout = read(10, Array(10).fill(Array(9).fill({ height: 10 })));
        compare(layout.below.map(one => one.length), [5, 5, 0, 0, 0, 0, 0, 0, 0, 0]);
        compare(StripLayouts.windowsOf(layout).length, StripLayouts.places);
        verify(StripLayouts.windowsOf(layout).every(one => one.height >= StripLayouts.leastHeight));
        compare(StripLayouts.checkedBelow({}, layout), null);
    }

    function test_windows_of_a_layout() {
        compare(StripLayouts.windowsOf(split).map(one => [one.name, one.place, one.row, one.height, one.program]),
            [["1", 0, 0, 100, "a"], ["2a", 1, 0, 60, "b"], ["2b", 1, 1, 40, "c"], ["3", 2, 0, 100, ""]]);
        compare(StripLayouts.programsOf(split), ["a", "b", "c", ""]);
        compare(StripLayouts.heightsOf(split), [{ place: 1, heights: [60, 40] }]);
        verify(StripLayouts.starts({ name: "A", widths: [100], below: [[{ height: 50, program: "a" }]] }));
        compare(StripLayouts.described(split), "40/25:60+40/35%");
        compare([[0, 1], [1, 0], [1, 1], [1, 9], [9, 9], [-1, -1]].map(at => StripLayouts.windowAt(split, ...at)),
            [0, 1, 2, 2, 3, 0]);
    }

    function test_splits_change() {
        const half = StripLayouts.split(split, 0);
        compare(half.below, [[{ height: 50 }], [{ height: 40, program: "c" }], []]);
        compare(half.programs, ["a", "b", ""], "the upper one keeps the program");
        verify(StripLayouts.splits(split, 2));
        verify(!StripLayouts.splits(StripLayouts.raised(split, 2, 29), 2), "halves of less than 15 are none");
        verify(!StripLayouts.splits({ name: "A", widths: StripLayouts.equal(20) }, 0), "20 windows are the most");

        verify(StripLayouts.joins(split, 1) && StripLayouts.joins(split, 2) && !StripLayouts.joins(split, 0));
        for (const [window, program] of [[1, "b"], [2, "c"]]) {
            const joined = StripLayouts.joined(split, window);
            compare(joined.below, [], "an empty list, as one that is left out stays in the file");
            compare(joined.programs, ["a", program, ""], "the chosen one keeps its program");
        }
        compare(StripLayouts.lowered(split, 1, 5).below[1][0].height, 35);
        compare(StripLayouts.lowered(split, 1, 90).below[1][0].height, 15);
        compare(StripLayouts.raised(split, 1, 70).below[1][0].height, 30);
        compare(StripLayouts.highest(split, 1), 85);
        compare(StripLayouts.given(split, 2, "d").below[1], [{ height: 40, program: "d" }]);
        compare(StripLayouts.given(split, 2, "").below[1], [{ height: 40 }]);
        compare(StripLayouts.moved(split, 1, -1).below, [[{ height: 40, program: "c" }], [], []]);
        compare(StripLayouts.moved(split, 1, 0).below, [], "they go with their place");
        compare(StripLayouts.edited(split, [40, 60]).below, split.below.slice(0, 2));
        compare(split.below[1][0].height, 40, "what was given stays as it was");
    }

    function test_splits_are_saved() {
        const values = { stripLayouts: [{ name: "One", widths: [50, 50] }, split], stripUses: [] };
        verify(!("below" in StripLayouts.stored(values, "One", { name: "One", widths: [30, 70] }).stripLayouts[0]),
            "a layout without splits is saved as before");
        compare(StripLayouts.stored(values, "Code", StripLayouts.joined(split, 1)).stripLayouts[1].below, []);
        compare(StripLayouts.added(values, "Two", split).stripLayouts[2].below, split.below);
        compare(StripLayouts.renamed(values, "Code", "Three").stripLayouts[1].below, split.below);
        verify(!StripLayouts.alike(split, StripLayouts.lowered(split, 1, 1)));
        verify(StripLayouts.alike(StripLayouts.joined(StripLayouts.split(split, 0), 0), split));
    }

    // 1, which is a stack with b in front, 2a, 2b, which is one without programs, and 3.
    readonly property var stacked: ({ name: "Code", widths: [40, 25, 35], programs: ["b", "d", ""],
        below: [[], [{ height: 40 }], []],
        stacks: [{ place: 1, row: 1, before: ["a"], after: ["c"] }, { place: 2, row: 2 }] })

    function stacksOf(layout) {
        return StripLayouts.windowsOf(layout).map(one => one.stack && one.stack.programs.join("") + one.stack.front);
    }

    function read(layout) {
        return settings(JSON.stringify({ stripLayouts: [layout] }));
    }

    function test_stacks_are_read() {
        const found = read(stacked);
        compare(found.problems, []);
        compare(found.values.stripLayouts, [stacked], "what is read stays");
        compare(stacksOf(stacked), ["abc1", null, "0", null]);
        compare(StripLayouts.programsOf(stacked), ["b", "d", "", ""], "the one in front stands for a stack");
        verify(StripLayouts.stacks(stacked) && !StripLayouts.stacks(split));
        compare(StripLayouts.roomIn(stacked), 14);
        verify(!StripLayouts.starts({ name: "A", widths: [100], stacks: [{ place: 1, row: 1 }] }));
    }

    function test_odd_stacks_data() {
        return [
            { tag: "no list", given: 7, stacks: ["b", "d"] },
            { tag: "no stacks", given: [null, 4, "x", {}, [], { place: "1", row: 1 }, { place: 1 }],
                stacks: ["b", "d"] },
            { tag: "no such window", given: [{ place: 3, row: 1 }, { place: 0, row: 1 }, { place: 1, row: 2 },
                { place: 1.5, row: 1 }], stacks: ["b", "d"] },
            { tag: "two for one window",
                given: [{ place: 1, row: 1, after: ["c"] }, { place: 1, row: 1, after: ["x"] }], stacks: ["bc0", "d"] },
            { tag: "what is no program", given: [{ place: 1, row: 1, before: ["a/b", "", 4, "a"], after: "c" },
                { place: 2, row: 1, before: null, after: { a: 1 } }], stacks: ["ab1", "d0"] }
        ];
    }

    function test_odd_stacks(row) {
        const found = read({ name: "A", widths: [50, 50], programs: ["b", "d"], stacks: row.given });
        const layout = found.values.stripLayouts[0];
        compare(StripLayouts.windowsOf(layout).map((one, at) => stacksOf(layout)[at] ?? one.program), row.stacks);
        compare(found.problems.length, 1, "the mistake is told");
        compare(read(layout).problems, [], "what is read is right");
    }

    function test_a_stack_without_the_one_in_front() {
        const front = (before, after) => stacksOf({ name: "A", widths: [100], stacks: [{ place: 1, row: 1,
            before: before, after: after }] })[0];
        compare(front(["a", "b"], ["c"]), "abc2");
        compare(front(["a", "b"], []), "ab1", "the nearest is in front");
        compare(front([], ["c"]), "c0");
        compare(front([], []), "0");
    }

    function test_no_more_programs_than_there_is_room_for() {
        const many = count => Array.from({ length: count }, (_, index) => "p" + index);
        const layout = read({ name: "A", widths: [50, 50], programs: ["f", "g"],
            stacks: [{ place: 1, row: 1, before: many(15), after: many(15) }, { place: 2, row: 1, after: many(3) }] })
            .values.stripLayouts[0];
        compare(StripLayouts.windowsOf(layout).map(one => one.stack.programs.length), [19, 1]);
        compare(StripLayouts.windowsOf(layout)[0].program, "f");
        compare(StripLayouts.roomIn(layout), 0);
        verify(!StripLayouts.splits(layout, 0), "nor a window more");
        const given = StripLayouts.given({ name: "A", widths: [50, 50] }, 0, { programs: many(30), front: 24 });
        const { programs, front } = StripLayouts.windowsOf(given)[0].stack;
        compare([programs.length, programs[front], StripLayouts.roomIn(given)], [19, "p24", 0]);
        const few = StripLayouts.given({ name: "A", widths: [50, 50] }, 0, { programs: many(30), front: 3 });
        compare(StripLayouts.windowsOf(few)[0].stack.programs, many(19));
        compare(read(few).problems, []);
    }

    function test_a_window_becomes_a_stack_and_back() {
        const plain = { name: "A", widths: [50, 50], programs: ["a", ""] };
        const stack = StripLayouts.given(plain, 0, { programs: ["a"], front: 0 });
        compare(stack, { name: "A", widths: [50, 50], programs: ["a", ""], stacks: [{ place: 1, row: 1 }] });
        verify(!StripLayouts.alike(plain, stack));
        const more = StripLayouts.given(stack, 0, { programs: ["x", "a", "y"], front: 2 });
        compare(more.programs, ["y", ""]);
        compare(more.stacks, [{ place: 1, row: 1, before: ["x", "a"] }]);
        verify(!StripLayouts.alike(more, StripLayouts.given(more, 0, { programs: ["x", "a", "y"], front: 1 })));
        const back = StripLayouts.given(more, 0, "a");
        compare(back.stacks, [], "an empty list, as one that is left out stays in the file");
        verify(StripLayouts.alike(back, plain));
        compare(StripLayouts.filled(plain, [{ programs: ["", "b", "c"], front: 0 }, "d"]).stacks,
            [{ place: 1, row: 1, after: ["c"] }], "an empty text is no program, and the nearest is in front");
    }

    function test_what_is_no_program_leaves_the_front_alone_data() {
        return [
            { tag: "first", programs: ["", "a", "b", "c"], front: 2, stack: ["a,b,c", 1] },
            { tag: "right before it", programs: ["a", "", "b", "c"], front: 2, stack: ["a,b,c", 1] },
            { tag: "two", programs: ["", "", "a", "b"], front: 2, stack: ["a,b", 0] },
            { tag: "after it", programs: ["a", "b", "", "c"], front: 1, stack: ["a,b,c", 1] }
        ];
    }

    function test_what_is_no_program_leaves_the_front_alone(row) {
        const content = { programs: row.programs, front: row.front };
        const filled = StripLayouts.filled({ name: "A", widths: [100] }, [content]);
        const stack = StripLayouts.windowsOf(filled)[0].stack;
        compare([stack.programs.join(","), stack.front], row.stack);
    }

    function test_stacks_go_with_their_windows() {
        compare(stacksOf(StripLayouts.split(stacked, 0)), ["abc1", null, null, "0", null], "the upper one keeps it");
        compare(stacksOf(StripLayouts.joined(stacked, 2)), ["abc1", "0", null], "the chosen one keeps what it has");
        compare(stacksOf(StripLayouts.joined(stacked, 1)), ["abc1", null, null]);
        compare(stacksOf(StripLayouts.moved(stacked, 0, 1)), [null, "0", "abc1", null]);
        compare(stacksOf(StripLayouts.moved(stacked, 0, 0)), [null, "0", null]);
        compare(stacksOf(StripLayouts.edited(stacked, [50, 50])), ["abc1", null, "0"]);
        compare(stacksOf(StripLayouts.raised(stacked, 2, 50)), ["abc1", null, "0", null]);
        const values = { stripLayouts: [stacked, split], stripUses: [] };
        compare(StripLayouts.renamed(values, "Code", "New").stripLayouts[0].stacks, stacked.stacks);
        compare(StripLayouts.added(values, "New", stacked).stripLayouts[2].stacks, stacked.stacks);
        verify(!("stacks" in StripLayouts.stored(values, "New", split).stripLayouts[2]),
            "a layout without stacks is saved as before");
    }

    function test_hyprland_is_told_of_the_programs_of_a_stack() {
        const program = key => ({ key: key, classes: [key + "c"] });
        const stacks = lua => lua.slice(lua.indexOf("stacks = ")).replace(/classes = \{[^}]*\} /g, "");
        const filled = programs => stacks(Config.filled("2", stacked, programs));
        compare(filled([{ programs: [program("a"), program("b"), null], front: 1 }, null,
                { programs: [], front: 0 }, null]),
            'stacks = { [1] = { front = 2, { key = "a", }, { key = "b", } }, [3] = {  } } })');
        compare(filled([{ programs: [null, program("b")], front: 1 }]),
            'stacks = { [1] = { front = 1, { key = "b", } } } })', "one that is not installed does not count");
        compare(filled([{ programs: [program("a"), null], front: 1 }]), 'stacks = { [1] = { { key = "a", } } } })',
            "nothing is said of a front that is not installed");
    }

    function test_stacks_on_the_screen() {
        const list = JSON.parse(told([5, 513, 830, 1275])), middle = list[1][1];
        list[1].forEach((one, place) => Object.assign(one, { address: "0x" + place, class: "p" + place, grouped: [] }));
        const grouped = ["0xa", "0x1", "0xb"];
        Object.assign(middle, { visible: false, grouped: grouped });
        for (const [address, visible] of [["0xb", true], ["0xa", false]])
            list[1].push(Object.assign({}, middle, { address: address, class: address, pid: 300, visible: visible }));
        const found = StripRules.seen(JSON.stringify(list), "2");
        compare(found.classes, ["p0", { programs: ["0xa", "p1", "0xb"], front: 2 }, "p2"]);
        compare(found.layout.stacks, [{ place: 2, row: 1 }]);
        compare(found.layout.widths, [40, 25, 35]);
        verify(!StripLayouts.starts(found.layout), "the classes are no programs yet");
        compare(StripRules.seen(JSON.stringify(list), "2", 101).classes[1], { programs: ["0xa", "0xb"], front: 1 },
            "the window that asks is left out");
        compare(StripRules.seen(JSON.stringify(list), "2", 300).classes[1], "p1", "and one alone is then no stack");
        list[1][0].grouped = ["0x0"];
        compare(StripRules.seen(JSON.stringify(list), "2").classes[0], { programs: ["p0"], front: 0 },
            "but one by itself is");
    }

    function test_the_look_tells_hyprland_the_heights() {
        const lua = Config.look(settings(JSON.stringify({ stripLayouts: [split],
            stripUses: [{ name: "2", layout: "Code" }] })).values, Look.theme("{}", false).values,
            Keyboard.computer("", ""));
        verify(lua.includes('strip_rows = { ["2"] = { [2] = { 60, 40 } } },'), lua);
        verify(Config.filled("2", split, [null, null, { key: "k", classes: ["c"] }, null])
            .includes("rows = { [2] = { 60, 40 } }"));
    }

    function test_widths_on_the_screen() {
        compare(widthsSeen(told([5, 513, 830, 1275]), "2"), [40, 25, 35]);
        compare(widthsSeen(told([5, 1275]), "2"), [100]);
        compare(widthsSeen(told([-630, 5, 640, 1275, 1910]), "2"), [50, 50],
            "what is not seen does not count");
        compare(widthsSeen(told([-300, 960, 2000]), "2"), [75, 25], "and one that is cut with what is seen");
        compare(widthsSeen(told([5, 1275]), "3"), null);
        compare(widthsSeen(told([5]), "2"), null, "a floating one alone");
        compare(widthsSeen("[", "2"), null);
        compare(widthsSeen(told([5, 365, 715], { transform: 1 }), "2"), [51, 49], "a turned screen");
        compare(widthsSeen(told([5, 429, 849], { width: 1280, scale: 1.5 }), "2"), [50, 50],
            "and a scaled one");
    }

    function test_the_window_that_asks_is_left_out() {
        compare(widthsSeen(told([5, 767, 1275, 1783]), "2", 101), [60, 40], "the next one takes its place");
        compare(widthsSeen(told([-757, 5, 513, 1275]), "2", 102), [60, 40], "at the end the strip goes back");
        compare(widthsSeen(told([5, 640, 1275]), "2", 101), [100], "one is left");
        compare(widthsSeen(told([5, 1275]), "2", 100), null, "none is");
    }

    function test_why_a_name_is_refused() {
        const values = { stripLayouts: [{ name: "Halves" }] };
        compare(StripLayouts.refusal(values, "Thirds"), "");
        verify(StripLayouts.refusal(values, "Halves").includes("Halves"));
        verify(StripLayouts.refusal(values, "-x") !== "");
    }
}
