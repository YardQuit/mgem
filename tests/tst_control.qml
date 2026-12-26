// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Control
import Mgem.Settings
import Mgem.Toolkit

Item {
    id: scene
    width: 520
    height: 900

    property var asked: ({})
    property string font: ""

    Slider { id: slider; width: 218; to: 20; onMoved: value => slider.value = value }

    Panel {
        id: panel
        y: 40
        width: 500
        height: implicitHeight
        themes: ["mono", "night"].map(id => Object.assign({ id: id }, Look.theme("{}", false).values))
        onChanged: changes => {
            scene.asked = changes;
            values = Object.assign({}, values, changes);
        }
    }

    FontList {
        id: fonts
        y: 700
        width: 400
        height: 200
        fonts: ["Alpha", "Beta", "Gamma"]
        font: "Beta"
        onChosen: name => scene.font = name
    }

    SignalSpy { id: saves; target: panel; signalName: "saved" }
    SignalSpy { id: cancels; target: panel; signalName: "cancelled" }
    SignalSpy { id: fontAsks; target: panel; signalName: "fontRequested" }

    TestCase {
        name: "Control"
        when: windowShown

        function init() {
            slider.value = 10;
            scene.asked = {};
            panel.values = Look.settings("{}").values;
        }

        function test_slider_keys() {
            slider.forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(slider.value, 11);
            keyClick(Qt.Key_End);
            compare(slider.value, 20);
            keyClick(Qt.Key_Right);
            compare(slider.value, 20);
            keyClick(Qt.Key_Home);
            compare(slider.value, 0);
        }

        function test_slider_mouse() {
            // 200 units of room for 20 steps, with a knob of 18.
            mouseClick(slider, 9 + 150, 12);
            compare(slider.value, 15);
            mousePress(slider, 9 + 155, 12);
            compare(slider.value, 15, "taking hold beside the middle moves nothing");
            mouseMove(slider, 9 + 105, 12);
            compare(slider.value, 10);
            mouseMove(slider, 900, 12);
            compare(slider.value, 20);
            mouseRelease(slider, 900, 12);
        }

        function test_theme() {
            mouseClick(findChild(panel, "theme-night"));
            compare(scene.asked, { theme: "night" });
            verify(findChild(panel, "theme-night").chosen);
            verify(!findChild(panel, "theme-mono").chosen);
        }

        function test_dark() {
            mouseClick(findChild(panel, "dark"));
            compare(scene.asked, { dark: true });
            verify(findChild(panel, "dark").checked);
            verify(!findChild(panel, "light").checked);
            mouseClick(findChild(panel, "light"));
            compare(scene.asked, { dark: false });
        }

        function test_sheets() {
            mouseClick(findChild(panel, "sheets3"));
            compare(scene.asked, { sheets: 3 });
            verify(findChild(panel, "sheets3").checked);
        }

        function test_title_bars_and_frame() {
            mouseClick(findChild(panel, "gridTitles"));
            compare(scene.asked, { gridTitles: false });
            verify(!findChild(panel, "gridTitles").checked);
            verify(findChild(panel, "stripTitles").checked);
            mouseClick(findChild(panel, "activeFrame"));
            compare(scene.asked, { activeFrame: false });
            verify(findChild(panel, "frame-theme").chosen);
            mouseClick(findChild(panel, "frame-ink"));
            compare(scene.asked, { frameColour: "ink" });
            verify(!findChild(panel, "frame-theme").chosen);
        }

        function test_frame_colours_are_allowed() {
            for (const name of ["theme", "ink", "#2f6bff", "#d6336c", "#f2b705"]) {
                mouseClick(findChild(panel, "frame-" + name));
                compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0, name);
            }
        }

        function test_sliders_know_their_limits_data() {
            return ["fontSize", "corners", "shadow", "gap", "frameWidth"].map(name => ({ tag: name }));
        }

        function test_sliders_know_their_limits(row) {
            findChild(panel, row.tag).forceActiveFocus();
            keyClick(Qt.Key_End);
            const most = scene.asked[row.tag];
            compare(Look.settings(JSON.stringify({ [row.tag]: most })).problems.length, 0);
            compare(Look.settings(JSON.stringify({ [row.tag]: most + 1 })).problems.length, 1);
        }

        function test_notice() {
            const before = panel.implicitHeight, notice = findChild(panel, "notice");
            verify(!notice.visible);
            panel.notice = "The file has a mistake in it and is left as it is.";
            verify(notice.visible);
            tryVerify(() => panel.implicitHeight > before);
            panel.notice = "";
        }

        function test_buttons() {
            mouseClick(findChild(panel, "save"));
            mouseClick(findChild(panel, "cancel"));
            mouseClick(findChild(panel, "font"));
            compare([saves.count, cancels.count, fontAsks.count], [1, 1, 1]);
        }

        function test_fonts() {
            fonts.showCurrent();
            compare(fonts.currentIndex, 1);
            keyClick(Qt.Key_Down);
            compare(scene.font, "", "moving through the list changes nothing yet");
            keyClick(Qt.Key_Return);
            compare(scene.font, "Gamma");
            mouseClick(findChild(fonts, "font0"));
            compare(scene.font, "Alpha");
        }
    }
}
