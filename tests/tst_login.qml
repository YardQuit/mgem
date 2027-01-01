// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Login
import Mgem.Toolkit

Item {
    id: scene
    width: 900
    height: 600

    LoginDialog {
        id: login
        anchors.fill: parent
        time: "22:15"
        onEdited: text => typed = text
        onPersonPicked: id => {
            person = id;
            step = id === 0 ? "login" : "password";
        }
        onBackRequested: step = step === "password" && person === 0 ? "login" : "person"
        onSessionPicked: id => session = id
    }

    SignalSpy { id: accepts; target: login; signalName: "accepted" }
    SignalSpy { id: lists; target: login; signalName: "backRequested" }
    SignalSpy { id: powers; target: login; signalName: "powerPicked" }
    SignalSpy { id: stops; target: login; signalName: "stopped" }
    SignalSpy { id: answers; target: login; signalName: "answered" }

    TestCase {
        name: "Login"
        when: windowShown

        // There is another one for each thing that is asked for.
        function input() {
            return findChild(login, "input");
        }
        readonly property var menu: findChild(login, "menu")

        function init() {
            login.people = [{ id: 1, name: "Anna Lindqvist" }, { id: 2, name: "<b>Erik</b>" }, { id: 3, name: "Åsa Berg" }];
            login.sessions = [{ id: "gnome", name: "GNOME" }, { id: "mgem", name: "MGEM" }];
            login.session = "mgem";
            login.can = { suspend: "yes", reboot: "yes", poweroff: "no" };
            login.open = "";
            login.wanted = "";
            login.message = "";
            login.typed = "";
            login.ready = true;
            login.checking = false;
            login.patience = 300;
            login.person = 2;
            login.step = "password";
            wait(50);
            for (const spy of [accepts, lists, powers, answers, stops])
                spy.clear();
        }

        // One's own picture, a drawing, and nothing for whoever typed a login name.
        function test_faces() {
            const face = () => findChild(login, "face");
            login.faces = [{ id: 1, drawing: "fox", picture: "data:x" }, { id: 3, drawing: "", picture: Qt.resolvedUrl("icon.svg").toString() }];
            compare([face().visible, face().name, face().shown], [true, "face:B", ""], "the first letters until there is another");
            login.person = 1;
            compare([face().name, face().shown], ["face-fox", ""]);
            login.person = 3;
            compare([face().name, face().shown], ["face:ÅB", login.faces[1].picture]);
            login.person = 0;
            verify(!face().visible);
            login.step = "person";
            const rows = findChild(login, "people");
            tryCompare(rows, "count", 4);
            compare(rows.items.map(one => one.icon), ["face-fox", "face:B", "face:ÅB", ""]);
            verify(!face().visible);
            login.faces = [];
        }

        // A picture never takes the room of the box.
        function test_no_room_for_a_face() {
            const dialog = findChild(login, "dialog");
            const high = dialog.height;
            scene.height = high + 24;
            verify(findChild(login, "face").visible, "it just fits");
            scene.height = high + 22;
            verify(!findChild(login, "face").visible);
            tryVerify(() => dialog.height < high - 90);
            scene.height = 600;
        }

        function test_password() {
            compare(findChild(login, "name").text, "<b>Erik</b>");
            compare(findChild(login, "name").textFormat, Text.PlainText);
            keyClick("a");
            compare(login.typed, "a", "the box has the keyboard");
            verify(input().displayText !== "a", "it is not shown");
            // Qt keeps the name of a box for a password to itself.
            compare(input().parent.label, "Password");
            const word = findChild(login, "asked");
            verify(word.visible);
            verify(word.Accessible.ignored, "the box says it to screen readers");
            compare(word.text, "Password");
            verify(word.mapToItem(input(), 0, word.height).y <= 0, "the word stands above the box");
            keyClick(Qt.Key_Return);
            compare(accepts.count, 1);
        }

        function test_another_person_by_keys() {
            keyClick(Qt.Key_Escape);
            compare(lists.count, 1);
            tryVerify(() => findChild(login, "people")?.activeFocus);
            compare(findChild(login, "people").currentIndex, 1, "the one that was chosen is lit");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare([login.person, login.step], [3, "password"]);
            tryVerify(() => input().activeFocus);
        }

        function test_escape_empties_the_box_first() {
            keyClick("a");
            keyClick(Qt.Key_Escape);
            compare([login.typed, lists.count], ["", 0]);
            keyClick(Qt.Key_Escape);
            compare(lists.count, 1);
        }

        function test_another_person_by_mouse() {
            mouseClick(findChild(login, "other"));
            compare(lists.count, 1);
            tryVerify(() => findChild(login, "people")?.count === 4);
            tryVerify(() => findChild(login, "item0"));
            mouseClick(findChild(login, "item0"));
            compare(login.person, 1);
        }

        function test_another_person_by_the_name_data() {
            return [{ tag: "beginning", x: 1 }, { tag: "middle", x: 0.5 }, { tag: "gap", x: -4 }];
        }

        function test_another_person_by_the_name(row) {
            const name = findChild(login, "name");
            mouseClick(name, row.x < 0 ? name.width - row.x : row.x < 1 ? name.width * row.x : row.x);
            compare(lists.count, 1);
            tryVerify(() => findChild(login, "people")?.count === 4);
        }

        function test_the_name_alone_opens_nothing() {
            login.people = [];
            mouseClick(findChild(login, "name"));
            compare(lists.count, 0, "there is nobody else to choose");
        }

        function test_someone_else() {
            login.step = "person";
            tryVerify(() => findChild(login, "people")?.activeFocus);
            compare(findChild(login, "people").items[3].name, "Someone else...");
            tryVerify(() => findChild(login, "item3"));
            mouseClick(findChild(login, "item3"));
            compare([login.person, login.step], [0, "login"]);
            compare(findChild(login, "name").text, "Someone else");
            tryVerify(() => input().activeFocus);
            keyClick("m");
            compare(input().displayText, "m", "a login name is seen");
            compare(input().Accessible.name, "Username");
            compare(findChild(login, "asked").text, "Username", "it is asked for above the box");
            login.step = "password";
            tryVerify(() => input().displayText !== "m");
            compare(findChild(login, "name").text, "Someone else", "the typed name is not repeated");
            compare(findChild(login, "asked").text, "Password");
        }

        function test_trouble() {
            verify(!Trouble.words("refused", true).includes("username"));
            verify(Trouble.words("refused", false).includes("username"), "a typed one can be what is wrong");
            compare(Trouble.words("", true), undefined);
        }

        function test_nobody_to_choose() {
            login.people = [];
            login.person = 0;
            login.step = "login";
            wait(50);
            verify(!findChild(login, "other").visible);
            keyClick(Qt.Key_Escape);
            compare(lists.count, 0);
        }

        function test_sessions() {
            const button = findChild(login, "session");
            mouseClick(button);
            tryVerify(() => menu.visible && menu.activeFocus);
            const at = button.mapToItem(login, 0, 0);
            compare(Math.round(menu.x), Math.round(at.x));
            verify(menu.y > at.y);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(login.session, "gnome");
            tryVerify(() => !menu.visible && input().activeFocus);
        }

        function test_power() {
            mouseClick(findChild(login, "power"));
            tryVerify(() => menu.activeFocus);
            compare(login.powers.map(one => one.enabled), [true, true, false]);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(powers.signalArguments[0][0], "reboot");
        }

        function test_power_by_keys() {
            for (let presses = 0; presses < 3; presses++)
                keyClick(Qt.Key_Tab);
            verify(findChild(login, "power").activeFocus);
            keyClick(Qt.Key_Space);
            tryVerify(() => menu.activeFocus);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(powers.signalArguments.map(one => one[0]), ["suspend"]);
            compare(accepts.count, 0);
        }

        function test_a_click_beside_a_menu_closes_it() {
            mouseClick(findChild(login, "power"));
            tryVerify(() => menu.visible);
            mouseClick(login, 5, 5);
            verify(!menu.visible);
            tryVerify(() => input().activeFocus);
        }

        function test_question_data() {
            return [{ tag: "yes", key: Qt.Key_Return, yes: true }, { tag: "no", key: Qt.Key_Escape, yes: false }];
        }

        function test_question(row) {
            login.wanted = "poweroff";
            tryVerify(() => findChild(login, "yes")?.activeFocus);
            compare(findChild(login, "question").text, "Shut down the computer now?");
            keyClick(row.key);
            compare(answers.signalArguments.map(one => one[0]), [row.yes]);
            compare(accepts.count, 0);
        }

        function test_a_deleted_password_does_not_come_back() {
            for (const letter of "abc")
                keyClick(letter);
            for (let left = 0; left < 3; left++)
                keyClick(Qt.Key_Backspace);
            // The other box is there at once, before anything else is said about it.
            const box = input();
            login.person = 0;
            login.step = "login";
            tryVerify(() => input()?.activeFocus && input() !== box);
            keyClick("z", Qt.ControlModifier);
            compare([login.typed, input().displayText], ["", ""]);
            login.step = "password";
            tryVerify(() => input()?.activeFocus);
            keyClick("z", Qt.ControlModifier);
            compare(login.typed, "");
        }

        function test_back_to_the_login_name_that_was_typed() {
            login.person = 0;
            wait(50);
            keyClick(Qt.Key_Escape);
            compare(login.step, "login");
            tryVerify(() => input()?.activeFocus);
            keyClick(Qt.Key_Escape);
            compare(login.step, "person");
            login.people = [];
            login.step = "password";
            wait(50);
            verify(findChild(login, "other").visible, "also when there is no list");
        }

        function test_a_person_with_the_name_of_the_last_line() {
            login.people = [{ id: 1, name: "Someone else..." }, { id: 2, name: "SOMEONE  ELSE (2)" }, { id: 3, name: "Åsa Berg" }];
            login.step = "person";
            tryVerify(() => findChild(login, "people")?.activeFocus);
            const list = findChild(login, "people");
            compare(list.items.map(one => one.value), ["3", "0"]);
            compare(list.parting, 1);
        }

        function test_a_slow_check_data() {
            return [{ tag: "key" }, { tag: "mouse" }];
        }

        function test_a_slow_check(row) {
            login.checking = true;
            login.ready = false;
            const button = findChild(login, "unlock");
            verify(!button.enabled);
            mouseClick(findChild(login, "power"));
            tryVerify(() => menu.visible, 1000, "the computer can be shut down meanwhile");
            login.open = "";
            tryCompare(button, "text", "Cancel", 1000);
            verify(button.enabled);
            if (row.tag === "mouse")
                mouseClick(button);
            else
                keyClick(Qt.Key_Escape);
            compare([stops.count, accepts.count], [1, 0]);
            login.checking = false;
            compare(button.text, "Log in");
            login.checking = true;
            compare(button.text, "Log in", "the next check has its time too");
        }

        function test_room_data() {
            // A screen of 1280 x 720 pixels, whole and at the scales that Hyprland can choose for it.
            return [{ tag: "scale 1", high: 720, size: 14 }, { tag: "scale 1, large text", high: 720, size: 20 },
                { tag: "scale 1.25", high: 576, size: 14 }, { tag: "scale 1.25, large text", high: 576, size: 20 },
                { tag: "scale 1.5", high: 480, size: 14 }, { tag: "scale 1.5, large text", high: 480, size: 20 }];
        }

        function test_room(row) {
            const before = [scene.height, Theme.fontSize];
            scene.height = row.high;
            Theme.fontSize = row.size;
            login.people = Array.from({ length: 30 }, (_, at) => ({ id: at + 1, name: "Person " + at }));
            login.step = "person";
            tryVerify(() => findChild(login, "people")?.activeFocus);
            wait(50);
            const dialog = findChild(login, "dialog"), list = findChild(login, "people"), power = findChild(login, "power");
            verify(dialog.y >= 0, "the title is on the screen: " + dialog.y);
            verify(power.mapToItem(scene, 0, power.height).y <= row.high, "and Power");
            verify(list.height >= 2 * list.rowHeight);
            keyClick(Qt.Key_Up);
            list.positionViewAtEnd();
            tryVerify(() => findChild(login, "item30"), 1000, "the last line can be reached");
            login.step = "password";
            login.person = 1;
            wait(50);
            verify(dialog.y >= 0, "the title is on the screen with the box: " + dialog.y);
            verify(power.mapToItem(scene, 0, power.height).y <= row.high, "and Power");
            [scene.height, Theme.fontSize] = before;
        }

        function test_not_ready() {
            login.ready = false;
            keyClick("a");
            mouseClick(findChild(login, "power"));
            compare([login.typed, login.open], ["", ""]);
            login.ready = true;
            wait(50);
            keyClick("a");
            compare(login.typed, "a", "the keyboard comes back");
        }
    }
}
