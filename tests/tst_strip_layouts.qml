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
        put(StripLayouts.added(values, "Code", [40, 25, 35]));
        put(StripLayouts.added(values, "Halves", [50, 50]));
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
        put(StripLayouts.added(values, "Code", [40, 25, 35], ["a", "", "c"]));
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
        return StripRules.seen(text, workspace, asking)?.widths ?? null;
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
