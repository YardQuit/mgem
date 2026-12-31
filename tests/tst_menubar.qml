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
        onBackgroundClicked: (program, button) => scene.log.push("program " + program.key + " " + button)
        onBackgroundTurned: (program, delta, sideways) => scene.log.push(`turned ${program.key} ${delta} ${sideways}`)
        onBackgroundListRequested: scene.log.push("list")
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

        function test_what_leads() {
            const place = findChild(bar, "workspace1").mapToItem(bar, 0, 0).x;
            bar.leading = [{ id: "notices", icon: "mgem-bell-symbolic", text: "", spoken: "Notices" }];
            const bell = findChild(bar, "cell-notices");
            waitForPolish(bar.Window.window);
            verify(bell.mapToItem(bar, 0, 0).x < findChild(bar, "workspace1").mapToItem(bar, 0, 0).x);
            compare(findChild(bar, "workspace1").mapToItem(bar, 0, 0).x, place, "the others keep their place");
            compare(bell.Accessible.name, "Notices");
            mouseClick(bell);
            compare(scene.log, ["click notices"]);
            bar.leading = [];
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

        // The stone stands for the desk's menu, which keeps its name and a target as wide as a word's.
        function test_the_stone() {
            const desk = findChild(bar, "menu0"), icon = desk.children.find(child => child.name === "mgem-symbolic");
            verify(icon.visible);
            compare(desk.Accessible.name, "Desk");
            compare(desk.Accessible.role, Accessible.MenuItem);
            verify(!desk.children.some(child => child.text === "Desk"), "no word");
            verify(desk.width >= 30, desk.width);
            compare(String(icon.ink), String(Theme.ink));
            compare(findChild(bar, "menu1").text, "File");
            mouseClick(desk, desk.width - 2, 5);
            compare(scene.log.join(), "menu0 menu0");
            compare(String(icon.ink), String(Theme.paper), "turned with its menu");
            for (const size of [10, 20]) {
                Theme.barFontSize = size;
                waitForPolish(bar.Window.window);
                verify(icon.size <= bar.lineHeight && desk.width >= 30, size);
            }
            Theme.barFontSize = Qt.binding(() => Theme.fontSize);
        }

        function test_the_word() {
            const desk = findChild(bar, "menu0"), icon = desk.children.find(child => child.name === "mgem-symbolic");
            bar.deskWord = true;
            compare(desk.text, "Desk");
            verify(!icon?.visible, "no stone beside it");
            compare(desk.Accessible.name, "Desk");
            mouseClick(desk);
            // Another menu is open: the pointer asks for this one as it comes, and the click once more.
            compare(scene.log.join(), "menu0 menu0");
            bar.deskWord = false;
            compare(desk.text, "");
            compare(desk.icon, "mgem-symbolic");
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

        function pressed(item, change) {
            waitForPolish(bar.Window.window);
            scene.log = [];
            mousePress(item, item.width - 4, 10);
            change();
            waitForPolish(bar.Window.window);
            mouseRelease(item, item.width - 4, 10);
            return scene.log.join();
        }

        // Texts such as how far a copy is change while the button is down.
        function test_a_press_holds_while_texts_change() {
            const cells = bar.cells, workspaces = bar.workspaces;
            const texts = (doing, volume) => [{ id: "doing", text: doing }, { id: "volume", text: volume },
                { id: "clock", text: "10:36" }];
            bar.cells = texts("Copying 45 %", "40%");
            compare(pressed(findChild(bar, "cell-doing"), () => bar.cells = texts("Copying 46 %", "45%")), "click doing");
            compare(pressed(findChild(bar, "cell-volume"), () => bar.cells = texts("", "45%")), "click volume",
                "also when another goes");
            compare(findChild(bar, "cell-doing"), null);
            compare(pressed(findChild(bar, "workspace2"), () => bar.workspaces = [{ name: "1", active: false },
                { name: "2", active: true }]), "workspace 2");
            bar.cells = cells;
            bar.workspaces = workspaces;
        }

        // The menu of the bell hangs from it, and goes with it.
        function test_the_bell_stays_the_same() {
            const told = unread => [{ id: "notices", icon: "mgem-bell-symbolic", text: "", spoken: unread + " unread" }];
            bar.leading = told(1);
            const bell = findChild(bar, "cell-notices");
            bar.leading = told(2);
            waitForPolish(bar.Window.window);
            compare(findChild(bar, "cell-notices"), bell);
            compare(bell.Accessible.name, "2 unread");
            bar.leading = [];
        }

        function programs(count) {
            return Array.from({ length: count }, (_, i) => ({ number: i + 1, key: "p" + i, name: "Program " + i, place: "bar",
                passive: false, attention: i === 1, sign: { drawing: "", picture: "" } }));
        }

        function test_background() {
            const workspace = findChild(bar, "workspace1"), place = workspace.mapToItem(bar, 0, 0).x;
            compare(findChild(bar, "background0"), null);
            verify(!findChild(bar, "background-more").visible, "nothing is there for none");
            bar.background = programs(6);
            waitForPolish(bar.Window.window);
            compare(workspace.mapToItem(bar, 0, 0).x, place, "the workspaces stay");
            verify(findChild(bar, "background3") && !findChild(bar, "background4"));
            compare(bar.backgroundRest.map(one => one.key), ["p4", "p5"]);
            const one = findChild(bar, "background1");
            verify(one.mapToItem(bar, one.width, 0).x < place);
            compare(one.Accessible.name, "Program 1 wants attention");
            mouseClick(one);
            mouseClick(one, 5, 5, Qt.RightButton);
            mouseClick(one, 5, 5, Qt.MiddleButton);
            mouseWheel(one, 5, 5, 0, -120);
            mouseWheel(one, 5, 5, 120, 0);
            mouseClick(findChild(bar, "background-more"));
            compare(scene.log.join(), "program p1 1,program p1 2,program p1 4,turned p1 -120 false,turned p1 120 true,list");
            bar.openBackground = 2;
            verify(one.lit);
            bar.openBackground = null;
            bar.background = [];
        }

        function test_background_gives_way_to_menus() {
            const menus = Array.from(bar.menus);
            bar.background = programs(4);
            bar.menus = ["Desk", "File", "Edit", "A very long name", "Another long name", "And one more"];
            waitForPolish(bar.Window.window);
            const names = findChild(bar, "menu5"), shown = bar.background.length - bar.backgroundRest.length;
            verify(shown < 4, "fewer are shown");
            verify(findChild(bar, "background-more").mapToItem(bar, 0, 0).x > names.mapToItem(bar, names.width, 0).x);
            bar.menus = menus;
            tryVerify(() => bar.backgroundRest.length === 0);
            bar.background = [];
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
