// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Permissions

TestCase {
    name: "Permissions"

    function leave(kind, value) { return { kind: kind, value: value, choices: ["yes", "no", "ask"] }; }

    // Each line as "ID kind value", in the order of the page.
    function lines(programs) {
        return programs.reduce((all, program) => all.concat(program.leaves.map(one =>
            `${program.id} ${one.kind} ${one.value}`)), []);
    }

    function test_nothing_moves() {
        const first = PermissionRules.steady(null, [
            { id: "b", leaves: [leave("camera", "no"), leave("sharing", "yes")] }, { id: "c", leaves: [leave("camera", "no")] }]);
        compare(lines(first), ["b camera no", "b sharing yes", "c camera no"]);
        // One that sorts before, one more of a program that is there, and another answer.
        const second = PermissionRules.steady(first, [{ id: "a", leaves: [leave("camera", "yes")] },
            { id: "b", leaves: [leave("screenshot", "ask"), leave("camera", "yes"), leave("sharing", "yes")] },
            { id: "c", leaves: [leave("camera", "no")] }]);
        compare(lines(second), ["b camera yes", "b sharing yes", "c camera no", "a camera yes", "b screenshot ask"]);
        // All is gone: what holds then is shown in its place.
        const third = PermissionRules.steady(second, []);
        compare(lines(third), ["b camera ", "b sharing ask", "c camera ", "a camera ", "b screenshot "]);
        const back = PermissionRules.steady(third, [{ id: "b", leaves: [leave("screenshot", "no"), leave("camera", "yes")] }]);
        compare(lines(back), ["b camera yes", "b sharing ask", "c camera ", "a camera ", "b screenshot no"]);
    }

    function test_what_is_offered() {
        verify(PermissionRules.offered(leave("sharing", "yes"), "ask"));
        verify(!PermissionRules.offered(leave("sharing", "ask"), "yes"), "a share cannot be given here");
        verify(PermissionRules.offered(leave("camera", "ask"), "yes"));
    }

    function test_what_is_given_stays() {
        const now = [{ id: "a", leaves: [leave("camera", "yes")] }], before = JSON.stringify(now);
        PermissionRules.steady(now, now);
        compare(JSON.stringify(now), before);
    }
}
