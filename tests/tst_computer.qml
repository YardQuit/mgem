// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Power/ComputerRules.js" as Rules

TestCase {
    name: "Computer"

    function session(user, name, kind, state, id) {
        return `Id=${id ?? "c9"}\nUser=${user}\nName=${name}\nClass=${kind}\nState=${state}\n\n`;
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
        const sessions = session(1000, "me", "user", "active", "3") + session(1000, "me", "manager", "active")
            + session(974, "sddm", "greeter", "online") + session(1001, "gone", "user", "closing");
        compare(Rules.obstacles(told([], sessions), "3"), { others: [], blockers: [], own: [] });
        compare(Rules.inTheWay("reboot", Rules.obstacles(told([], sessions), "3")), "");
    }

    function test_others_are_named_once() {
        const sessions = session(1001, "anna", "user", "online") + session(1001, "anna", "user-light", "active")
            + session(1002, "bo", "user-early", "active");
        compare(Rules.obstacles(told([], sessions), "3").others, ["anna", "bo"]);
    }

    function test_the_persons_own_other_sessions_are_named_and_hold_nothing_off() {
        const own = (id, more) => session(1000, "me", "user", "online", id).slice(0, -1) + more + "\n\n";
        const sessions = own("3", "TTY=tty1\n") + own("4", "Remote=yes\nRemoteHost=box\nService=sshd\n")
            + own("5", "TTY=tty3\nRemote=no\n") + own("6", "Remote=yes\nRemoteHost=\u202ehost\nService=cockpit\n")
            + own("7", "") + session(1000, "me", "user", "closing", "8");
        const found = Rules.obstacles(told([], sessions), "3");
        compare(found.others, []);
        compare(found.own, ["ssh from box", "tty3", "a remote login from \ufffdhost", "another session"]);
        compare(Rules.inTheWay("reboot", found), "");
        // Which one is this cannot be told.
        compare(Rules.obstacles(told([], sessions), "").own, []);
    }

    function test_what_holds_off_a_shutdown() {
        const list = [["shutdown:sleep", "PackageKit", "An update", "block", 0, 7],
            ["sleep", "Player", "A film", "block", 1000, 8],
            ["shutdown", "Saver", "Saves first", "delay", 1000, 9],
            ["shutdown", "Mine", "Weakly", "block-weak", 1000, 10],
            ["idle:shutdown", "Theirs", "Weakly", "block-weak", 1001, 11]];
        compare(Rules.obstacles(told(list, ""), "3").blockers,
            [{ who: "PackageKit", why: "An update", process: 7 }, { who: "Theirs", why: "Weakly", process: 11 }]);
    }

    function test_what_programs_say_of_themselves_stays_in_its_line() {
        const list = [["shutdown", "A\u202eB\nOthers are logged in: root", "x".repeat(1000), "block", 0, 7]];
        const [held] = Rules.obstacles(told(list, ""), "3").blockers;
        compare(held.who, "A\ufffdB\ufffdOthers are logged in: root");
        compare(held.why, "x".repeat(200));
        const others = Rules.obstacles(told([], session(1001, "an\u2066na", "user", "active")), "3").others;
        compare(others, ["an\ufffdna"]);
        verify(!Rules.refusedBy("reboot", 0, "Call failed: No\u202e\nmore").includes("\u202e"));
    }

    function test_logind_was_not_heard_data() {
        return [{ tag: "" }, { tag: "1000\n" }, { tag: "1000\nCall failed\n" }, { tag: "\n" + held([]) }];
    }

    function test_logind_was_not_heard(row) {
        compare(Rules.obstacles(row.tag, "3"), null);
    }

    function test_why_there_is_no_restart() {
        const found = { others: ["anna", "me"], blockers: [{ who: "PackageKit", why: "An update", process: 7 }] };
        compare(Rules.inTheWay("reboot", found), "The computer is not restarted, and nothing was closed.\n\n"
            + "Also logged in: anna, me\nPackageKit (process 7) holds it off: An update\nEnd what holds it off first.");
        compare(Rules.inTheWay("reboot", found, false), "The computer is not restarted, and nothing was closed.\n\n"
            + "Somebody is logged in.\nA program holds it off.");
        compare(Rules.inTheWay("reboot", { others: [], blockers: [] }, false), "");
        compare(Rules.inTheWay("poweroff", null),
            "The computer is not shut down, and nothing was closed.\n\nlogind does not answer.");
        compare(Rules.refusedBy("poweroff", 0, "Call failed: Access denied\n"),
            "The computer is not shut down, and nothing was closed.\n\nlogind refuses: Access denied");
    }

    function test_what_is_said_after_the_yes() {
        const after = " the computer, and has not answered yet. Closing this window stops nothing.";
        compare(Rules.asking("reboot", true), "The system has been told to restart" + after);
        compare(Rules.asking("poweroff", true), "The system has been told to shut down" + after);
        compare(Rules.asking("reboot", false), "Asking the system whether the computer can be restarted...");
    }

    function test_what_was_asked_for_in_vain_data() {
        return [{ tag: "refused", denied: 1, said: "Not authorized.\n", why: "It was not allowed: Not authorized." },
            { tag: "without a word", denied: 2, said: "", why: "It was not allowed." },
            { tag: "nobody there", denied: 124, said: "", why: "It was not allowed: no password was given." },
            { tag: "logind hangs", denied: 0, said: "Call failed: Connection timed out", why: "logind does not answer." },
            { tag: "logind says nothing", denied: 0, said: "", why: "logind refuses." }];
    }

    function test_what_was_asked_for_in_vain(row) {
        compare(Rules.refusedBy("reboot", row.denied, row.said),
            "The computer is not restarted, and nothing was closed.\n\n" + row.why);
    }

    function test_the_question_data() {
        return [{ tag: "logout", asked: "Log out now?", copying: "Logging out can break that off." },
            { tag: "reboot", asked: "Restart the computer now?", copying: "Restarting breaks that off." },
            { tag: "poweroff", asked: "Shut down the computer now?", copying: "Shutting down breaks that off." }];
    }

    function test_the_question(row) {
        const lost = row.asked + " Programs are closed, and what is not saved in them is lost.";
        compare(Rules.question(row.tag, false, 0, []), lost);
        compare(Rules.question(row.tag, true, 0, []), lost + "\n\nFiles are still being copied. " + row.copying);
        compare(Rules.question(row.tag, false, 1, []), lost + "\n\nOne window is hidden.");
        compare(Rules.question(row.tag, false, 0, ["ssh from box", "tty3"]),
            lost + "\n\nAlso logged in as you: ssh from box, tty3. That ends too.");
        compare(Rules.question(row.tag, true, 3, ["tty3"]), lost + "\n\nFiles are still being copied. " + row.copying
            + "\n\n3 windows are hidden.\n\nAlso logged in as you: tty3. That ends too.");
    }
}
