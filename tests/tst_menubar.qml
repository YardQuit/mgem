// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Settings
import Mgem.Shell
import Mgem.Toolkit
import "../qml/Mgem/Shell/BarRules.js" as BarRules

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

    Component {
        id: made
        Item {
            required property string name
            objectName: "applet-" + name
            width: 30
            height: 28
        }
    }

    // Applets as they are made elsewhere: a drawing with even room around it and a mouse area that fills it, and one
    // that paints itself.
    Component {
        id: roomy
        Item {
            required property string name
            property int clicks: 0
            objectName: "applet-" + name
            implicitWidth: drawing.width + (name === "wide" ? 40 : 4)
            width: implicitWidth
            height: 28
            Item { id: drawing; objectName: "drawing"; anchors.centerIn: parent; width: 16; height: 16 }
            MouseArea { anchors.fill: parent; onClicked: parent.clicks++ }
        }
    }

    // Applets that the bar cannot read: one with its drawing at a side, one that fills itself but for a margin, one
    // with a hidden child besides its drawing, and one whose centred drawing is as wide as it lets it be.
    Component {
        id: aside
        Item {
            required property string name
            objectName: "applet-" + name
            implicitWidth: 80
            height: 28
            Item { x: 2; width: 16; height: 16 }
        }
    }

    Component {
        id: margined
        Item {
            required property string name
            objectName: "applet-" + name
            implicitWidth: 60
            height: 28
            Item { objectName: "drawing"; anchors.fill: parent; anchors.margins: 2 }
        }
    }

    Component {
        id: hiding
        Item {
            required property string name
            objectName: "applet-" + name
            implicitWidth: 30
            height: 28
            Item { anchors.centerIn: parent; width: 16; height: 16 }
            Item { visible: false; width: 8; height: 8 }
        }
    }

    Component {
        id: following
        Item {
            required property string name
            objectName: "applet-" + name
            implicitWidth: 30
            height: 28
            Item { objectName: "drawing"; anchors.centerIn: parent; width: parent.width - 4; height: 16 }
        }
    }

    // What Applets makes, around an applet that says one width whatever it draws.
    Component {
        id: wrapped
        Item {
            id: wrapper
            required property string name
            readonly property Item loaded: inner
            objectName: "applet-" + name
            width: inner.width
            height: 28
            Item {
                id: inner
                width: 60
                implicitWidth: 60
                height: 28
                Item { objectName: "drawing"; anchors.centerIn: parent; width: 16; height: 16 }
                MouseArea { anchors.fill: parent }
            }
        }
    }

    Component {
        id: painted
        Rectangle {
            required property string name
            objectName: "applet-" + name
            width: 30
            height: 28
            color: "red"
            Item { width: 10; height: 10; x: 10 }
        }
    }

    TestCase {
        name: "MenuNames"

        function test_a_menu_by_the_letter_of_its_name_data() {
            const names = ["Desk", "File", "Format", "View"];
            return [{ tag: "one", names: names, from: 0, letter: "v", found: 3 },
                { tag: "the next with it", names: names, from: 1, letter: "f", found: 2 },
                { tag: "and around", names: names, from: 2, letter: "f", found: 1 },
                { tag: "itself", names: names, from: 0, letter: "d", found: 0 },
                { tag: "none", names: names, from: 0, letter: "x", found: -1 }];
        }

        function test_a_menu_by_the_letter_of_its_name(row) {
            compare(BarRules.named(row.names, row.from, row.letter), row.found);
        }
    }

    TestCase {
        name: "MenuNames"

        function test_a_menu_by_the_letter_of_its_name_data() {
            const names = ["Desk", "File", "Format", "View"];
            return [{ tag: "one", names: names, from: 0, letter: "v", found: 3 },
                { tag: "the next with it", names: names, from: 1, letter: "f", found: 2 },
                { tag: "and around", names: names, from: 2, letter: "f", found: 1 },
                { tag: "itself", names: names, from: 0, letter: "d", found: 0 },
                { tag: "none", names: names, from: 0, letter: "x", found: -1 }];
        }

        function test_a_menu_by_the_letter_of_its_name(row) {
            compare(BarRules.named(row.names, row.from, row.letter), row.found);
        }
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

        function test_what_comes_and_goes() {
            const place = findChild(bar, "workspace1").mapToItem(bar, 0, 0).x, cells = bar.cells;
            bar.cells = [{ id: "notices", icon: "mgem-bell-symbolic", text: "", spoken: "Notices" },
                { id: "doing", text: "Copying" }].concat(cells);
            const bell = findChild(bar, "cell-notices"), doing = findChild(bar, "cell-doing");
            waitForPolish(bar.Window.window);
            verify(bell.mapToItem(bar, 0, 0).x < findChild(bar, "workspace1").mapToItem(bar, 0, 0).x);
            verify(doing.mapToItem(bar, 0, 0).x < bell.mapToItem(bar, 0, 0).x, "what is going on is at the inner end");
            compare(findChild(bar, "workspace1").mapToItem(bar, 0, 0).x, place, "the others keep their place");
            compare(bell.Accessible.name, "Notices");
            mouseClick(bell);
            compare(scene.log, ["click notices"]);
            bar.cells = cells;
        }

        function test_what_is_shared() {
            const one = { number: 1, who: "org.a.B", what: "Screen: DP-1", since: 1798800000 };
            compare(BarRules.shared(JSON.stringify([one])), [one]);
            compare(BarRules.shared("[]"), []);
            for (const line of ["", "null", "{}", "[1]", "[null]", JSON.stringify([one, Object.assign({}, one, { number: 0 })]),
                    JSON.stringify([Object.assign({}, one, { who: 1 })])])
                compare(BarRules.shared(line), null, line);
        }

        // Another program that connects can add something, but hides nothing.
        function test_what_is_shared_by_several() {
            const first = { number: 1, who: "org.a.B", what: "Screen: DP-1", since: 1798800000 };
            const later = { number: 2, who: "org.a.C", what: "Window: one", since: 1798800009 };
            const own = {}, stranger = {};
            const called = all => all.map(one => one.what + (one.from === own ? "" : ", stranger"));
            let all = BarRules.sharedWith([], own, [first, later]);
            compare(called(all), ["Screen: DP-1", "Window: one"]);
            all = BarRules.sharedWith(all, stranger, []);
            compare(called(all), ["Screen: DP-1", "Window: one"]);
            all = BarRules.sharedWith(all, stranger, [Object.assign({}, first, { what: "x", since: 1798800005 })]);
            compare(called(all), ["Screen: DP-1", "x, stranger", "Window: one"]);
            all = BarRules.sharedWith(all, own, [later]);
            compare(called(all), ["x, stranger", "Window: one"]);
            compare(called(BarRules.sharedWith(all, stranger, [])), ["Window: one"]);
            compare(BarRules.sharedWith(all.slice(1), own, []), []);
        }

        // Nobody is recorded or seen by others without seeing it, whatever the settings and however little room there is.
        function test_what_is_always_shown_data() {
            return [{ tag: "recording", icon: "media-record-symbolic", text: "0:12", spoken: "Stop recording, 0:12" },
                { tag: "sharing", icon: "mgem-screen-symbolic", text: "Stop sharing", spoken: "Stop sharing" }];
        }
        function test_what_is_always_shown(row) {
            const cells = bar.cells, width = bar.width, zones = bar.zones;
            bar.cells = [Object.assign({ id: row.tag }, row), { id: "doing", text: "Copying" }].concat(cells);
            const sign = findChild(bar, "cell-" + row.tag);
            waitForPolish(bar.Window.window);
            verify(sign.mapToItem(bar, 0, 0).x < findChild(bar, "cell-doing").mapToItem(bar, 0, 0).x);
            compare(sign.Accessible.name, row.spoken);
            mouseClick(sign);
            compare(scene.log, ["click " + row.tag]);
            bar.zones = { left: [], centre: [], right: [] };
            waitForPolish(bar.Window.window);
            verify(findChild(bar, "cell-" + row.tag).visible, "with nothing in the bar");
            bar.zones = zones;
            for (let narrow = width; narrow >= 200; narrow -= 20) {
                bar.width = narrow;
                waitForPolish(bar.Window.window);
                const shown = findChild(bar, "cell-" + row.tag), x = shown.mapToItem(bar, 0, 0).x;
                verify(shown.visible && x >= 0 && x + shown.width <= narrow, `at ${narrow}`);
            }
            bar.width = width;
            bar.cells = cells;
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
            bar.firstMenu = "name";
            compare(desk.text, "Desk");
            verify(!icon?.visible, "no stone beside it");
            compare(desk.Accessible.name, "Desk");
            mouseClick(desk);
            // Another menu is open: the pointer asks for this one as it comes, and the click once more.
            compare(scene.log.join(), "menu0 menu0");
            const word = desk.width;
            bar.firstMenu = "both";
            compare(desk.text, "Desk");
            compare(desk.icon, "mgem-symbolic");
            waitForPolish(bar.Window.window);
            const both = desk.width, name = desk.children.find(child => child.text === "Desk");
            verify(icon.visible && name.x > icon.x + icon.size && name.x + name.width <= both, "side by side");
            compare(findChild(bar, "menu1").x, both, "the next menu begins after them");
            bar.firstMenu = "logo";
            verify(desk.width < both && word < both);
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
            bar.cells = told(1);
            const bell = findChild(bar, "cell-notices");
            bar.cells = told(2);
            waitForPolish(bar.Window.window);
            compare(findChild(bar, "cell-notices"), bell);
            compare(bell.Accessible.name, "2 unread");
            bar.cells = [];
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

        readonly property var texts: [{ id: "notices", icon: "mgem-bell-symbolic", text: "" },
            { id: "windows", icon: "mgem-windows-symbolic", text: "3" }, { id: "vpn", text: "VPN" },
            { id: "layout", text: "se" }, { id: "volume", text: "40%" }, { id: "battery", text: "85%" },
            { id: "awake", text: "Awake" }, { id: "clock", text: "Wed 30 Dec 23:25" }]

        function arranged(zones) {
            bar.zones = Object.assign({ left: [], centre: [], right: [] }, zones);
            waitForPolish(bar.Window.window);
        }

        function start(item) {
            return item.mapToItem(bar, 0, 0).x;
        }

        function end(item) {
            return item.mapToItem(bar, item.width, 0).x;
        }

        // Everything that takes room in the bar, from left to right.
        function shown(item) {
            const found = [];
            for (const child of (item ?? bar).children) {
                if (!child.visible)
                    continue;
                if (/^(menu|cell-|workspace|background|applet-|gap)/.test(child.objectName) && child.width > 0)
                    found.push(child);
                else
                    found.push(...shown(child));
            }
            return item ? found : found.sort((one, other) => start(one) - start(other));
        }

        function names(item) {
            return shown(item).map(one => one.objectName);
        }

        // In the order of the items, which the keyboard and screen readers go by.
        function inOrder(item) {
            const found = [];
            for (const child of (item ?? bar).children) {
                if (!child.visible)
                    continue;
                if (/^(menu|cell-|workspace|background|applet-|gap)/.test(child.objectName) && child.width > 0)
                    found.push(child.objectName);
                else
                    found.push(...inOrder(child));
            }
            return found;
        }

        function apart(said) {
            const all = shown();
            for (let place = 1; place < all.length; place++)
                verify(end(all[place - 1]) <= start(all[place]) + 0.5,
                    `${said}: ${all[place - 1].objectName} lies over ${all[place].objectName}`);
            for (const one of all)
                verify(start(one) >= 0 && end(one) <= bar.width + 0.5, `${said}: ${one.objectName} is outside`);
        }

        function fill() {
            bar.applet = made;
            bar.cells = texts;
            bar.background = programs(3);
        }

        function cleanup() {
            bar.applet = null;
            bar.width = scene.width;
            bar.menus = ["Desk", "File", "View"];
            bar.cells = [{ id: "volume", icon: "audio-volume-low", text: "40%", spoken: "Volume 40%" },
                { id: "battery", text: "" }, { id: "clock", text: "10:36" }];
            bar.background = [];
            bar.zones = Qt.binding(() => Look.barLayout(Look.settings("{}").values, []));
            Theme.barFontSize = Qt.binding(() => Theme.fontSize);
        }

        // Without settings the parts stand at the right, at the same pixels as before there were zones.
        function test_the_usual_places() {
            fill();
            arranged(Look.barLayout(Look.settings("{}").values, ["one", "two"]));
            compare(names(), ["menu0", "menu1", "menu2", "background0", "background1", "background2", "cell-notices",
                "cell-windows", "workspace1", "workspace2", "applet-one", "applet-two", "cell-awake", "cell-vpn", "cell-layout",
                "cell-volume", "cell-battery", "cell-clock"]);
            const all = shown(), gaps = all.slice(4).map((one, place) => start(one) - end(all[place + 3]));
            compare(end(all[all.length - 1]), bar.width - 8);
            // An applet that keeps no room of its own stands in the middle of its part.
            compare(gaps, [0, 0, 0, 0, 0, 0, 8, 16, 8, 0, 0, 0, 0, 0], "one can be clicked up to the next");
        }

        // Where what an item draws begins and ends in the bar.
        function seen(item) {
            if (item.objectName.startsWith("applet-")) {
                const drawing = findChild(item, "drawing");
                return drawing ? [start(drawing), end(drawing)] : [start(item), end(item)];
            }
            const drawn = [], search = from => {
                for (const child of from.children)
                    if (child.visible && child.width > 0 && (child.text || child.sign !== undefined
                            || child.name !== undefined && child.size !== undefined
                            || child.preferredRendererType !== undefined))
                        drawn.push(child);
            };
            search(item);
            verify(drawn.length > 0, item.objectName);
            return [Math.min(...drawn.map(start)), Math.max(...drawn.map(end))];
        }

        function rooms() {
            const all = shown().filter(one => !one.objectName.startsWith("gap")).map(seen);
            // Those within a zone and between zones that meet, not what is left empty between the zones.
            return all.slice(1).map((one, place) => Math.round(one[0] - all[place][1])).filter(one => one < 100);
        }

        function test_the_same_room_everywhere_data() {
            return [{ tag: "12", size: 12 }, { tag: "14", size: 14 }, { tag: "20", size: 20 }];
        }

        function test_the_same_room_everywhere(row) {
            Theme.barFontSize = row.size;
            bar.width = 1600;
            bar.applet = roomy;
            bar.cells = texts;
            bar.background = programs(6);
            arranged({ left: ["workspaces", "applet:narrow"], centre: ["clock", "applet:wide"],
                right: ["background", "notices", "windows", "vpn", "layout", "volume", "battery"] });
            const found = rooms();
            // A label is as wide as its text rounded up.
            verify(found.every(one => Math.abs(one - 16) <= 1), found.join());
            const all = shown();
            compare(seen(all[0])[0], 16, "at the left edge");
            verify(Math.abs(bar.width - seen(all[all.length - 1])[1] - 16) <= 1, "and at the right one");
            for (const name of ["applet-narrow", "applet-wide"]) {
                const applet = findChild(bar, name);
                compare(applet.width, 32, name + " is as wide as its part, to be clicked up to its neighbours");
                applet.clicks = 0;
                mouseClick(applet, 1, 10);
                mouseClick(applet, applet.width - 1, 10);
                compare(applet.clicks, 2);
            }
        }

        function test_an_applet_that_paints_itself() {
            bar.applet = painted;
            bar.cells = texts;
            arranged({ right: ["vpn", "applet:red", "layout"] });
            const applet = findChild(bar, "applet-red");
            compare(applet.width, 30, "it keeps its width");
            compare(rooms().slice(-2).map(one => Math.abs(one - 16) <= 1), [true, true], rooms().join());
        }

        function test_an_applet_whose_size_changes() {
            bar.applet = roomy;
            bar.cells = texts;
            arranged({ right: ["vpn", "applet:one", "layout"] });
            const applet = findChild(bar, "applet-one"), drawing = findChild(bar, "drawing");
            drawing.width = 24;
            waitForPolish(bar.Window.window);
            compare(applet.width, 24 + 16);
            verify(rooms().slice(-2).every(one => Math.abs(one - 16) <= 1), rooms().join());
        }

        function test_gaps() {
            bar.cells = texts;
            const sign = 14 + 5;
            arranged({ left: ["gapa", "workspaces"], right: ["vpn", "gapb", "layout", "gapc", "gapd", "volume"] });
            compare(names().filter(name => name.startsWith("gap")), ["gapa", "gapb", "gapc", "gapd"]);
            const found = rooms().slice(-2);
            verify(Math.abs(found[0] - 16 - sign) <= 1 && Math.abs(found[1] - 16 - 2 * sign) <= 1, found.join());
            compare(seen(findChild(bar, "workspace1"))[0] - end(findChild(bar, "menu2")), sign + 8);
        }

        function test_gaps_beside_the_list_of_windows() {
            bar.cells = texts;
            const sign = 14 + 5, last = () => rooms().slice(-2);
            const near = (found, room) => verify(found.every(one => Math.abs(one - room) <= 1), found.join());
            arranged({ right: ["vpn", "gapa", "windows", "gapb", "layout"] });
            near(last(), 16 + sign);
            const item = findChild(bar, "cell-windows");
            near([seen(item)[0] - start(item), end(item) - seen(item)[1]], 8);
            // Left out of the bar, it leaves its two gaps side by side.
            arranged({ right: ["vpn", "gapa", "gapb", "layout"] });
            near(rooms().slice(-1), 16 + 2 * sign);
        }

        // A gap makes no room of its own beside what is not shown at the moment.
        function test_gaps_beside_what_is_not_shown() {
            const zones = right => {
                arranged({ right: right });
                return names().slice(3).map(name => name.replace("cell-", ""));
            };
            bar.cells = texts.filter(cell => cell.id !== "battery" && cell.id !== "awake");
            compare(zones(["vpn", "gapa", "battery", "gapb", "clock"]), ["vpn", "gapa", "clock"], "one, not two");
            compare(zones(["vpn", "gapa", "gapb", "battery", "gapc", "clock"]), ["vpn", "gapa", "gapb", "clock"],
                "the double one");
            compare(zones(["vpn", "gapa", "gapb", "clock"]), ["vpn", "gapa", "gapb", "clock"]);
            compare(zones(["vpn", "gapa", "battery", "gapb", "gapc", "clock"]), ["vpn", "gapb", "gapc", "clock"],
                "the longer of two");
            compare(zones(["vpn", "gapa", "battery"]), ["vpn"], "none at the end");
            compare(zones(["battery", "gapa", "vpn"]), ["vpn"], "nor at the start");
            compare(zones(["vpn", "battery", "gapa"]), ["vpn", "gapa"], "one that was put at the end stays");
            compare(zones(["gapa", "battery", "vpn"]), ["gapa", "vpn"]);
            compare(zones(["vpn", "gapa"]), ["vpn", "gapa"]);
            compare(zones(["battery", "gapa", "awake"]), []);
            compare(zones(["vpn", "gapa", "battery"]), ["vpn"]);
            bar.cells = texts;
            waitForPolish(bar.Window.window);
            compare(names().slice(3), ["cell-vpn", "gapa", "cell-battery"], "and it is back");
            // These two are in no zone, and are not missing when they have nothing to say.
            bar.cells = [{ id: "recording", text: "" }, { id: "doing", text: "" }].concat(texts);
            compare(zones(["gapa", "vpn"]), ["gapa", "vpn"]);
        }

        function test_gaps_give_way_first() {
            fill();
            arranged({ right: ["applet:one", "gapa", "vpn", "gapb", "layout", "clock"] });
            const gone = [];
            for (let width = 700; width >= 200; width -= 3) {
                bar.width = width;
                waitForPolish(bar.Window.window);
                apart(width);
                for (const name of ["gapa", "gapb", "applet-one"])
                    if (!names().includes(name) && !gone.includes(name))
                        gone.push(name);
            }
            compare(gone, ["gapb", "gapa", "applet-one"]);
        }

        // An applet that the bar cannot read keeps its width, and the room is around that.
        function kept(component, width) {
            bar.applet = component;
            bar.cells = texts;
            arranged({ right: ["vpn", "applet:one", "layout"] });
            const applet = findChild(bar, "applet-one");
            compare(applet.width, width);
            compare(applet.mapToItem(applet.parent, 0, 0).x, 8);
            compare(applet.parent.width, width + 16);
            return applet;
        }

        function test_an_applet_that_is_not_centred() {
            kept(aside, 80);
        }

        function test_an_applet_with_a_margin_to_fill() {
            const applet = kept(margined, 60);
            compare(findChild(applet, "drawing").width, 56, "and draws what it did");
        }

        function test_an_applet_with_a_hidden_child() {
            kept(hiding, 30);
        }

        function test_an_applet_that_follows_its_width() {
            const applet = kept(following, 30);
            compare(findChild(applet, "drawing").width, 26);
        }

        // As Applets has them, which hands the applet on as what it loaded.
        function test_an_applet_whose_drawing_grows() {
            bar.applet = wrapped;
            bar.cells = texts;
            arranged({ right: ["vpn", "applet:one", "layout"] });
            const drawing = findChild(bar, "drawing"), applet = drawing.parent;
            compare(applet.width, 32);
            drawing.width = 50;
            waitForPolish(bar.Window.window);
            compare(applet.width, 66);
            compare(findChild(bar, "applet-one").parent.width, 66);
            verify(findChild(bar, "applet-one").parent.clip, "nothing lies over the neighbours");
        }

        function test_three_zones() {
            fill();
            arranged({ left: ["workspaces", "applet:one"], centre: ["clock"], right: ["volume", "notices"] });
            compare(names(), ["menu0", "menu1", "menu2", "workspace1", "workspace2", "applet-one", "cell-clock",
                "cell-volume", "cell-notices"]);
            compare(inOrder(), names(), "the items stand in that order too");
            compare(start(findChild(bar, "workspace1")), end(findChild(bar, "menu2")));
            const clock = findChild(bar, "cell-clock");
            verify(Math.abs(start(clock) + clock.width / 2 - bar.width / 2) <= 1, "in the middle");
            compare(end(findChild(bar, "cell-notices")), bar.width - 8);
            compare(findChild(bar, "cell-battery"), null, "what is in no zone is not shown");
        }

        // What is moved is not made anew: an applet goes on as it was.
        function test_moving_keeps_the_parts() {
            fill();
            arranged({ right: ["applet:one", "volume", "clock"] });
            const applet = findChild(bar, "applet-one"), clock = findChild(bar, "cell-clock");
            arranged({ left: ["clock"], right: ["volume", "applet:one"] });
            compare(findChild(bar, "applet-one"), applet);
            compare(findChild(bar, "cell-clock"), clock);
            compare(inOrder(), ["menu0", "menu1", "menu2", "cell-clock", "cell-volume", "applet-one"]);
            arranged({ centre: ["applet:one", "clock"] });
            compare(findChild(bar, "applet-one"), applet);
            compare(inOrder(), ["menu0", "menu1", "menu2", "applet-one", "cell-clock"]);
        }

        function test_the_centre_moves_aside() {
            fill();
            arranged({ centre: ["clock"], right: ["volume"] });
            bar.menus = ["Desk", "File", "Edit", "A very long name", "Another long name", "And one more"];
            waitForPolish(bar.Window.window);
            const clock = findChild(bar, "cell-clock");
            compare(start(clock), end(findChild(bar, "menu5")), "after the menus");
            verify(start(clock) > bar.width / 2 - clock.width / 2);
            apart("centre");
            bar.menus = ["Desk"];
            arranged({ centre: ["clock"], right: ["volume", "battery", "vpn", "layout", "awake", "workspaces"] });
            bar.width = 420;
            waitForPolish(bar.Window.window);
            compare(end(clock), start(findChild(bar, "cell-volume")), "and before a wide right side");
            apart("centre");
        }

        // A program with many menus on a narrow screen with a large font: nothing lies over anything, the icons of
        // programs go first, then part by part, then the menu names are cut short, and the clock stays longest.
        function test_too_little_room() {
            fill();
            Theme.barFontSize = 20;
            bar.background = programs(4);
            bar.menus = ["Desk", "File", "Edit", "Select", "View", "Image", "Layer", "Colours", "Tools", "Filters"];
            arranged({ left: ["workspaces"], centre: ["clock", "applet:one"],
                right: ["background", "notices", "awake", "vpn", "layout", "volume", "battery", "applet:two"] });
            const kinds = ["background", "applet-two", "applet-one", "cell-awake", "cell-layout", "cell-vpn",
                "cell-notices", "cell-volume", "workspace", "arrow", "cell-battery"];
            const gone = [];
            let cut = 0, menus = 0;
            for (let width = 1700; width >= 420; width -= 7) {
                bar.width = width;
                waitForPolish(bar.Window.window);
                apart(width);
                const found = names(), has = kind => kind === "background" ? found.filter(n => /^background\d/.test(n))
                    .length === 4
                    : found.some(name => kind === "arrow" ? name.startsWith("background") : name === kind
                        || kind === "workspace" && name === "workspace1");
                for (const kind of kinds)
                    if (!has(kind) && !gone.includes(kind))
                        gone.push(kind);
                const names_cut = shown().some(one => one.objectName.startsWith("menu") && one.cut);
                if (names_cut && !cut)
                    cut = width;
                verify(!names_cut || gone.length === kinds.length, `parts go before names are cut, at ${width}`);
                verify(findChild(bar, "cell-clock").visible || names_cut, `the clock stays, at ${width}`);
            }
            compare(gone, kinds);
            verify(cut > 0);
            compare(findChild(bar, "menu9").Accessible.name, "Filters", "a cut name is still said whole");
            bar.width = 1700;
            waitForPolish(bar.Window.window);
            verify(!shown().some(one => one.cut === true), "and all comes back");
            compare(shown().length, 10 + 4 + 2 + 2 + 7);
        }

        // Where names cut to the least and the clock do not fit, the clock goes too.
        function test_the_clock_goes_last() {
            fill();
            arranged({ right: ["clock", "battery"] });
            bar.menus = ["Desk"].concat(Array.from({ length: 12 }, (_, i) => "Menu " + i));
            bar.width = 800;
            waitForPolish(bar.Window.window);
            verify(findChild(bar, "cell-clock").visible);
            apart("cut");
            bar.width = 600;
            waitForPolish(bar.Window.window);
            verify(!findChild(bar, "cell-clock").visible);
            apart("without the clock");
        }
    }
}
