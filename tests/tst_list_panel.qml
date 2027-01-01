// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit

Item {
    width: 400
    height: 300

    ListPanel {
        id: panel
        anchors.fill: parent
    }

    SignalSpy { id: acts; target: panel; signalName: "acted" }

    TestCase {
        name: "ListPanel"
        when: windowShown

        function init() {
            acts.clear();
        }

        function test_answer_presses_the_primary_button() {
            panel.actions = [{ id: "cancel", name: "Cancel" }, { id: "go", name: "Go on", primary: true }];
            panel.answer();
            compare(acts.count, 1);
            compare(acts.signalArguments[0][0], "go");
        }

        function test_but_not_one_that_is_off_or_held() {
            panel.actions = [{ id: "go", name: "Go on", primary: true, off: true }];
            panel.answer();
            panel.actions = [{ id: "go", name: "Go on", primary: true }];
            panel.hold();
            panel.answer();
            compare(acts.count, 0);
            tryVerify(() => { panel.answer(); return acts.count > 0; }, 2000);
        }
    }
}
