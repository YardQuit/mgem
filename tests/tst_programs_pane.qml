// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Settings
import "../qml/Mgem/Launcher" as Inside

Item {
    id: scene
    width: 700
    height: 460

    function program(name: string, category: string): var {
        return { uri: "program:" + name, value: name, name: name, category: category, folder: false,
            icon: "text-x-generic", emblem: "", keywords: "" };
    }

    // The settings as Settings has them, in memory.
    QtObject {
        id: kept
        property var values
        property var saved: []
        property string refusing

        function set(collections) {
            values = { collections: collections, programCategories: [], programList: true };
        }

        function save(changes): string {
            if (refusing)
                return refusing;
            const made = typeof changes === "function" ? changes(values) : changes;
            saved.push(made);
            values = Object.assign({}, values, made);
            return "";
        }
    }

    readonly property var many: Array.from({ length: 10 }, (_, n) => program("p" + n, n < 5 ? "office" : "games"))

    Component.onCompleted: kept.set([])

    Inside.ProgramsPane {
        id: pane
        width: scene.width
        height: scene.height
        settings: kept
        programs: scene.many
    }

    SignalSpy { id: starts; target: pane; signalName: "started" }
    SignalSpy { id: tooMany; target: pane; signalName: "manyWanted" }
    SignalSpy { id: names; target: pane; signalName: "nameWanted" }
    SignalSpy { id: menus; target: pane; signalName: "programsMenuWanted" }

    TestCase {
        name: "ProgramsPane"
        when: windowShown

        function part(name: string): var {
            return findChild(pane, name);
        }

        function init() {
            pane.width = scene.width;
            kept.set([]);
            kept.refusing = "";
            pane.picked = "";
            pane.note = "";
            part("search").close();
            part("grid").marks = ({});
            part("grid").currentIndex = -1;
            part("grid").takeKeyboard();
            for (const spy of [starts, tooMany, names, menus])
                spy.clear();
            wait(0);
        }

        function marked(): int {
            return part("grid").chosen.length;
        }

        function test_eight_start_and_nine_are_asked_about() {
            pane.start(scene.many.slice(0, 8));
            compare([starts.count, tooMany.count], [8, 0]);
            pane.start(scene.many.slice(0, 9));
            compare([starts.count, tooMany.count], [8, 1]);
        }

        function test_another_group_has_nothing_selected() {
            pane.choose("category:office");
            part("grid").selectAll();
            compare(marked(), 5);
            pane.choose("");
            compare(marked(), 0, "though all five are among all programs");
            keyClick(Qt.Key_Return);
            compare(starts.count, 0);
        }

        function test_hiding_the_list_takes_the_keyboard_to_the_programs() {
            part("side").forceActiveFocus();
            keyClick(Qt.Key_F9);
            verify(!part("side").visible);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Home);
            keyClick(Qt.Key_Return);
            compare(starts.signalArguments.map(one => one[0]), ["p0"]);
        }

        function test_a_narrow_window_has_its_list_when_asked_each_time() {
            verify(pane.listed);
            pane.width = 300;
            verify(!pane.listed);
            pane.toggle();
            verify(pane.listed);
            pane.width = scene.width;
            pane.width = 300;
            verify(!pane.listed, "asked for in the narrow window before");
        }

        function test_several_selected_start_with_return_and_have_one_menu() {
            part("grid").selectAll();
            keyClick(Qt.Key_Return);
            compare([starts.count, tooMany.count], [0, 1]);
            part("grid").marks = ({ "program:p1": true, "program:p2": true });
            keyClick(Qt.Key_Return);
            compare(starts.signalArguments.map(one => one[0]), ["p1", "p2"]);
            keyClick(Qt.Key_Menu);
            compare(menus.signalArguments[0][0].map(one => one.value), ["p1", "p2"]);
        }

        function test_return_in_a_search_starts_the_several_selected() {
            part("search").type("p");
            part("grid").marks = ({ "program:p1": true, "program:p2": true });
            keyClick(Qt.Key_Return);
            compare(starts.signalArguments.map(one => one[0]), ["p1", "p2"]);
        }

        function test_several_are_dragged_as_their_ids() {
            const grid = part("grid");
            compare(grid.carry(["program:p1", "program:p2"])[grid.programType], "p1\np2");
        }

        function test_a_drop_on_new_collection_asks_for_a_name_and_makes_it() {
            const side = part("side");
            verify(side.take(side.at("new"), "p1\nnone\np2"));
            compare(names.signalArguments[0][2], ["p1", "p2"]);
            pane.named("", "Work", ["p1", "p2"]);
            compare(kept.values.collections, [{ name: "Work", programs: ["p1", "p2"] }]);
            compare(pane.chosen, "collection:Work");
        }

        function test_delete_takes_the_selected_out_of_the_collection_that_is_shown() {
            kept.set([{ name: "Few", programs: ["p1", "p2", "p3"] }, { name: "Other", programs: ["p1", "p2"] }]);
            pane.choose("collection:Few");
            part("grid").takeKeyboard();
            keyClick(Qt.Key_Delete);
            compare(kept.values.collections[0].programs, ["p1", "p2", "p3"], "nothing is selected");
            part("grid").marks = ({ "program:p1": true, "program:p3": true });
            keyClick(Qt.Key_Delete);
            compare(kept.values.collections.map(one => one.programs), [["p2"], ["p1", "p2"]]);
            kept.set([{ name: "Few", programs: ["p1", "p2", "p3"] }]);
            part("grid").currentIndex = 0;
            keyClick(Qt.Key_Delete);
            keyClick(Qt.Key_Delete);
            compare(kept.values.collections[0].programs.length, 2, "the key is held");
        }

        function test_delete_leaves_a_collection_alone_elsewhere() {
            const all = [{ name: "Few", programs: ["p1", "p2"] }];
            kept.set(all);
            part("grid").currentIndex = 1;
            keyClick(Qt.Key_Delete);
            compare(kept.values.collections, all, "all programs are shown");
            pane.choose("collection:Few");
            part("search").type("p1");
            compare(pane.collection, "", "a search is of all programs");
            keyClick(Qt.Key_Delete);
            compare(kept.values.collections, all);
            part("search").close();
            part("grid").currentIndex = 0;
            part("side").forceActiveFocus();
            keyClick(Qt.Key_Delete);
            compare(kept.values.collections, all, "the list has the keyboard");
        }

        function test_a_renamed_collection_stays_shown() {
            kept.set([{ name: "Work", programs: ["p1"] }]);
            pane.choose("collection:Work");
            pane.named("Work", "Play", []);
            compare([pane.chosen, pane.info], ["collection:Play", "Play, 1 programs"]);
        }

        function test_a_name_that_cannot_be_saved_is_told_of() {
            kept.refusing = "It is left as it is.";
            verify(!pane.named("", "Work", []));
            verify(!pane.named("Old", "New", []));
            compare([pane.info, pane.chosen], ["It is left as it is.", ""]);
            kept.refusing = "";
            verify(pane.named("", "Work", ["p1", "a\tb"]));
            compare(kept.values.collections, [{ name: "Work", programs: ["p1"] }]);
            verify(pane.info.includes("tab"), pane.info);
        }

        function test_what_cannot_be_kept_is_said() {
            kept.set(Array.from({ length: ProgramGroups.most }, (_, n) => ({ name: "c" + n, programs: [] })));
            pane.askNew([]);
            compare(names.count, 0);
            verify(pane.info.includes(String(ProgramGroups.most)), pane.info);
            const ids = Array.from({ length: ProgramGroups.mostPrograms }, (_, n) => "i" + n);
            kept.set([{ name: "Full", programs: ids }]);
            pane.note = "";
            const before = kept.saved.length;
            pane.keep("Full", ["p1"], true);
            compare(kept.saved.length, before);
            verify(pane.info.includes(String(ProgramGroups.mostPrograms)), pane.info);
        }
    }
}
