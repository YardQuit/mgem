// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Settings

TestCase {
    name: "ProgramGroups"

    // The Categories of real .desktop files.
    function test_category_data() {
        return [
            { tag: "VS Code", named: "TextEditor;Development;IDE", category: "development" },
            { tag: "Tuatara", named: "Utility;Development;TextEditor;IDE", category: "development" },
            { tag: "Neovim", named: "Utility;TextEditor;Development;ConsoleOnly", category: "development" },
            { tag: "PDF", named: "Office;Viewer", category: "office" },
            { tag: "Evince", named: "GNOME;GTK;Office;Viewer;Graphics;2DGraphics;VectorGraphics", category: "office" },
            { tag: "LibreOffice Draw", named: "Office;FlowChart;Graphics;2DGraphics;VectorGraphics", category: "office" },
            { tag: "LibreOffice Math", named: "Office;Education;Science;Math", category: "office" },
            { tag: "btop", named: "System;Monitor;ConsoleOnly", category: "system" },
            { tag: "kitty", named: "System;TerminalEmulator", category: "system" },
            { tag: "WezTerm", named: "System;TerminalEmulator;Utility", category: "system" },
            { tag: "Disk Usage Analyzer", named: "GTK;GNOME;System;Filesystem;Utility", category: "system" },
            { tag: "Boxes", named: "GNOME;GTK;System;Development;Emulator", category: "system" },
            { tag: "Steam", named: "Network;FileTransfer;Game", category: "games" },
            { tag: "Chromium", named: "Network;WebBrowser", category: "internet" },
            { tag: "Connections", named: "GNOME;GTK;Utility;RemoteAccess;Network", category: "internet" },
            { tag: "printer settings", named: "System;Settings;HardwareSettings;Printing;GTK", category: "settings" },
            { tag: "camera controls", named: "Settings;AudioVideo;Video;Office;Utility;GNOME;GTK", category: "settings" },
            { tag: "mpv", named: "AudioVideo;Audio;Video;Player;TV", category: "media" },
            { tag: "audio alone", named: "Audio", category: "media" },
            { tag: "feh", named: "Graphics;2DGraphics;Viewer", category: "graphics" },
            { tag: "Text", named: "Utility;TextEditor", category: "utilities" },
            { tag: "a science program", named: "Education;Science;Math", category: "other" },
            { tag: "only its desktop", named: "COSMIC", category: "other" },
            { tag: "none", named: "", category: "other" },
            { tag: "names of an object", named: "constructor;toString;__proto__", category: "other" }
        ];
    }

    function test_category(row) {
        compare(ProgramGroups.category(row.named.split(";")), row.category);
    }

    function test_each_category_has_a_name() {
        for (const id of ProgramGroups.categories)
            verify(ProgramGroups.label(id) !== "", id);
        compare(ProgramGroups.label("nothing"), "");
    }

    function settings(text: string): var {
        return Look.settings(text).values;
    }

    function test_what_is_written_by_hand_is_checked() {
        const long = "a".repeat(59) + "\ud83d\ude00", found = Look.settings(JSON.stringify({ collections: [
            { name: "Work", programs: ["one", "one", 3, "", "new\nline", "x".repeat(256), "two"] },
            { name: "Work", programs: ["other"] }, { name: "  \u200b " }, { programs: ["nameless"] },
            { name: long, programs: "none" }, 7, null, { name: "<b>Bold</b>\n\u202e" }
        ], programCategories: [{ name: "one", category: "games" }, { name: "two", category: 4 }, { category: "games" }],
            programList: "yes" }));
        compare(found.values.collections, [{ name: "Work", programs: ["one", "two"] },
            { name: "a".repeat(59), programs: [] }, { name: "<b>Bold</b>\n\u202e", programs: [] }]);
        compare(found.values.programList, false);
        compare(found.values.programCategories, [{ name: "one", category: "games" }, { name: "two", category: "" }]);
        verify(found.problems.length > 0);
        compare(settings('{"collections": 5, "programCategories": "x"}').collections, []);
    }

    function test_there_is_a_most_of_each() {
        const many = count => Array.from({ length: count }, (_, i) => "program" + i);
        const found = settings(JSON.stringify({ collections: many(70).map(name => ({ name: name, programs: many(600) })) }));
        compare(found.collections.length, ProgramGroups.most);
        compare(found.collections[0].programs.length, ProgramGroups.mostPrograms);
        compare(ProgramGroups.added(found, "one more", []), null);
        compare(ProgramGroups.put(found, "program0", ["one more"]), null);
        verify(ProgramGroups.put(found, "program0", ["program1"]) !== null, "one that it has takes no place");
        compare(ProgramGroups.added(settings("{}"), "Full", many(501)), null);
    }

    readonly property var two: settings('{"collections": [{"name": "Work", "programs": ["a", "gone"]}, '
        + '{"name": "Games night", "programs": []}]}')

    function names(changes: var): string {
        return changes.collections.map(one => `${one.name}:${one.programs.join(",")}`).join(" ");
    }

    function test_collections_are_changed() {
        compare(names(ProgramGroups.added(two, "New", ["b", "b"])), "Work:a,gone Games night: New:b");
        compare(names(ProgramGroups.renamed(two, "Work", "Office")), "Office:a,gone Games night:");
        compare(names(ProgramGroups.removed(two, "Work")), "Games night:");
        compare(names(ProgramGroups.moved(two, "Games night", -1)), "Games night: Work:a,gone");
        compare(names(ProgramGroups.moved(two, "Work", 1)), "Games night: Work:a,gone");
        compare(names(ProgramGroups.moved(two, "Work", -1)), "Work:a,gone Games night:", "not beyond the first");
        compare(names(ProgramGroups.moved(two, "Games night", 1)), "Work:a,gone Games night:", "nor the last");
        compare(names(ProgramGroups.moved(two, "none", 1)), "Work:a,gone Games night:");
        compare(names(ProgramGroups.put(two, "Work", ["b", "a"])), "Work:a,gone,b Games night:");
        compare(names(ProgramGroups.taken(two, "Work", ["a"])), "Work:gone Games night:", "what is not installed stays");
        verify(ProgramGroups.holds(two, "Work", ["a"]));
        verify(!ProgramGroups.holds(two, "Work", ["a", "b"]));
        verify(!ProgramGroups.holds(two, "none", []));
        compare(ProgramGroups.freeName(two, "Collection"), "Collection 1");
        compare(ProgramGroups.freeName({ collections: [{ name: "Collection 1" }] }, "Collection"), "Collection 2");
    }

    readonly property var programs: [{ value: "a", category: "office" }, { value: "b", category: "games" }]

    function test_a_program_is_moved_and_back() {
        const none = settings("{}");
        const moved = ProgramGroups.categorized(none, programs, "games");
        compare(moved.programCategories, [{ name: "a", category: "games" }], "one in its own is not kept");
        const values = Object.assign({}, none, moved);
        compare(ProgramGroups.categorized(values, [programs[0]], "").programCategories, []);
        compare(ProgramGroups.categorized(values, [programs[0]], "office").programCategories, []);
        const many = Array.from({ length: ProgramGroups.mostMoved }, (_, i) => ({ name: "p" + i, category: "other" }));
        const full = { programCategories: many };
        compare(ProgramGroups.categorized(full, [programs[0]], "games"), null);
        const room = { programCategories: full.programCategories.slice(1) };
        compare(ProgramGroups.categorized(room, [programs[0]], "games").programCategories.length, ProgramGroups.mostMoved);
    }

    function test_the_programs_of_each_group() {
        const values = settings('{"collections": [{"name": "Work", "programs": ["gone", "b", "a"]}], '
            + '"programCategories": [{"name": "a", "category": "games"}, {"name": "b", "category": "nonsense"}]}');
        const three = programs.concat({ value: "c", category: "other" });
        const found = ProgramGroups.groups(values, three), of = list => list.map(one => one.value).join();
        compare(of(found.all), "a,b,c");
        compare(of(found.category.get("games")), "a,b", "a by hand, b its own");
        compare(of(found.category.get("office")), "");
        compare(of(found.collection.get("Work")), "a,b", "in the order of the programs, without what is not installed");
    }

    function test_a_list_with_a_mistake_is_not_written_over_data() {
        const long = "a".repeat(60);
        return [
            { tag: "one name twice", list: [{ name: "Work", programs: ["a"] }, { name: "Work", programs: ["b"] }] },
            { tag: "alike in the first 60", list: [{ name: long + "1" }, { name: long + "2" }] },
            { tag: "too many", list: Array.from({ length: 65 }, (_, i) => ({ name: "c" + i })) },
            { tag: "too many in one", list: [{ name: "Work", programs: Array.from({ length: 501 }, (_, i) => "p" + i) }] },
            { tag: "no name", list: [{ programs: ["a"] }] },
            { tag: "no list", list: "Work" }
        ];
    }

    function test_a_list_with_a_mistake_is_not_written_over(row) {
        const text = JSON.stringify({ collections: row.list });
        compare(Look.changed(text, { collections: [{ name: "New", programs: [] }] }), null);
        compare(JSON.parse(Look.changed(text, { programList: false })).collections, row.list, "the rest is saved");
    }

    function test_an_id_that_cannot_be_read_back_is_not_kept() {
        const bad = ["a\tb", "x".repeat(256), ""], none = settings("{}");
        compare(ProgramGroups.added(none, "Work", bad.concat("a")).collections[0].programs, ["a"]);
        compare(names(ProgramGroups.put(two, "Games night", bad.concat("b"))), "Work:a,gone Games night:b");
        const moved = ProgramGroups.categorized(none, bad.map(id => ({ value: id, category: "other" })), "games");
        compare(moved.programCategories, []);
    }

    function test_what_is_wrong_is_named() {
        const text = '{"collections": [{"name": "Work"}, {"name": "Work"}]}';
        verify(Look.mistake(text, { collections: [] }).includes("collections"));
        compare(Look.mistake(text, { programList: false }), "");
        compare(Look.mistake("{", { collections: [] }), "");
    }

    function test_why_a_name_is_refused() {
        compare(ProgramGroups.refusal(two, "Other", ""), "");
        compare(ProgramGroups.refusal(two, "Work", "Work"), "", "its own");
        verify(ProgramGroups.refusal(two, "Work", "").includes("Work"));
        verify(ProgramGroups.refusal(two, "Work", "Games night") !== "");
        verify(ProgramGroups.refusal(two, " \u200b", "") !== "");
        verify(ProgramGroups.refusal(two, "a".repeat(61), "") !== "");
    }

    function test_a_saved_file_keeps_what_is_not_known() {
        const text = '{"later": 1, "collections": [{"name": "Work", "programs": ["a"], "colour": "red"}]}';
        const next = JSON.parse(Look.changed(text, ProgramGroups.put(settings(text), "Work", ["b"])));
        compare(next, { later: 1, collections: [{ name: "Work", programs: ["a", "b"], colour: "red" }] });
    }
}
