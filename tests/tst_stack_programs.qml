// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Layout/Stacks.js" as Stacks

TestCase {
    name: "StackPrograms"

    readonly property var stack: ({ programs: ["a", "b", "c"], front: 1 })

    // The programs, with the one in front as a capital.
    function stands(stack) {
        return stack.programs.map((id, index) => index === stack.front ? id.toUpperCase() : id).join("");
    }

    function test_one_is_moved_data() {
        return [
            { tag: "the front on", index: 1, by: 1, stands: "acB" },
            { tag: "the front back", index: 1, by: -1, stands: "Bac" },
            { tag: "one past the front", index: 0, by: 1, stands: "Bac" },
            { tag: "one back past it", index: 2, by: -1, stands: "acB" }
        ];
    }

    function test_one_is_moved(row) {
        compare(stands(Stacks.moved(stack, row.index, row.by)), row.stands);
        compare(stands(stack), "aBc", "what was given stays");
    }

    function test_one_is_taken_out() {
        compare(stands(Stacks.without(stack, 0)), "Bc");
        compare(stands(Stacks.without(stack, 2)), "aB");
        compare(stands(Stacks.without(stack, 1)), "aC", "the next one is in front");
        compare(stands(Stacks.without({ programs: ["a", "b"], front: 1 }, 1)), "A", "or the last");
        compare(Stacks.without({ programs: ["a"], front: 0 }, 0), { programs: [], front: 0 });
    }

    function test_one_is_added() {
        compare(stands(Stacks.added(stack, "d")), "aBcd");
        compare(stands(Stacks.added({ programs: [], front: 0 }, "d")), "D", "the first is in front");
    }

    function test_what_it_is_called() {
        compare(Stacks.described(null), "");
        compare(Stacks.described({ programs: [], front: 0 }), "Stack without programs");
        compare(Stacks.described({ programs: [{ name: "Mail" }, { name: "Files" }], front: 1 }),
            "Stack of 2, Files in front");
    }
}
