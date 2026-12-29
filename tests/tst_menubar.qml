// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Shell
import Mgem.Toolkit

Item {
    id: scene
    width: 900
    height: 200

    property list<string> log: []

    MenuBar {
        id: bar
        width: parent.width
        height: implicitHeight
        menus: ["Desk", "File", "View"]
        workspaces: [{ name: "1", active: true }, { name: "2", active: false }]
        cells: [{ id: "volume", icon: "audio-volume-low", text: "40%", spoken: "Volume 40%" }, { id: "battery", text: "" }, { id: "clock", text: "10:36" }]
        onMenuRequested: (index, item) => {
            scene.log.push("menu" + index + " " + item.objectName);
            open = index;
        }
        onWorkspaceRequested: name => scene.log.push("workspace " + name)
        onCellRightClicked: id => scene.log.push("right " + id)
        onCellClicked: id => scene.log.push("click " + id)
        onCellTurned: (id, steps) => scene.log.push("turn " + id + " " + steps)
    }

    TestCase {
        name: "MenuBar"
        when: windowShown

        function init() {
            waitForPolish(bar.Window.window);
            mouseMove(scene, 450, 150);
            bar.open = -1;
            scene.log = [];
        }

        function test_edge() {
            const edge = findChild(bar, "edge"), paper = Theme.paper, ink = Theme.ink;
            compare(edge.color, ink);
            Theme.paper = "#151916";
            Theme.ink = "#e6ebe7";
            compare(edge.color, "#000000", "no light line under a dark bar");
            Theme.paper = paper;
            Theme.ink = ink;
        }

        function test_a_font_of_its_own() {
            const height = bar.implicitHeight, size = Theme.barFontSize, family = Theme.barFontFamily;
            const clock = findChild(bar, "cell-clock"), width = clock.implicitWidth;
            Theme.barFontSize = 20;
            Theme.barFontFamily = "Noto Sans";
            compare(bar.implicitHeight, 34);
            const label = findChild(bar, "cell-clock").children.find(child => child.text === "10:36");
            compare([label.font.family, label.font.pixelSize], ["Noto Sans", 20]);
            compare(Theme.fontSize, 14, "windows keep theirs");
            Theme.barFontSize = size;
            Theme.barFontFamily = family;
            compare(bar.implicitHeight, height);
        }

        function test_menus() {
            const file = findChild(bar, "menu1");
            mouseMove(file);
            compare(scene.log.length, 0, "the pointer alone opens nothing");
            mousePress(file);
            compare(scene.log.join(), "menu1 menu1");
            verify(file.lit);
            mouseRelease(file);
            mouseMove(findChild(bar, "menu2"));
            compare(scene.log.join(), "menu1 menu1,menu2 menu2", "with one open it does");
            compare(bar.titleAt(0), findChild(bar, "menu0"));
        }

        function test_right_side() {
            verify(findChild(bar, "workspace1").lit);
            mouseClick(findChild(bar, "workspace2"));
            const volume = findChild(bar, "cell-volume");
            mouseClick(volume);
            mouseClick(volume, 5, 5, Qt.RightButton);
            mouseWheel(volume, 5, 5, 0, -240);
            compare(scene.log.join(), "workspace 2,click volume,right volume,turn volume -2");
            compare(findChild(bar, "cell-battery"), null);
            verify(!volume.lit);
            bar.openCell = "volume";
            verify(volume.lit, "while its slider is open");
            bar.openCell = "";
        }

        function test_icon_of_a_text() {
            const cells = bar.cells, wide = findChild(bar, "cell-volume");
            compare(wide.Accessible.name, "Volume 40%");
            compare(findChild(bar, "cell-clock").Accessible.name, "10:36");
            const width = wide.width;
            bar.cells = [{ id: "volume", icon: "audio-volume-muted", text: "", spoken: "Muted" }];
            const muted = findChild(bar, "cell-volume");
            verify(muted, "an icon alone is shown");
            verify(muted.width > 20 && muted.width < width);
            compare(muted.Accessible.name, "Muted");
            bar.cells = cells;
        }
    }
}
