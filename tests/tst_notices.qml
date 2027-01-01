// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Notices
import Mgem.Settings
import Mgem.Toolkit

Item {
    id: scene
    width: 900
    height: 700

    property list<string> log: []

    function notice(id: int, more: var): var {
        return NoticeRules.notice(Object.assign({ id: id, rev: 0, time: new Date(2026, 11, 30, 12, 0).getTime(), app: "",
            name: "Mail", title: "Letter " + id, text: "", critical: false, unread: true, wait: 7, icon: "", picture: "", themed: false,
            actions: [] }, more));
    }

    TestCase {
        name: "NoticeRules"

        function test_the_shells_own_stays_and_takes_no_ones_place() {
            const entry = (id, name) => ({ notice: scene.notice(id, { name: name, critical: true }) });
            let entries = NoticeRules.placed([], entry(1, "MGEM"));
            entries = NoticeRules.placed(entries, { notice: Object.assign(scene.notice(1, {}), { id: 0, name: "MGEM" }) });
            for (const id of [2, 3])
                entries = NoticeRules.placed(entries, entry(id, "MGEM"));
            compare(entries.map(one => one.notice.id), [3, 2, 0], "two of the program, and the shell's own");
            for (const id of [4, 5, 6, 7])
                entries = NoticeRules.placed(entries, entry(id, "Program " + id));
            compare(entries.map(one => one.notice.id), [7, 6, 5, 4, 0], "four of others, and the shell's own");
        }

        function test_cut() {
            compare(NoticeRules.cut("abcdef", 6), "abcdef");
            compare(NoticeRules.cut("abcdefg", 6), "abcde…");
            compare(NoticeRules.cut("abcdefg", 6, true), "…cdefg");
            // A letter of two halves is kept whole.
            compare(NoticeRules.cut("ab😀cd", 4), "ab😀…");
        }

        function test_what_the_helper_says() {
            compare(NoticeRules.told('{"serving": true}').serving, true);
            compare(NoticeRules.told('{"gone": [4294967295, -1, "2"]}').gone, [4294967295]);
            const told = NoticeRules.told('{"unread": 2, "latest": [{"id": 1, "rev": 0, "time": 5}, null, {"id": 0}, 7]}');
            compare([told.unread, told.latest.length], [2, 1]);
            for (const line of ["", "x", "[]", "null", "5", '{"show": {"id": 1}}', '{"gone": 1}', '{"unread": "2"}'])
                compare(NoticeRules.told(line), {}, line);
        }

        function test_a_notice_is_checked() {
            const found = NoticeRules.notice({ id: 1, rev: 2, time: 1e12, app: 5, name: null, title: "a".repeat(9000), text: {},
                critical: "yes", unread: 1, wait: 1e9, icon: "../x", picture: "/etc/passwd",
                actions: [{ key: "a", text: "A" }, "x", null, { key: 1 }] });
            compare([found.app, found.name, found.title.length, found.text, found.critical, found.unread, found.wait,
                found.icon, found.picture],
                ["", "", 400, "", false, false, 30, "", ""]);
            compare(found.actions, [{ key: "a", text: "A" }]);
            for (const wrong of [null, [], "x", { id: 1.5, rev: 0, time: 1 }, { id: 1, rev: 0, time: "now" }, { id: 1, rev: 0, time: 1e300 }])
                compare(NoticeRules.notice(wrong), null);
        }

        function test_the_file() {
            for (const text of ["", "x", "[]", '{"notices": 5}', '{"notices": [{}]}'])
                compare(NoticeRules.kept(text), [], text);
            compare(NoticeRules.kept('{"notices": [{"id": 3, "rev": 0, "time": 1, "title": "a"}]}')[0].title, "a");
        }

        function test_wishes_of_the_window() {
            compare(NoticeRules.wish('{"do": "act", "id": 1, "rev": 2, "action": 3, "more": 4}'),
                { do: "act", id: 1, rev: 2, action: 3 });
            compare(NoticeRules.wish('{"do": "readAll", "id": "x"}'), { do: "readAll" });
            for (const text of ["", "x", '{"do": "rules"}', '{"do": "read"}', '{"do": "act", "id": 1, "rev": 0}',
                    '{"do": "delete", "id": "1", "rev": 0}'])
                compare(NoticeRules.wish(text), null, text);
        }

        function ids(entries: var): var {
            return entries.map(entry => entry.notice.id);
        }

        function test_only_a_few_are_shown() {
            let entries = [];
            const add = (id, more) => entries = NoticeRules.placed(entries, { notice: scene.notice(id, more) });
            for (let id = 1; id <= 5; id++)
                add(id, {});
            compare(ids(entries), [5, 4], "two of one program");
            for (let id = 6; id <= 8; id++)
                add(id, { name: "p" + id });
            compare(ids(entries), [8, 7, 6, 5], "four of all");
            add(5, { title: "Another" });
            compare(ids(entries), [8, 7, 6, 5], "another text stays in its place");
            compare(entries[3].notice.title, "Another");
            for (let id = 11; id <= 14; id++)
                add(id, { name: "c" + id, critical: true });
            compare(ids(entries), [14, 13, 12, 11]);
            add(15, {});
            compare(ids(entries), [14, 13, 12, 11], "critical ones stay");
            add(16, { name: "c16", critical: true });
            compare(ids(entries), [16, 14, 13, 12], "but not for ever");
        }

        function test_days() {
            const now = new Date(2026, 2, 30, 0, 5), at = (day, hour) => ({ time: new Date(2026, 2, day, hour) });
            // The clocks went forward on the 29th.
            compare(NoticeRules.lines([at(30, 0), at(29, 23), at(29, 1), at(28, 12)], now).map(line => line.ago ?? "-"),
                [0, "-", 1, "-", "-", 2, "-"]);
            compare(NoticeRules.daysAgo(new Date(2026, 3, 2), now), 0, "a clock that was put back");
            compare(NoticeRules.cut("a🙂b c", 3), "a🙂…");
        }
    }

    NoticeStack { id: stack; onOver: notice => scene.log.push("over " + notice.id) }

    NoticeCards {
        id: cards
        x: 400
        stack: stack
        onActed: (notice, place) => scene.log.push(`act ${notice.id} ${place}`)
        onClicked: notice => scene.log.push("click " + notice.id)
        onClosed: notice => scene.log.push("close " + notice.id)
    }

    TestCase {
        name: "NoticeCards"
        when: windowShown

        function init() {
            stack.touched = false;
            stack.locked = false;
            stack.entries = [];
            stack.waiting = [];
            scene.log = [];
            cards.room = 10000;
            mouseMove(scene, 10, 10);
        }

        function ids(): var {
            return stack.entries.map(entry => entry.notice.id);
        }

        function card(place: int): Item {
            return findChild(cards, "notice" + place);
        }

        function test_what_it_shows() {
            stack.take(scene.notice(1, { title: "<b>3</b> letters", text: "<img src='http://x/'>\nLars",
                actions: [{ key: "default", text: "" }, { key: "read", text: "Mark as read" }] }), true, false);
            const one = card(0);
            compare(findChild(one, "title").text, "<b>3</b> letters");
            for (const name of ["from", "title", "text"])
                compare(findChild(one, name).textFormat, Text.PlainText);
            compare(findChild(one, "action0"), null, "the one for a click has no button");
            compare(findChild(one, "action1").text, "Mark as read");
            verify(cards.height >= one.height && one.height > 60);
            stack.take(scene.notice(2, { name: "", text: "a\n".repeat(200) }), true, false);
            tryVerify(() => card(0).notice.id === 2);
            compare(findChild(card(0), "from").text, "Unknown program");
            verify(card(0).height < 200, "a long text is cut");
        }

        function test_clicks() {
            stack.take(scene.notice(1, { actions: [{ key: "a", text: "A" }] }), true, false);
            mouseClick(card(0), 100, 5);
            compare(scene.log, [], "what has just come is not clicked by mistake");
            wait(450);
            mouseClick(card(0), 100, 5);
            mouseClick(findChild(card(0), "action0"));
            mouseClick(findChild(card(0), "close"));
            compare(scene.log, ["click 1", "act 1 0", "close 1"]);
            scene.log = [];
            stack.take(scene.notice(1, { rev: 1 }), true, false);
            mouseClick(card(0), 100, 5);
            compare(scene.log, [], "nor another text in its place");
        }

        function test_putting_away_one_that_changes_all_the_time() {
            stack.take(scene.notice(1, { name: "Power", critical: true }), true, false);
            stack.take(scene.notice(2, {}), true, false);
            // The pointer is on the lower one, the one above has another height each time, and both are replaced.
            mouseMove(card(1), 50, 20);
            mouseMove(card(1), 60, 20);
            for (let rev = 1; rev <= 12; rev++) {
                stack.take(scene.notice(1, { rev: rev, critical: true, text: rev % 2 ? "a\nb\nc" : "" }), true, false);
                stack.take(scene.notice(2, { rev: rev, text: rev % 2 ? "" : "a\nb" }), true, false);
                wait(100);
            }
            mouseClick(card(1), 60, 5);
            compare(scene.log, [], "a click on what has just changed does nothing");
            mouseClick(findChild(card(1), "close"));
            compare(scene.log, ["close 1"]);
            mouseClick(findChild(card(0), "close"));
            compare(scene.log, ["close 1", "close 2"]);
            mouseMove(scene, 10, 10);
            stack.take(scene.notice(1, { rev: 20, critical: true }), true, false);
            tryVerify(() => card(1).parent.parent.y < card(0).height + 20, 1000, "no gap is left");
        }

        function test_time() {
            stack.take(scene.notice(1, { wait: 1 }), true, false);
            stack.take(scene.notice(2, { name: "Power", critical: true, wait: 0 }), true, false);
            stack.take(scene.notice(3, { name: "Player", wait: 1 }), true, true);
            compare(ids(), [3, 2, 1]);
            tryCompare(stack, "entries", stack.entries.filter(entry => entry.notice.critical), 3000);
            compare(ids(), [2], "a critical one stays");
            compare(scene.log, ["over 3"], "the end of one that is not kept is told");
        }

        function test_pointer_on_it() {
            stack.take(scene.notice(1, { wait: 1 }), true, false);
            mouseMove(card(0), 50, 20);
            mouseMove(card(0), 60, 20);
            tryVerify(() => stack.touched);
            stack.take(scene.notice(2, { wait: 5 }), true, false);
            wait(1800);
            compare(ids(), [1], "its time stands still, and another one waits");
            stack.take(scene.notice(1, { wait: 1, title: "Changed" }), false, false);
            compare(card(0).notice.title, "Changed");
            mouseMove(scene, 10, 10);
            compare(ids(), [2, 1], "it comes when the pointer has left");
            tryVerify(() => ids().join() === "2", 3000);
        }

        function test_a_pointer_that_lies_still() {
            mouseMove(scene, 500, 20);
            stack.take(scene.notice(1, { wait: 1 }), true, false);
            tryVerify(() => ids().length === 0, 3000, "does not hold it");
        }

        function test_changes_and_goes() {
            stack.take(scene.notice(1, {}), false, false);
            compare(ids(), [], "a change of one that is not there");
            stack.take(scene.notice(1, {}), true, false);
            stack.take(scene.notice(2, {}), true, false);
            const first = card(1);
            stack.drop(2);
            compare(ids(), [1]);
            verify(first === card(0), "the others stay as they are");
        }

        function test_locked() {
            stack.take(scene.notice(1, {}), true, false);
            stack.take(scene.notice(2, { name: "Power", critical: true }), true, false);
            stack.locked = true;
            compare(ids(), [2]);
            stack.take(scene.notice(3, {}), true, false);
            stack.take(scene.notice(4, {}), true, true);
            stack.take(scene.notice(5, { critical: true }), true, false);
            stack.locked = false;
            compare(ids(), [5, 2], "only critical ones are there after it");
            compare(scene.log, ["over 4"]);
        }

        function test_room() {
            stack.take(scene.notice(1, { name: "a", wait: 1 }), true, false);
            stack.take(scene.notice(2, { name: "b" }), true, false);
            cards.room = card(0).height + 20;
            tryCompare(cards, "count", 1);
            verify(!card(1).visible);
            wait(1500);
            compare(ids(), [2, 1], "one that is not seen keeps its time");
        }
    }

    NoticesView {
        id: view
        width: 800
        height: 560
        visible: false
        onAsked: (what, notice, action) => {
            scene.log.push([what, notice?.id ?? "", action].join(" "));
            if (what === "read")
                notices = notices.map(one => one.id === notice.id ? Object.assign({}, one, { unread: false }) : one);
            else if (what === "delete")
                notices = notices.filter(one => one.id !== notice.id);
        }
        onChoiceAsked: (program, show) => scene.log.push([program, show].join(" "))
    }

    TestCase {
        name: "NoticesView"
        when: windowShown

        readonly property var list: findChild(view, "list")

        function init() {
            const day = 86400000, now = Date.now();
            view.visible = true;
            view.width = 800;
            view.height = 560;
            view.opened = false;
            view.all = false;
            view.trouble = "";
            view.chosen = 0;
            findChild(view, "search").text = "";
            view.notices = [];
            view.seen = [];
            view.notices = [
                scene.notice(5, { time: now, title: "Five", text: "Dinner on Friday?",
                    actions: [{ key: "x", text: "Answer" }, { key: "default", text: "" }] }),
                scene.notice(4, { time: now, title: "Four", unread: false, name: "MGEM" }),
                scene.notice(3, { time: now - 3 * day, title: "Three", name: "" }),
                scene.notice(2, { time: now - 5 * day, title: "Two", app: "org.box.App" })
            ];
            scene.log = [];
            waitForRendering(view);
        }
        function cleanupTestCase() { view.visible = false; }

        function rows(): string {
            return view.lines.map(line => line.notice?.id ?? "-").join(" ");
        }

        function test_lists() {
            compare(rows(), "- 5 - 3 - 2");
            compare(findChild(list, "day").text, "Today");
            verify(findChild(findChild(list, "line1"), "name").font.bold);
            mouseClick(findChild(view, "all"));
            compare(rows(), "- 5 4 - 3 - 2");
            verify(!findChild(findChild(list, "line2"), "name").font.bold);
            mouseClick(findChild(view, "readAll"));
            compare(scene.log, ["readAll  0"]);
        }

        function test_reading() {
            compare(view.chosen, 0, "nothing is read by itself");
            mouseClick(findChild(list, "line1"));
            compare(scene.log, ["read 5 0"]);
            compare(rows(), "- 5 - 3 - 2", "it stays in the list");
            compare(findChild(view, "wholeText").text, "Dinner on Friday?");
            compare(findChild(view, "wholeText").textFormat, Text.PlainText);
            waitForPolish(view.Window.window);
            mouseClick(findChild(view, "action0"));
            keyClick(Qt.Key_Return);
            compare(scene.log, ["read 5 0", "act 5 0", "act 5 1"]);
        }

        function test_a_click_that_has_a_button_too() {
            const both = [{ key: "default", text: "" }, { key: "open", text: "Open" }];
            view.notices = [scene.notice(7, { time: Date.now(), actions: both }),
                scene.notice(6, { time: Date.now(), actions: both.slice(0, 1) })];
            view.chosen = 7;
            tryVerify(() => findChild(view, "action0")?.visible === false);
            verify(findChild(view, "action1").visible);
            view.chosen = 6;
            tryVerify(() => findChild(view, "action0")?.visible);
        }

        function test_j_and_k_move_as_the_arrows_do() {
            const list = findChild(view, "list");
            view.notices = [scene.notice(2, {}), scene.notice(1, {})];
            view.chosen = 0;
            list.forceActiveFocus();
            keyClick(Qt.Key_J);
            compare(view.chosen, 2);
            keyClick(Qt.Key_J);
            compare(view.chosen, 1);
            keyClick(Qt.Key_K);
            compare(view.chosen, 2);
            keyClick(Qt.Key_J, Qt.ShiftModifier);
            keyClick(Qt.Key_J, Qt.ControlModifier);
            compare(view.chosen, 2);
        }

        function test_keys_and_delete() {
            findChild(view, "list").enter();
            compare(view.chosen, 5);
            keyClick(Qt.Key_Down);
            compare(view.chosen, 3, "over the name of a day");
            verify(!findChild(view, "show-yes").visible, "nothing can be chosen for a program that is not known");
            keyClick(Qt.Key_Delete);
            compare(view.chosen, 2);
            compare(rows(), "- 5 - 2");
            keyClick(Qt.Key_Delete);
            compare(view.chosen, 5);
            keyClick(Qt.Key_Delete);
            compare([rows(), view.chosen, findChild(view, "empty").text], ["", 0, "Nothing unread."]);
            compare(scene.log.filter(line => line.startsWith("delete")), ["delete 3 0", "delete 2 0", "delete 5 0"]);
        }

        function test_search() {
            view.all = true;
            view.find();
            for (const letter of "friday")
                keyClick(letter);
            compare(rows(), "- 5");
            keyClick(Qt.Key_Down);
            compare(view.chosen, 5);
            verify(view.goBack());
            verify(!view.goBack());
            compare(rows(), "- 5 4 - 3 - 2");
        }

        function test_choices() {
            view.choose(2);
            verify(findChild(view, "show-yes").checked);
            mouseClick(findChild(view, "show-never"));
            compare(scene.log.pop(), "org.box.App never");
            view.values = Look.settings('{"notices": [{"name": "org.box.App", "show": "keep"}]}').values;
            verify(findChild(view, "show-keep").checked);
        }

        function test_narrow() {
            view.width = 305;
            view.height = 330;
            verify(list.visible && !findChild(view, "page").visible);
            for (const name of ["search", "unread", "all", "readAll"]) {
                const button = findChild(view, name), end = button.mapToItem(view, button.width, button.height);
                verify(end.x <= view.width && end.y < list.y, name);
            }
            list.forceActiveFocus();
            keyClick(Qt.Key_Down);
            compare([view.chosen, scene.log.length], [5, 0], "it is lit, and not read before it is seen");
            keyClick(Qt.Key_Return);
            compare(scene.log, ["read 5 0"]);
            verify(!list.visible && findChild(view, "page").visible);
            keyClick(Qt.Key_Return);
            compare(scene.log, ["read 5 0", "act 5 1"]);
            keyClick(Qt.Key_Down);
            compare(view.chosen, 3, "the next one, without the list");
            mouseClick(findChild(view, "back"));
            verify(list.visible && list.activeFocus);
            compare(view.chosen, 3, "the list is where it was");
            mouseClick(findChild(list, "line1"));
            verify(view.goBack());
            verify(!view.goBack());
            view.width = 800;
            verify(list.visible && findChild(view, "page").visible);
        }

        function test_narrow_and_long() {
            view.width = 305;
            view.height = 330;
            view.notices = [scene.notice(8, { time: Date.now(), app: "org.box.App", text: "A line\n".repeat(29),
                actions: ["One", "Another", "The third of them", "Last"].map(text => ({ key: text, text: text })) })];
            view.choose(8);
            const page = findChild(view, "page");
            tryVerify(() => page.low);
            waitForPolish(view.Window.window);
            const words = findChild(view, "wholeText");
            verify(words.parent.height >= words.height, "the text scrolls with the rest");
            for (const name of ["action0", "action3", "delete", "show-never"]) {
                findChild(view, name).forceActiveFocus();
                tryVerify(() => {
                    const button = findChild(view, name), start = button.mapToItem(page, 0, 0);
                    return start.y >= 0 && start.y + button.height <= page.height + 1
                        && start.x >= 0 && start.x + button.width <= page.width;
                }, 1000, name);
            }
        }

        function test_narrow_and_deleting() {
            view.width = 305;
            list.enter();
            keyClick(Qt.Key_Delete);
            compare([rows(), view.chosen, view.turned], ["- 3 - 2", 3, false]);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Delete);
            compare([rows(), view.chosen, view.turned], ["- 2", 2, true]);
            keyClick(Qt.Key_Delete);
            verify(list.visible);
            view.trouble = "Nothing can be changed.";
            verify(findChild(view, "trouble").visible);
            verify(list.y + list.height <= findChild(view, "trouble").y);
        }

        function test_without_the_shell() {
            view.trouble = "Nothing can be changed.";
            verify(findChild(view, "trouble").visible);
            view.choose(5);
            verify(!findChild(view, "delete").enabled);
            verify(!findChild(view, "action0").enabled);
            keyClick(Qt.Key_Delete);
            compare(rows(), "- 5 - 3 - 2");
        }
    }
}
