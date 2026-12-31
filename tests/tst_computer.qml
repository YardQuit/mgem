// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Power/ComputerRules.js" as Rules

TestCase {
    name: "Computer"

    function session(user, name, kind, state) {
        return `User=${user}\nName=${name}\nClass=${kind}\nState=${state}\n\n`;
    }
    function held(list) {
        return JSON.stringify({ type: "a(ssssuu)", data: [list] });
    }
    function told(list, sessions) {
        return `1000\n${held(list)}\n${sessions}`;
    }

    function test_answers() {
        const text = 'suspend {"type":"s","data":["na"]}\nreboot {"type":"s","data":["inhibitor-blocked"]}\npoweroff \n';
        compare(Rules.answers(text), { suspend: "na", reboot: "inhibitor-blocked" });
    }

    function test_what_is_left_to_choose_data() {
        return [{ tag: "yes", shown: true }, { tag: "challenge", shown: true }, { tag: "inhibited", shown: true },
            { tag: "inhibitor-blocked", shown: true }, { tag: "no", shown: false }, { tag: "na", shown: false }];
    }

    function test_what_is_left_to_choose(row) {
        compare(Rules.possible(row.tag), row.shown);
    }

    function test_no_answer_hides_nothing() {
        verify(Rules.possible(undefined));
    }

    function test_nothing_in_the_way() {
        const sessions = session(1000, "me", "user", "active") + session(1000, "me", "manager", "active")
            + session(974, "sddm", "greeter", "online") + session(1001, "gone", "user", "closing");
        compare(Rules.obstacles(told([], sessions)), { others: [], blockers: [] });
    }

    function test_others_are_named_once() {
        const sessions = session(1001, "anna", "user", "online") + session(1001, "anna", "user-light", "active")
            + session(1002, "bo", "user-early", "active");
        compare(Rules.obstacles(told([], sessions)).others, ["anna", "bo"]);
    }

    function test_what_holds_off_a_shutdown() {
        const list = [["shutdown:sleep", "PackageKit", "An update", "block", 0, 7],
            ["sleep", "Player", "A film", "block", 1000, 8],
            ["shutdown", "Saver", "Saves first", "delay", 1000, 9],
            ["shutdown", "Mine", "Weakly", "block-weak", 1000, 10],
            ["idle:shutdown", "Theirs", "Weakly", "block-weak", 1001, 11]];
        compare(Rules.obstacles(told(list, "")).blockers,
            [{ who: "PackageKit", why: "An update" }, { who: "Theirs", why: "Weakly" }]);
    }

    function test_logind_was_not_heard_data() {
        return [{ tag: "" }, { tag: "1000\n" }, { tag: "1000\nCall failed\n" }, { tag: "\n" + held([]) }];
    }

    function test_logind_was_not_heard(row) {
        compare(Rules.obstacles(row.tag), null);
    }
}
