// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Login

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
        onListRequested: step = "person"
        onSessionPicked: id => session = id
    }

    SignalSpy { id: accepts; target: login; signalName: "accepted" }
    SignalSpy { id: lists; target: login; signalName: "listRequested" }
    SignalSpy { id: powers; target: login; signalName: "powerPicked" }
    SignalSpy { id: answers; target: login; signalName: "answered" }

    TestCase {
        name: "Login"
        when: windowShown

        readonly property var input: findChild(login, "input")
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
            login.person = 2;
            login.step = "password";
            wait(50);
            for (const spy of [accepts, lists, powers, answers])
                spy.clear();
        }

        function test_password() {
            compare(findChild(login, "name").text, "<b>Erik</b>");
            compare(findChild(login, "name").textFormat, Text.PlainText);
            keyClick("a");
            compare(login.typed, "a", "the box has the keyboard");
            verify(input.displayText !== "a", "it is not shown");
            // Qt keeps the name of a box for a password to itself.
            compare(input.parent.label, "Password");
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
            tryVerify(() => input.activeFocus);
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

        function test_someone_else() {
            login.step = "person";
            tryVerify(() => findChild(login, "people")?.activeFocus);
            compare(findChild(login, "people").items[3].name, "Someone else...");
            tryVerify(() => findChild(login, "item3"));
            mouseClick(findChild(login, "item3"));
            compare([login.person, login.step], [0, "login"]);
            compare(findChild(login, "name").text, "Someone else");
            tryVerify(() => input.activeFocus);
            keyClick("m");
            compare(input.displayText, "m", "a login name is seen");
            compare(input.Accessible.name, "Login name");
            login.step = "password";
            tryVerify(() => input.displayText !== "m");
            compare(findChild(login, "name").text, "Someone else", "the typed name is not repeated");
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
            tryVerify(() => !menu.visible && input.activeFocus);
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
            tryVerify(() => input.activeFocus);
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
