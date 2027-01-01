// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Control
import Mgem.Hyprland
import Mgem.Settings
import Mgem.Toolkit

Item {
    id: scene
    width: 1200
    height: 900

    property var asked: ({})
    property string picked: ""

    Slider { id: slider; width: 218; to: 20; onMoved: value => slider.value = value }

    Panel {
        id: panel
        y: 40
        width: implicitWidth
        height: implicitHeight
        themes: ["mono", "night"].map(id => Object.assign({ id: id }, Look.theme("{}", false).values))
        onChanged: changes => {
            scene.asked = changes;
            values = Object.assign({}, values, changes);
        }
    }

    PickList {
        id: list
        y: 690
        width: 400
        height: 200
        items: ["Alpha", "Beta", "Gamma", "Gamma Two"].map(name => ({ name: name, value: name.toUpperCase() }))
        current: "BETA"
        onChosen: value => scene.picked = value
    }

    ColourPicker { id: colours; x: panel.width + 20; width: 500; onChosen: colour => colours.colour = colour }

    SignalSpy { id: colourAsks; target: panel; signalName: "colourRequested" }
    SignalSpy { id: computerAsks; target: panel; signalName: "computerRegionRequested" }
    SignalSpy { id: nameAsks; target: panel; signalName: "nameAsked" }
    SignalSpy { id: usualAsks; target: panel; signalName: "usualAsked" }
    SignalSpy { id: timeAsks; target: panel; signalName: "timeAsked" }
    SignalSpy { id: saves; target: panel; signalName: "saved" }
    SignalSpy { id: cancels; target: panel; signalName: "cancelled" }
    SignalSpy { id: applies; target: panel; signalName: "screensApplied" }
    SignalSpy { id: modeAsks; target: panel; signalName: "modeRequested" }
    SignalSpy { id: soundAsks; target: panel; signalName: "soundAsked" }
    SignalSpy { id: profileAsks; target: panel; signalName: "profileAsked" }
    SignalSpy { id: deviceAsks; target: panel; signalName: "deviceRequested" }
    SignalSpy { id: layoutAsks; target: panel; signalName: "layoutRequested" }
    SignalSpy { id: stripAsks; target: panel; signalName: "stripScreenRequested" }
    SignalSpy { id: pointerAsks; target: panel; signalName: "pointerRequested" }
    SignalSpy { id: programAsks; target: panel; signalName: "programRequested" }
    SignalSpy { id: loginAsks; target: panel; signalName: "loginAsked" }
    SignalSpy { id: permitAsks; target: panel; signalName: "permissionAsked" }
    SignalSpy { id: addAsks; target: panel; signalName: "loginRequested" }
    SignalSpy { id: commandAsks; target: panel; signalName: "loginCommandRequested" }
    SignalSpy { id: deleteAsks; target: panel; signalName: "loginDeleteRequested" }
    SignalSpy { id: toolboxAsks; target: panel; signalName: "toolboxesAsked" }
    SignalSpy { id: promptAsks; target: panel; signalName: "promptComputerAsked" }
    SignalSpy { id: toolAsks; target: panel; signalName: "toolAsked" }
    SignalSpy { id: fontAsks; target: panel; signalName: "fontRequested" }

    TestCase {
        name: "Control"
        when: windowShown

        function init() {
            slider.value = 10;
            scene.asked = {};
            panel.values = Look.settings("{}").values;
            panel.pointers = [];
            panel.screens = [];
            panel.showPointer("");
            panel.stopFinding();
            panel.current = 0;
        }

        // As in a strip of three windows, or a grid of four, on a small screen.
        // Sliders and lists stop growing with the window, and a line of choices still has its room.
        function test_wide() {
            const slider = findChild(panel, "corners"), font = findChild(panel, "font");
            panel.width = 1200;
            waitForPolish(panel.Window.window);
            const widths = [slider.width, font.width];
            panel.width = 3000;
            waitForPolish(panel.Window.window);
            compare([slider.width, font.width], widths);
            verify(slider.width >= 300 && font.width <= Theme.fontSize * 46, widths);
            verify(slider.parent.width >= panel.widest - Theme.fontSize * 10 - 10, "room for the widest line");
            panel.width = 640;
            waitForPolish(panel.Window.window);
            verify(slider.width < widths[0], "a small window has them as wide as there is room for");
            panel.width = Qt.binding(() => panel.implicitWidth);
        }

        function test_narrow() {
            const width = panel.implicitWidth, height = panel.implicitHeight;
            for (const narrow of [600, 400]) {
                panel.width = narrow;
                panel.height = 300;
                compare(panel.implicitWidth, width, "the size on a desktop stays");
                compare(panel.narrow, narrow === 400);
                panel.screens = twoScreens;
                for (let section = 0; section < panel.sections.length; section++) {
                    panel.current = section;
                    tryVerify(() => outside(panel).length === 0, 1000, `section ${section} at ${narrow}`);
                }
            }
            panel.current = 0;
            mouseClick(findChild(panel, "turn"));
            const list = findChild(panel, "contents");
            verify(list.visible);
            compare(panel.view, list);
            verify(panel.stopFinding(), "the way back is Escape");
            verify(!list.visible);
            mouseClick(findChild(panel, "turn"));
            list.chosen("2");
            compare(panel.current, 2);
            verify(!list.visible);
            verify(!panel.stopFinding());
            panel.width = Qt.binding(() => panel.implicitWidth);
            panel.height = Qt.binding(() => panel.implicitHeight);
            compare(panel.height, height);
        }

        // Returns the names of the buttons and sliders that are seen and reach over the sides.
        function outside(item: Item): var {
            return [].concat(...Array.from(item.children, part => {
                if (!part.visible)
                    return [];
                const x = part.mapToItem(panel, 0, 0).x;
                const out = part.activeFocusOnTab && (x < 0 || x + part.width > panel.width);
                return (out ? [part.objectName] : []).concat(outside(part));
            }));
        }

        // The part of an item that is seen, in the places of root: what is scrolled out of view lies behind what is
        // around it.
        function seen(item: Item, root: Item): var {
            const at = item.mapToItem(root, 0, 0);
            const box = { left: at.x, right: at.x + item.width, top: at.y, bottom: at.y + item.height };
            for (let around = item.parent; around && around !== root.parent; around = around.parent) {
                if (around.clip) {
                    const edge = around.mapToItem(root, 0, 0);
                    box.top = Math.max(box.top, edge.y);
                    box.bottom = Math.min(box.bottom, edge.y + around.height);
                }
            }
            return box;
        }

        // Where a line under something of this would be cut off, or lie on a text or on what can be pressed.
        function crowded(root: Item): var {
            const drawn = [], lined = [], found = [];
            const walk = item => {
                if (!item.visible || item.opacity === 0)
                    return;
                if (item.lined === true && item.enabled)
                    lined.push(item);
                if (item.lined !== undefined || item.text !== undefined && item.contentWidth > 0)
                    drawn.push(item);
                Array.from(item.children).forEach(walk);
            };
            walk(root);
            const holds = (outer, item) => {
                while (item && item !== outer)
                    item = item.parent;
                return item !== null;
            };
            for (const item of lined) {
                const line = findChild(item, "underline");
                const name = item.objectName || item.text || String(item);
                for (let around = item.parent; around && around !== root.parent; around = around.parent) {
                    // What is scrolled can be scrolled to, so it is the whole of it that counts there.
                    const whole = around.parent?.contentItem === around ? around.parent : null;
                    const box = whole ? around : around.clip && around.contentItem === undefined ? around : null;
                    if (!box)
                        continue;
                    const at = item.mapToItem(box, line.x, line.y);
                    const height = whole ? Math.max(whole.contentHeight + whole.bottomMargin, whole.height)
                        : box.height;
                    if (at.y + line.height > height + 0.01)
                        found.push(`${name} is cut off by ${box}: ${at.y + line.height} > ${height}`);
                }
                const under = seen(line, root);
                for (const other of drawn) {
                    if (holds(item, other) || holds(other, item))
                        continue;
                    const place = seen(other, root);
                    if (under.left < place.right && under.right > place.left && under.top < place.bottom
                            && under.bottom > place.top)
                        found.push(`${name} lies on ${other.objectName || other.text || other}`);
                }
            }
            return found;
        }

        function test_every_line_has_room() {
            panel.applets = ["tailscale"];
            panel.screens = twoScreens;
            const found = new Set();
            for (const width of [panel.implicitWidth, 600, 400]) {
                panel.width = width;
                for (let section = 0; section < panel.sections.length; section++) {
                    panel.current = section;
                    waitForPolish(panel.Window.window);
                    wait(0);
                    crowded(panel).forEach(one => found.add(`${panel.sections[section].title} at ${width}: ${one}`));
                }
            }
            panel.width = Qt.binding(() => panel.implicitWidth);
            panel.applets = [];
            compare([...found], []);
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

        // A theme and a part of the menu bar get the line that a button gets. A colour has its ring and no line.
        function test_the_line_under_what_is_no_button() {
            const under = item => findChild(item, "underline");
            panel.current = 0;
            waitForPolish(panel.Window.window);
            const mono = findChild(panel, "theme-mono");
            mono.forceActiveFocus();
            verify(!under(mono).visible, "no key has moved the keyboard yet");
            keyClick(Qt.Key_Right);
            const night = findChild(panel, "theme-night");
            verify(night.activeFocus);
            compare([under(mono).visible, under(night).visible], [false, true]);
            const dot = findChild(panel, "accentColour-theme");
            dot.forceActiveFocus(Qt.TabFocusReason);
            verify(findChild(dot, "ring").visible);
            verify(!under(dot).visible);
            panel.applets = [];
            const places = menuBar();
            chip("notices").forceActiveFocus(Qt.TabFocusReason);
            verify(under(chip("notices")).visible);
            keyClick(Qt.Key_Down);
            const next = chip(places.selected);
            verify(next.activeFocus);
            compare([under(chip("notices")).visible, under(next).visible], [false, true]);
            verify(under(next).y + under(next).height < next.height + places.chipGap, "clear of the next one");
            LastUsed.keyboard = null;
        }

        function test_theme() {
            press("theme-night");
            compare(scene.asked, { theme: "night" });
            verify(findChild(panel, "theme-night").chosen);
            verify(!findChild(panel, "theme-mono").chosen);
        }

        function test_dark() {
            press("dark-true");
            compare(scene.asked, { dark: true });
            verify(findChild(panel, "dark-true").checked);
            verify(!findChild(panel, "dark-false").checked);
            press("dark-false");
            compare(scene.asked, { dark: false });
        }

        function test_clock() {
            panel.current = panel.sections.findIndex(section => section.title === "Region and time");
            press("clockHours-24");
            compare(scene.asked, { clockHours: "24" });
            verify(findChild(panel, "clockHours-24").checked);
            press("clockSeconds-true");
            compare(scene.asked, { clockSeconds: true });
            press("weekStart-sunday");
            compare(scene.asked, { weekStart: "sunday" });
        }

        function test_region_of_the_computer() {
            panel.current = panel.sections.findIndex(section => section.title === "Region and time");
            panel.regions = [{ name: "Sweden", value: "sv_SE", detail: "Swedish" },
                { name: "Bosnia & Herzegovina, the long name of a country that no button is wide enough for", value: "bs_BA",
                    detail: "Bosnian" }];
            const own = findChild(panel, "region"), whole = findChild(panel, "computerRegion");
            verify(!whole.enabled, "not before it is known");
            compare(whole.text, "");
            panel.computerRegion = { region: "", known: true };
            compare(own.text, "As the computer: none set");
            compare(whole.text, "None set");
            panel.computerRegion = { region: "sv_SE", known: true };
            compare(own.text, "As the computer: Sweden");
            compare(whole.text, "Sweden, Swedish");
            waitForPolish(panel.Window.window);
            const line = whole.parent.parent;
            const name = Array.from(line.children).find(part => part.text === "For the whole computer");
            verify(!name.truncated, "its long name is all there");
            verify(name.y + name.height <= line.height);
            computerAsks.clear();
            press("computerRegion");
            compare(computerAsks.count, 1);
            compare(scene.asked, {}, "it is no setting of the account");
            panel.computerRegion = { region: "bs_BA", known: true, busy: true, trouble: "No." };
            verify(!whole.enabled, "while something is on its way");
            compare(findChild(panel, "regionTrouble").text, "No.");
            verify(whole.mapToItem(panel.view, whole.width, 0).x <= panel.view.width - 18, "a long name is cut short");
            panel.computerRegion = {};
            panel.regions = [];
        }

        function test_search_finds_the_region_of_the_computer() {
            compare(searched("whole computer"), ["Region of the whole computer: Region and time, Region"]);
            panel.stopFinding();
            compare(searched("login screen locale"), ["Region of the whole computer: Region and time, Region"]);
        }

        function test_time_by_hand() {
            panel.current = panel.sections.findIndex(section => section.title === "Region and time");
            panel.time = { zone: "Etc/UTC", zoneName: "UTC", automatic: false, canAutomatic: true, busy: false };
            const box = findChild(panel, "moment"), set = findChild(panel, "set");
            tryVerify(() => /^\d{4}-/.test(box.text));
            verify(!set.enabled, "what the clock says is not to be set again");
            box.text = "2001-01-01 00:00";
            tryVerify(() => !box.text.startsWith("2001"), 3000, "it goes on with the clock");
            panel.reveal(box);
            box.takeFocus();
            keyClick(Qt.Key_End);
            for (let i = 0; i < 16; i++)
                keyClick(Qt.Key_Backspace);
            for (const letter of "2030-01-02 03:04")
                keyClick(letter);
            wait(1200);
            compare(box.text, "2030-01-02 03:04", "what is typed stays");
            press("set");
            compare(timeAsks.count, 1);
            compare(timeAsks.signalArguments[0][0], new Date(2030, 0, 2, 3, 4).getTime());
            verify(!set.enabled);
            panel.time = {};
        }

        function test_fonts() {
            waitForPolish(panel.Window.window);
            fontAsks.clear();
            compare(findChild(panel, "barFont").text, "As the system");
            compare(findChild(panel, "documentFont").text, "The computer's own");
            press("terminalFont");
            compare(fontAsks.signalArguments[0][0], "terminalFont");
            const size = findChild(panel, "barFontSize");
            compare(size.value, 9, "as the system is below the smallest");
            size.forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(scene.asked, { barFontSize: 10 });
            keyClick(Qt.Key_Left);
            compare(scene.asked, { barFontSize: 0 });
            verify(!findChild(panel, "documentFontSize").visible);
            panel.values = Look.settings('{"documentFont": "Cantarell"}').values;
            verify(findChild(panel, "documentFontSize").visible);
        }

        function menuBar() {
            panel.current = 0;
            panel.stopFinding();
            waitForPolish(panel.Window.window);
            return findChild(panel, "places");
        }

        function zones() {
            return Look.barLayout(panel.values, panel.applets);
        }

        function chip(part) {
            waitForPolish(panel.Window.window);
            return findChild(findChild(panel, "places"), "part-" + part);
        }

        function test_menu_bar() {
            panel.applets = ["tailscale"];
            panel.values = Look.settings("{}").values;
            const places = menuBar();
            verify(findChild(panel, "firstMenu-logo").checked, "the logo is the usual one");
            for (const shown of ["both", "name"]) {
                press("firstMenu-" + shown);
                compare(scene.asked, { firstMenu: shown });
            }
            compare(places.columns, 4, "the boxes are side by side");
            compare(places.selected, "clock");
            press("to-centre");
            compare(zones().centre, ["clock"]);
            compare(findChild(panel, "sample").zones.centre, ["clock"], "the picture follows");
            verify(findChild(panel, "to-centre").checked);
            press("to-right");
            compare(zones().right.slice(-1), ["clock"], "at the end of the zone");
            press("earlier");
            compare(zones().right.slice(-2), ["clock", "battery"]);
            press("later");
            compare(zones().right.slice(-2), ["battery", "clock"]);
            press("to-hidden");
            compare(zones().hidden, ["clock"]);
            press("usual");
            compare(scene.asked, { barParts: [], barHidden: "" });
            compare(zones().hidden, []);
            panel.applets = [];
        }

        // The arrows choose a part, and with Shift they move it, which keeps the keyboard.
        function test_menu_bar_with_the_keyboard() {
            panel.applets = ["tailscale"];
            panel.values = Look.settings('{"barHidden": "vpn"}').values;
            const places = menuBar();
            compare(zones().right.slice(0, 4), ["background", "notices", "windows", "workspaces"]);
            chip("notices").forceActiveFocus();
            compare(places.selected, "notices");
            keyClick(Qt.Key_Down);
            compare(places.selected, "windows");
            verify(chip("windows").activeFocus);
            keyClick(Qt.Key_Up);
            keyClick(Qt.Key_Up);
            compare(places.selected, "background");
            keyClick(Qt.Key_Right);
            compare(places.selected, "vpn", "the next box that has something");
            keyClick(Qt.Key_Left);
            compare(places.selected, "background");
            keyClick(Qt.Key_Down, Qt.ShiftModifier);
            compare(zones().right.slice(0, 2), ["notices", "background"]);
            verify(chip("background").activeFocus, "it keeps the keyboard");
            keyClick(Qt.Key_Left, Qt.ShiftModifier);
            compare(zones().centre, ["background"]);
            keyClick(Qt.Key_Left, Qt.ShiftModifier);
            compare(zones().left, ["background"]);
            keyClick(Qt.Key_Left, Qt.ShiftModifier);
            compare(zones().left, ["background"], "there is nothing further");
            verify(chip("background").activeFocus);
            compare([chip("background").activeFocusOnTab, chip("clock").activeFocusOnTab], [true, false],
                "Tab comes to the boxes once");
            panel.applets = [];
        }

        function test_gaps_in_the_menu_bar() {
            failOnWarning(/activeFocusOnTab/);
            panel.values = Look.settings("{}").values;
            const places = menuBar();
            press("add-gap");
            compare(zones().right.slice(-3), ["battery", "gapa", "clock"], "before the chosen part");
            compare(places.selected, "gapa");
            verify(chip("gapa").Accessible.name.startsWith("Gap, Right, "), chip("gapa").Accessible.name);
            press("earlier");
            compare(zones().right.slice(-3), ["gapa", "battery", "clock"]);
            press("add-gap");
            compare(zones().right.slice(-4), ["gapb", "gapa", "battery", "clock"]);
            compare(findChild(panel, "to-hidden").text, "Delete");
            press("to-hidden");
            compare(zones().right.slice(-3), ["gapa", "battery", "clock"]);
            compare(places.selected, "gapa", "the one beside it");
            chip("gapa").forceActiveFocus();
            keyClick(Qt.Key_Delete);
            compare(zones().right.slice(-3), ["volume", "battery", "clock"]);
            compare(places.selected, "battery");
            verify(chip("battery").activeFocus, "the keyboard goes on");
            keyClick(Qt.Key_Delete);
            compare(zones().right.slice(-2), ["battery", "clock"], "only gaps are deleted");
            press("to-hidden");
            press("add-gap");
            compare(zones().right.slice(-1), ["gapa"], "with a part that is not shown chosen, at the right");
            compare(panel.spotsIn(panel.sections[0], 0).filter(spot => spot.name === "Gap in the menu bar").length, 0);
            compare(searched("add gap"), ["Gaps in the menu bar: Appearance, Menu bar"]);
            places.select("clock");
        }

        // A chip that keeps the keyboard passes it to the new gap.
        function test_a_gap_added_from_a_chip() {
            failOnWarning(/activeFocusOnTab/);
            panel.values = Look.settings('{"barHidden": "vpn"}').values;
            const places = menuBar();
            chip("vpn").forceActiveFocus();
            press("add-gap");
            compare(places.selected, "gapa");
            verify(chip("gapa").activeFocus);
            places.select("clock");
        }

        function test_a_chosen_gap_that_is_taken_away() {
            panel.values = Look.settings("{}").values;
            const places = menuBar();
            press("add-gap");
            compare(places.selected, "gapa");
            press("usual");
            compare(places.selected, "clock");
            verify(chip("clock").activeFocusOnTab, "Tab comes to the boxes");
        }

        function test_the_clock_from_the_menu_bar() {
            panel.values = Look.settings("{}").values;
            const places = menuBar();
            places.select("volume");
            verify(!findChild(panel, "clock-settings").visible);
            places.select("clock");
            press("clock-settings");
            compare(panel.sections[panel.current].title, "Region and time");
        }

        // Not both the time and the date can be left out of the clock.
        function test_the_time_of_the_clock() {
            panel.values = Look.settings("{}").values;
            menuBar().select("clock");
            press("clock-settings");
            press("clockTime-false");
            compare(scene.asked, { clockTime: false });
            panel.values = Look.settings('{"clockTime": false}').values;
            verify(!findChild(panel, "clockDate-false").enabled);
            panel.values = Look.settings('{"clockDate": false}').values;
            verify(!findChild(panel, "clockTime-false").enabled);
            verify(findChild(panel, "clockDate-false").enabled);
            panel.values = Look.settings('{"clockDate": false, "clockTime": false}').values;
            verify(findChild(panel, "clockTime-true").checked, "without the date the time is there");
            press("clockDate-true");
            compare(scene.asked, { clockDate: true, clockTime: true }, "and stays as the date comes");
        }

        function drag(part, item, x, y) {
            const from = chip(part), places = findChild(panel, "places");
            panel.reveal(from);
            const to = item.mapToItem(scene, x, y), start = from.mapToItem(scene, 20, 10);
            mousePress(scene, start.x, start.y);
            mouseMove(scene, start.x + 12, start.y + 12);
            mouseMove(scene, to.x, to.y);
            const shown = findChild(places, "landing").visible;
            mouseRelease(scene, to.x, to.y);
            return shown;
        }

        function test_menu_bar_by_dragging() {
            panel.values = Look.settings("{}").values;
            menuBar();
            const centre = () => findChild(panel, "box-centre"), right = () => findChild(panel, "box-right");
            verify(drag("clock", centre(), 30, 100), "the place where it will land is shown");
            compare(zones().centre, ["clock"]);
            drag("volume", centre(), 30, 8);
            compare(zones().centre, ["volume", "clock"], "above the one that is there");
            drag("volume", centre(), 30, 200);
            compare(zones().centre, ["clock", "volume"], "within a box");
            drag("notices", right(), 30, right().height - 10);
            compare(zones().right.slice(-1), ["notices"]);
            const before = JSON.stringify(panel.values.barParts);
            verify(!drag("clock", findChild(panel, "sample"), 10, 5), "no place outside the boxes");
            compare(JSON.stringify(panel.values.barParts), before);
        }

        function test_menu_bar_on_a_narrow_page() {
            menuBar();
            const width = panel.width;
            panel.width = Theme.fontSize * 50;
            waitForPolish(panel.Window.window);
            const places = findChild(panel, "places"), box = name => findChild(places, "box-" + name);
            compare(places.columns, 2);
            verify(box("right").mapToItem(places, 0, 0).y > box("left").mapToItem(places, 0, 0).y + box("left").height);
            verify(box("hidden").mapToItem(places, box("hidden").width, 0).x <= places.width);
            panel.width = Qt.binding(() => panel.implicitWidth);
        }

        function test_search_finds_the_parts_of_the_menu_bar() {
            panel.applets = ["tailscale"];
            menuBar();
            const names = panel.spotsIn(panel.sections[0], 0).map(spot => spot.name);
            for (const name of ["Clock in the menu bar", "Programs in the background", "tailscale applet", "Workspaces"])
                compare(names.filter(found => found === name).length, 1, name);
            compare(searched("unread bell"), ["Notices in the menu bar: Appearance, Menu bar"]);
            panel.go(panel.spots.find(spot => spot.name === "Notices in the menu bar"));
            const places = findChild(panel, "places");
            compare(places.selected, "notices");
            verify(places.lit);
            tryVerify(() => chip("notices").activeFocus);
            panel.applets = [];
        }

        function test_programs_in_the_background() {
            panel.background = [{ key: "steam", name: "Steam" }];
            panel.values = Look.settings('{"background": [{"name": "discord", "place": "list"}]}').values;
            waitForPolish(panel.Window.window);
            verify(findChild(panel, "background-steam-bar").checked);
            verify(findChild(panel, "background-discord-list").checked, "one that is not there now");
            press("background-steam-hidden");
            compare(scene.asked, { background: [{ name: "discord", place: "list" }, { name: "steam", place: "hidden" }] });
            verify(panel.spotsIn(panel.sections[0], 0).some(spot => spot.name === "Steam in the background"), "the search finds it");
            findChild(panel, "places").select("background");
            press("to-hidden");
            verify(!findChild(panel, "background-steam-bar").visible, "nothing to choose while all are off");
            panel.background = [];
        }

        function test_a_slider_that_goes_below_zero() {
            panel.current = 4;
            const slider = findChild(panel, "pointerSpeed");
            compare([slider.from, slider.value], [-10, 0], "nought is in the middle");
            slider.forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(scene.asked, { pointerSpeed: 1 });
            keyClick(Qt.Key_Left);
            keyClick(Qt.Key_Left);
            compare(scene.asked, { pointerSpeed: -1 });
        }

        // One list after another in the same place, as for the fonts of the Fonts page.
        function test_another_list_opens_at_its_own_value() {
            const before = list.items;
            const named = names => names.map(name => ({ name: name, value: name }));
            list.items = named(["", "One", "Two"]);
            list.current = "Two";
            list.showCurrent();
            wait(0);
            compare(list.currentIndex, 2);
            list.items = [];
            wait(0);
            list.current = "";
            list.items = named(["", "One", "Two"]);
            list.showCurrent();
            wait(0);
            compare(list.currentIndex, 0);
            list.items = before;
            list.current = "BETA";
            wait(0);
        }

        function test_sheets() {
            press("sheets-3");
            compare(scene.asked, { sheets: 3 });
            verify(findChild(panel, "sheets-3").checked);
        }

        // Scrolls to a button and clicks it.
        function press(name) {
            pressItem(findChild(panel.view, name) ?? findChild(panel, name));
        }

        function pressItem(button) {
            waitForPolish(panel.Window.window);
            panel.reveal(button);
            mouseClick(button);
        }

        function test_sections() {
            verify(!findChild(panel, "section5").visible, "no tools, no section for connections");
            verify(findChild(panel, "section6").visible, "what programs may do is always there");
            panel.fingers = { present: true, stored: ["right-thumb"] };
            panel.tools = [{ name: "Network", program: "mgem-network" }, { name: "Users", program: "mgem-users" }];
            waitForPolish(panel.Window.window);
            const height = panel.implicitHeight;
            for (let i = 0; i < panel.sections.length; i++) {
                mouseClick(findChild(panel, "section" + i));
                compare(panel.current, i);
                for (const [at, section] of panel.sections.entries())
                    for (const page of section.pages)
                        compare(page.visible, at === i && page.offered, page.title);
                compare(findChild(panel, "mgem-network") !== null, i === 5);
                compare(findChild(panel, "mgem-users") !== null, i === 6);
                compare(panel.implicitHeight, height, "the window keeps its size");
            }
            mouseClick(findChild(panel, "section5"));
            press("mgem-network");
            compare(toolAsks.signalArguments[0][0], "mgem-network");
            panel.current = 5;
            panel.tools = [];
            panel.fingers = {};
            tryCompare(panel, "current", 0, 1000, "a section that has nothing left is not shown");
        }

        function test_what_the_sections_are() {
            compare(panel.sections.map(section => section.title), ["Appearance", "Displays", "Sound", "Power", "Devices",
                "Connections", "Security", "Programs", "Region and time", "About"]);
            panel.tools = ["mgem-shortcuts", "mgem-bluetooth", "mgem-drives", "mgem-network", "mgem-vpn", "gliff"]
                .map(program => ({ name: program, program: program }));
            const tools = index => panel.toolsOf(panel.sections[index]).map(tool => tool.program);
            compare(tools(4), ["mgem-shortcuts", "mgem-bluetooth", "mgem-drives"]);
            compare(tools(5), ["mgem-network", "mgem-vpn", "gliff"]);
            panel.tools = [];
        }

        function test_no_name_is_said_twice() {
            const names = [];
            for (let i = 0; i < panel.sections.length; i++) {
                for (const page of panel.sections[i].pages) {
                    panel.current = i;
                    const heading = Array.from(page.children).find(part => part.text === page.title);
                    if (page.offered && !heading.visible)
                        names.push(page.title);
                    else if (page.offered)
                        verify(page.title !== panel.sections[i].title);
                }
            }
            compare(names, ["Displays", "Sound", "Power", "About"]);
            compare(searched("monitors")[0], "Displays: ");
        }

        function test_the_sections_scroll_where_there_is_no_room_data() {
            return [10, 20].map(size => ({ tag: size, size: size }));
        }

        function test_the_sections_scroll_where_there_is_no_room(row) {
            const size = Theme.fontSize, height = panel.height;
            Theme.fontSize = row.size;
            panel.tools = [{ name: "Network", program: "mgem-network" }];
            panel.fingers = { present: true };
            const list = findChild(panel, "sections");
            const seen = index => {
                const button = findChild(panel, "section" + index);
                const top = button.mapToItem(list, 0, 0).y;
                return top >= 0 && top + button.height <= list.height + 0.5;
            };
            waitForPolish(panel.Window.window);
            tryVerify(() => list.contentHeight <= list.height + 0.5, 1000, "all fit in the window as it opens");
            panel.height = 260;
            tryVerify(() => list.contentHeight > list.height);
            verify(list.mapToItem(panel, 0, list.height).y <= panel.view.height + 0.5, "above the buttons");
            findChild(panel, "section9").forceActiveFocus();
            tryVerify(() => seen(9), 1000, "what has the keyboard comes into view");
            findChild(panel, "section0").forceActiveFocus();
            tryVerify(() => seen(0));
            panel.current = 9;
            tryVerify(() => seen(9), 1000, "the section that is shown, however it was gone to");
            panel.height = Qt.binding(() => panel.implicitHeight);
            panel.tools = [];
            panel.fingers = {};
            Theme.fontSize = size;
        }

        function test_a_section_scrolls() {
            waitForPolish(panel.Window.window);
            verify(panel.view.contentHeight > panel.view.height);
            findChild(panel, "frameWidth").forceActiveFocus();
            tryVerify(() => panel.view.contentY > 0, 1000, "what has the keyboard comes into view");
            const bottom = item => item.mapToItem(panel.view, 0, item.height).y;
            tryVerify(() => bottom(findChild(panel, "frameWidth")) <= panel.view.height - 12, 1000, "with room below it");
            panel.current = 7;
            compare(panel.view.contentY, 0, "another section begins at its top");
        }

        function test_only_what_is_in_view_is_followed() {
            panel.current = 3;
            waitForPolish(panel.Window.window);
            panel.view.contentY = panel.view.contentHeight - panel.view.height;
            verify(panel.powerShown);
            panel.current = 0;
            verify(!panel.powerShown && !panel.soundShown);
        }

        function test_the_level_is_watched_only_while_it_is_seen() {
            const entry = id => ({ id: id, name: "n" + id, title: "Title " + id, volume: 50, muted: false });
            const microphone = entry(41);
            panel.sought = null;
            panel.current = 2;
            panel.sound = { output: entry(40), outputs: [entry(40)], input: microphone, inputs: [microphone],
                programs: Array.from({ length: 30 }, (_, i) => entry(50 + i)) };
            waitForPolish(panel.Window.window);
            panel.view.contentY = 0;
            tryCompare(panel, "soundShown", true);
            tryVerify(() => panel.view.contentHeight > panel.view.height + findChild(panel, "level").y);
            panel.view.contentY = panel.view.contentHeight - panel.view.height;
            tryCompare(panel, "soundShown", false);
            panel.view.contentY = 0;
            tryCompare(panel, "soundShown", true);
            panel.sound = {};
        }

        // Types into the search and returns what is found, each as "name: where".
        function searched(text) {
            panel.find();
            for (const letter of text)
                keyClick(letter);
            const results = findChild(panel, "results");
            verify(results.visible);
            return results.items.map(item => item.name + ": " + item.detail);
        }

        function test_search_finds() {
            compare(searched("focus")[0], "Focus: Appearance, Windows");
            verify(!panel.view.contentItem.children.includes(findChild(panel, "clickFocus-true")));
            keyClick(Qt.Key_Return);
            verify(!panel.finding);
            compare(panel.current, 0);
            const button = findChild(panel, "clickFocus-true");
            verify(panel.view.contentY > 0);
            const top = button.mapToItem(panel.view, 0, 0).y;
            verify(top >= 0 && top + button.height <= panel.view.height, "it is in view");
            verify(button.activeFocus, "and has the keyboard");
            compare(scene.asked, {}, "but nothing is changed");
        }

        function test_a_search_holds_when_more_can_be_found() {
            searched("trackpad palm");
            const results = findChild(panel, "results");
            tryCompare(results, "currentIndex", 0);
            // Before what was found, and known only after a moment, as the default programs are.
            panel.applets = ["tailscale"];
            waitForRendering(panel);
            compare(results.currentIndex, 0);
            keyClick(Qt.Key_Return);
            verify(!panel.finding);
            compare(panel.current, 4);
            tryVerify(() => findChild(panel, "padOffTyping-true").activeFocus);
            panel.applets = [];
        }

        function test_search_in_another_section() {
            compare(searched("trackpad palm"), ["Touchpad off in typing: Devices, Pointer"]);
            keyClick(Qt.Key_Return);
            compare(panel.current, 4);
            const line = findChild(panel, "padOffTyping-true");
            tryVerify(() => line.activeFocus);
            const bottom = line.mapToItem(panel.view, 0, line.height).y;
            verify(bottom > 0 && bottom <= panel.view.height, "it is in view");
        }

        function test_what_was_found_stays_in_view() {
            compare(searched("week begins"), ["Week begins: Region and time, Clock"]);
            keyClick(Qt.Key_Return);
            const button = findChild(panel, "weekStart-");
            const seen = () => {
                const top = button.mapToItem(panel.view, 0, 0).y;
                return top >= 0 && top + button.height <= panel.view.height;
            };
            tryVerify(seen);
            const height = panel.view.contentHeight;
            panel.time = { trouble: "Several lines. ".repeat(60) };
            tryVerify(() => panel.view.contentHeight > height + 100);
            tryVerify(seen, 1000, "when the page above it grows");
            panel.time = {};
        }

        function test_what_was_found_is_left_with_its_section() {
            searched("week begins");
            keyClick(Qt.Key_Return);
            panel.current = 4;
            waitForPolish(panel.Window.window);
            wait(50);
            compare(panel.view.contentY, 0);
        }

        function test_choices_have_room_data() {
            return [10, 11, 14, 20].map(size => ({ tag: size, size: size }));
        }

        // The room for a button's edges is the same in all sizes, so small letters need more of the width.
        function test_choices_have_room(row) {
            const size = Theme.fontSize;
            Theme.fontSize = row.size;
            for (const [index, name] of [[0, "clickFocus-false"], [3, "powerKey-none"], [8, "weekStart-sunday"]]) {
                panel.current = index;
                waitForPolish(panel.Window.window);
                const button = findChild(panel.view, name);
                const right = button.mapToItem(panel.view, button.width, 0).x;
                verify(right <= panel.view.width - 18, name + " ends at " + right + " of " + panel.view.width);
            }
            Theme.fontSize = size;
        }

        function test_search_by_other_words_data() {
            return ["hover", "monitor zoom", "suspend", "microphone", "background", "language", "browser", "fahrenheit"]
                .map((words, index) => ({ tag: words,
                    found: ["Focus", "Scale", "Sleep after", "Input", "Desk colour", "Layouts", "Browsers' title", undefined][index] }));
        }

        function test_search_by_other_words(row) {
            compare(searched(row.tag)[0]?.split(":")[0], row.found);
            compare(findChild(panel, "nothing").visible, row.found === undefined);
        }

        function test_search_finds_only_what_is_there() {
            compare(searched("fingerprint").length, 0, "without a reader");
            panel.stopFinding();
            compare(searched("lid").filter(name => name.startsWith("Closed")).length, 0, "without a battery");
            panel.fingers = { present: true };
            panel.stopFinding();
            verify(searched("fingerprint").length > 0);
            panel.fingers = {};
        }

        function test_search_finds_a_tool() {
            panel.tools = [{ name: "Firewall", program: "mgem-firewall", about: "What other computers can reach." }];
            compare(searched("firewall"), ["Firewall: Security"]);
            keyClick(Qt.Key_Return);
            compare(panel.current, 6);
            tryVerify(() => findChild(panel, "mgem-firewall").activeFocus);
            panel.tools = [];
        }

        function test_default_programs() {
            const found = (title, choices, others) => ({ usual: title.toLowerCase(), title, choices: choices, others: others ?? [] });
            panel.current = 7;
            verify(!findChild(panel, "program-web").visible, "nothing is shown before it is known");
            panel.programs = { busy: false, trouble: "", found: { terminal: found("kitty", [{}, {}]), web: found("", [{}]), mail: found("", []),
                pictures: found("View", [{}], [{ title: "Paint", kinds: ["PNG image", "GIF image"] },
                    { title: "Many", kinds: ["a", "b", "c", "d", "e", "f"] }]) } };
            waitForPolish(panel.Window.window);
            compare(findChild(panel, "program-terminal").text, "kitty");
            compare(findChild(panel, "program-web").text, "None");
            verify(!findChild(panel, "program-mail").visible, "what no program does is left out");
            verify(!findChild(panel, "others-terminal").visible);
            const others = findChild(panel, "others-pictures"), button = findChild(panel, "program-pictures");
            compare(others.text, "With Paint: PNG image, GIF image.\nWith Many: a, b, c, d and 2 more.");
            verify(others.mapToItem(panel, 0, 0).y >= button.mapToItem(panel, 0, button.height).y, "below the button");
            press("program-pictures");
            compare(programAsks.signalArguments[0][0], "pictures");
            verify(searched("browser").includes("Default web browser: Programs, Default programs"));
            compare(searched("mail program").length, 0);
            panel.stopFinding();
            panel.programs = Object.assign({}, panel.programs, { busy: true, trouble: "It could not be saved." });
            verify(!findChild(panel, "program-web").enabled);
            verify(findChild(panel, "programsTrouble").visible);
            panel.programs = {};
        }

        function test_start_at_login() {
            const one = (name, title, on, command) => ({ name: name, title: title, on: on, command: command,
                icon: "application-x-executable", picture: "" });
            panel.current = 7;
            const add = findChild(panel, "addLogin");
            verify(!add.enabled, "nothing to add to before it is known");
            panel.logins = { found: [one("vault.desktop", "<b>Vault</b>", true, "vault <img src=x>"),
                one("kept.desktop", "Kept off", false, "kept")], busy: false, trouble: "" };
            waitForPolish(panel.Window.window);
            verify(findChild(panel, "login-vault.desktop-true").checked);
            verify(findChild(panel, "login-kept.desktop-false").checked);
            const command = findChild(panel, "command-vault.desktop");
            compare(command.text, "vault <img src=x>");
            compare(command.textFormat, Text.PlainText);
            const lost = findChild(panel, "remark-vault.desktop");
            verify(!lost.visible);
            panel.logins = { found: [Object.assign({}, panel.logins.found[0], { lost: "program" }), panel.logins.found[1]],
                busy: false, trouble: "" };
            waitForPolish(panel.Window.window);
            verify(lost.visible && lost.text.startsWith("Does not start"), "said plainly");
            verify(lost.parent.height >= lost.y + lost.height, "within its line");
            for (const [why, said] of [["masked", "masked"], ["refused", "refuses"]]) {
                panel.logins = { found: [Object.assign({}, panel.logins.found[0], { lost: why }), panel.logins.found[1]],
                    busy: false, trouble: "" };
                verify(lost.visible && lost.text.includes(said), why);
            }
            for (const [portal, said] of [["forbidden", "May not run"], ["open", "May switch itself on"],
                    ["unasked", "May switch itself on"]]) {
                panel.logins = { found: [Object.assign({}, panel.logins.found[0], { lost: "", portal: portal }),
                    panel.logins.found[1]], busy: false, trouble: "" };
                waitForPolish(panel.Window.window);
                verify(lost.visible && lost.text.startsWith(said), portal);
                verify(lost.parent.height >= lost.y + lost.height, "within its line");
            }
            for (const [on, said] of [[true, "Off, then On allows it."], [false, "On allows it again."]]) {
                panel.logins = { found: [Object.assign({}, panel.logins.found[0], { lost: "", portal: "forbidden",
                    on: on }), panel.logins.found[1]], busy: false, trouble: "" };
                verify(lost.text.endsWith(said), lost.text);
            }
            for (const [portal, again] of [["open", true], ["unasked", false]]) {
                panel.logins = { found: [Object.assign({}, panel.logins.found[0], { lost: "", portal: portal,
                    on: false }), panel.logins.found[1]], busy: false, trouble: "" };
                compare(lost.text.includes("Off again"), again, portal);
            }
            // Off can be pressed where it is chosen already, which is how it is tried again.
            const asks = loginAsks.count;
            press("login-vault.desktop-false");
            compare(loginAsks.count, asks + 1);
            compare(Array.from(loginAsks.signalArguments[asks]), ["vault.desktop", false]);
            loginAsks.clear();
            panel.logins = { found: [Object.assign({}, panel.logins.found[0], { lost: "program", portal: "open" }),
                panel.logins.found[1]], busy: false, trouble: "" };
            verify(lost.text.startsWith("Does not start"), "one line, and that comes first");
            press("login-vault.desktop-false");
            compare(Array.from(loginAsks.signalArguments[0]), ["vault.desktop", false]);
            press("login-kept.desktop-true");
            compare(Array.from(loginAsks.signalArguments[1]), ["kept.desktop", true]);
            const off = findChild(panel, "login-vault.desktop-false");
            off.forceActiveFocus();
            panel.logins = { found: [one("vault.desktop", "<b>Vault</b>", false, "vault"), panel.logins.found[1]],
                busy: false, trouble: "" };
            waitForPolish(panel.Window.window);
            verify(off.activeFocus && off.checked, "the keyboard stays where it was");
            press("addLogin");
            compare(addAsks.count, 1);
            verify(searched("autostart").some(name => name.includes("Start at login")), searched("autostart"));
            compare(searched("kept off"), ["Kept off at login: Programs, Start at login"]);
            panel.stopFinding();
            panel.logins = { found: [], busy: true, trouble: "It could not be saved." };
            waitForPolish(panel.Window.window);
            verify(!add.enabled);
            verify(findChild(panel, "loginTrouble").visible);
            panel.logins = {};
        }

        // Lines of one's own have Delete and Change..., and stay by their names as others come and go.
        function test_start_at_login_own() {
            const one = (name, own) => ({ name: name, title: name, on: true, command: name, own: own, line: name + " -x",
                icon: "application-x-executable", picture: "" });
            const theirs = one("a.desktop", false), mine = one("b.desktop", true), next = one("c.desktop", false);
            const last = one("d.desktop", true);
            const show = found => {
                panel.logins = { found: found, busy: false, trouble: "" };
                waitForPolish(panel.Window.window);
            };
            const button = name => findChild(panel, name);
            panel.current = 7;
            show([theirs, mine, next, last]);
            verify(!button("delete-a.desktop").visible && !button("change-a.desktop").visible, "the computer's");
            verify(button("delete-b.desktop").visible && button("change-b.desktop").visible, "one's own");
            compare(button("command-a.desktop").text, "a.desktop");
            compare(button("command-b.desktop").text, "b.desktop -x", "as it was typed");

            press("change-b.desktop");
            compare(commandAsks.count, 1);
            compare(commandAsks.signalArguments[0][0].line, "b.desktop -x");
            button("addLogin").forceActiveFocus();
            panel.returnToLogins();
            verify(button("change-b.desktop").activeFocus, "the keyboard comes back");
            press("addCommand");
            compare(commandAsks.signalArguments[1][0], null);

            // Tab goes On, Off, Change, Delete and then to the next line.
            button("login-b.desktop-true").forceActiveFocus();
            for (const name of ["login-b.desktop-false", "change-b.desktop", "delete-b.desktop", "login-c.desktop-true"]) {
                keyClick(Qt.Key_Tab);
                verify(button(name).activeFocus, name);
            }

            const kept = button("login-c.desktop-true");
            button("delete-b.desktop").forceActiveFocus();
            press("delete-b.desktop");
            compare(deleteAsks.count, 1);
            compare(deleteAsks.signalArguments[0][0].name, "b.desktop");
            show([theirs, next, last]);
            tryVerify(() => kept.activeFocus, 1000, "the keyboard goes to the next line");
            compare(button("login-c.desktop-true"), kept, "which is the one that was there");

            button("delete-d.desktop").forceActiveFocus();
            press("delete-d.desktop");
            show([theirs, next]);
            tryVerify(() => kept.activeFocus, 1000, "after the last line, to the one before");

            // One that goes by itself takes no keyboard along.
            button("addLogin").forceActiveFocus();
            show([next]);
            wait(50);
            verify(button("addLogin").activeFocus);

            // Lines change places, as when a name is changed.
            const first = button("login-c.desktop-true");
            show([theirs, next]);
            compare(button("login-c.desktop-true"), first);
            show([next, theirs]);
            const from = name => button(name).mapToItem(panel, 0, 0).y;
            verify(from("login-c.desktop-true") < from("login-a.desktop-true"), "in the order of the list");

            panel.logins = { found: [mine], busy: false, trouble: "" };
            for (const [width, size] of [[400, 13], [600, 24]]) {
                const font = Theme.fontSize;
                panel.width = width;
                Theme.fontSize = size;
                waitForPolish(panel.Window.window);
                const change = button("change-b.desktop"), run = button("command-b.desktop").parent;
                tryVerify(() => outside(panel).length === 0, 1000, `${width} at ${size}: ${outside(panel)}`);
                verify(run.y >= change.parent.height, "the command is below all the buttons");
                Theme.fontSize = font;
            }
            panel.width = Qt.binding(() => panel.implicitWidth);
            deleteAsks.clear();
            commandAsks.clear();
            panel.logins = {};
        }

        // No change is asked for while one is made.
        function test_start_at_login_busy() {
            const odd = { name: "a.desktop", title: "Report %1 %2", on: true, command: "x", own: true,
                line: "sleep %2 %1", icon: "application-x-executable", picture: "" };
            panel.current = 7;
            panel.logins = { found: [odd], busy: false, trouble: "" };
            waitForPolish(panel.Window.window);
            // One whose command cannot be typed shows what is run.
            panel.logins = { found: [Object.assign({}, odd, { line: "", command: "sh -c a b" })], busy: false,
                trouble: "" };
            compare(findChild(panel, "command-a.desktop").text, "sh -c a b");

            panel.logins = { found: [odd], busy: true, trouble: "" };
            verify(!findChild(panel, "change-a.desktop").enabled && !findChild(panel, "delete-a.desktop").enabled);
            panel.logins = { found: [odd], busy: false, trouble: "" };
            verify(findChild(panel, "change-a.desktop").enabled && findChild(panel, "delete-a.desktop").enabled);
            panel.logins = {};
        }

        function test_command_box() {
            const maker = Qt.createComponent("../qml/Mgem/Control/CommandBox.qml");
            const logins = createTemporaryQmlObject(`import QtQuick; QtObject {
                property bool busy
                property string trouble
                property var sent: []
                signal done(why: string)
                function addCommand(name, line) { sent = ["add", name, line]; }
                function change(program, name, line) { sent = ["change", program.name, name, line]; }
            }`, scene);
            const made = program => createTemporaryObject(maker, scene, { logins: logins, program: program,
                width: 500, height: 400 });
            let ended = 0;
            const mine = { name: "a.desktop", title: "A", line: "sleep 1", command: "sleep 1" };
            const box = made(mine);
            verify(box, maker.errorString());
            box.ended.connect(() => ended++);
            // Another change that ends meanwhile does not close it.
            logins.done("");
            logins.done("Something else failed.");
            compare(ended, 0);
            compare(box.wrong, false);
            box.acted("keep");
            compare(logins.sent, ["change", "a.desktop", "A", "sleep 1"]);
            logins.done("It has changed meanwhile.");
            compare(ended, 0);
            compare(findChild(box, "words").text, "It has changed meanwhile.");
            box.acted("keep");
            logins.done("");
            compare(ended, 1);
            logins.done("");
            compare(ended, 1, "an answer is heeded once");

            // A command that cannot be typed leaves the name alone to change.
            const kept = made({ name: "b.desktop", title: "B", line: "", command: "sh -c a b" });
            verify(findChild(kept, "entry-name"));
            verify(!findChild(kept, "entry-command"));
            verify(findChild(kept, "words").text.includes("only the name can be changed"));
            verify(!kept.actions[1].off);
            kept.acted("keep");
            compare(logins.sent, ["change", "b.desktop", "B", ""]);

            const fresh = made(null);
            verify(fresh.actions[1].off);
            fresh.put("name", "N");
            fresh.put("command", "true");
            verify(!fresh.actions[1].off);
            fresh.acted("keep");
            compare(logins.sent, ["add", "N", "true"]);
        }

        function test_permissions() {
            const all = ["yes", "no", "ask"];
            const leave = (kind, value, choices) => ({ kind: kind, value: value, choices: choices ?? all });
            panel.current = 6;
            const none = findChild(panel, "noPermissions"), trouble = findChild(panel, "permissionsTrouble");
            verify(!none.visible && !trouble.visible, "nothing is claimed before it is known");
            panel.permissions = { found: [], trouble: "" };
            verify(none.visible);
            panel.permissions = { found: null, trouble: "It could not be read." };
            verify(trouble.visible && !none.visible, "without the store it does not say that there is nothing");
            const strange = "org.<b>a\u202e</b>\n";
            const programs = value => [
                { id: "", title: "", leaves: [leave("screenshot", "yes")] },
                { id: "org.a.B", title: "<b>Chat</b>", leaves: [leave("screenshot", value),
                    leave("sharing", "yes", ["yes", "ask"]), leave("background", "no")] },
                { id: strange, title: "", leaves: [leave("location", "yes"), leave("later", "yes")] }
            ];
            panel.permissions = { found: programs("yes"), trouble: "" };
            waitForPolish(panel.Window.window);
            verify(!none.visible && !trouble.visible);
            const allow = findChild(panel, "permission-org.a.B-screenshot-yes");
            const refuse = findChild(panel, "permission-org.a.B-screenshot-no");
            verify(allow.checked && !refuse.checked);
            verify(findChild(panel, "permission-org.a.B-background-no").checked);
            compare(findChild(panel, "permission-org.a.B-screenshot-ask").text, "Ask each time");
            compare(findChild(panel, "permission-org.a.B-sharing-ask").text, "Ask next time");
            verify(!findChild(panel, "permission-org.a.B-sharing-no"));
            compare(findChild(panel, "id-org.a.B").text, "org.a.B");
            press("permission-org.a.B-screenshot-no");
            compare(Array.from(permitAsks.signalArguments[0]), ["screenshot", "no", "org.a.B"]);
            press("permission--screenshot-no");
            compare(Array.from(permitAsks.signalArguments[1]), ["screenshot", "no", ""]);
            verify(allow.checked, "it is shown as the portal keeps it");
            refuse.forceActiveFocus();
            panel.permissions = { found: programs("no"), trouble: "" };
            waitForPolish(panel.Window.window);
            verify(refuse.checked && refuse.activeFocus, "the keyboard stays where it was");
            compare(searched("chat"), ["Permissions of <b>Chat</b>: Security, Permissions"]);
            compare(searched("without an id"), ["Permissions of Programs without an ID: Security, Permissions"]);
            verify(searched("privacy").includes("Permissions: Security"), searched("privacy"));
            const shown = searched("org.<b>a");
            compare(shown.length, 1);
            verify(!/[\u202e\n]/.test(shown[0]), "what cannot be seen is marked");
            panel.stopFinding();
            const long = "x".repeat(100000);
            const tall = findChild(panel, "id-" + strange).parent.parent.height;
            panel.permissions = { found: [{ id: long, title: "", leaves: [leave("camera", "yes")] },
                { id: "org.a.Long", title: long, leaves: [leave("camera", "yes")] }], trouble: "" };
            waitForPolish(panel.Window.window);
            for (const id of [long, "org.a.Long"])
                verify(findChild(panel, "id-" + id).parent.parent.height < 2 * tall, "no ID and no name fills the page");
            panel.permissions = {};
        }

        function test_terminal_prompt() {
            panel.current = 7;
            const without = findChild(panel, "promptWithout");
            compare(without.text, "Reading...");
            panel.prompt = { present: false, lines: null };
            compare(without.text, "The prompt needs the package mgem-prompt.");
            panel.prompt = { present: true, lines: [] };
            compare(without.text, "The system's own prompt is shown.");
            const part = (text, colour) => ({ text: text, colour: colour, bold: colour !== "" });
            panel.prompt = { present: true, lines: [[], [part("sudo", "red"), part(" privileges", "")]] };
            verify(!without.visible);
            const found = text => findText(findChild(panel, "promptPicture"), text);
            verify(!Qt.colorEqual(found("sudo").color, found(" privileges").color), "a colour of its own");
            verify(!findChild(panel, "toolboxes-true").visible, "nothing is offered before it is known");
            for (const name of ["prompt", "promptSudo", "promptRemote", "promptContainer", "promptGit", "promptCounts",
                    "promptTime", "terminalRemote"]) {
                press(name + "-false");
                compare(scene.asked, { [name]: false });
                compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0);
            }
            press("promptFolders-5");
            compare(scene.asked, { promptFolders: 5 });
            press("promptLines-1");
            compare(scene.asked, { promptLines: 1 });
            compare(Look.settings('{"promptFolders": 9, "promptLines": 0}').values.promptFolders, 5);
            panel.prompt = { present: true, lines: [], toolboxes: { on: false, file: "~/dot/bashrc", line: "the line" } };
            waitForPolish(panel.Window.window);
            const said = findChild(panel, "toolboxesLine").text;
            verify(said.includes("~/dot/bashrc") && said.includes("the line"), "what is written and where");
            verify(findChild(panel, "toolboxes-false").checked);
            press("toolboxes-true");
            compare(toolboxAsks.signalArguments[0][0], true);
            verify(searched("toolbox").includes("Prompt in toolboxes: Programs, Terminal prompt"));
            verify(searched("remote server").includes("Prompt on another computer: Programs, Terminal prompt"));
            panel.stopFinding();
            press("promptPut");
            press("promptRemove");
            compare(promptAsks.signalArguments.map(one => one[0]), [false, true]);
            panel.prompt = { present: false, lines: null };
            verify(!findChild(panel, "promptPut").visible, "without the program there is nothing to put anywhere");
            panel.prompt = {};
        }

        function test_prompt_on_a_computer() {
            for (const remove of [false, true]) {
                const says = PromptRules.steps(remove);
                for (const state of ["asked", "there", "done", "failed", "halted", "password", "refused", "cancelled", "prompt", "odd",
                        "keysonly", "untrusted", "unsure", "unkept", "unreached", "cutoff", "heldoff", "settings", "broken"]) {
                    // Taking it away is not asked about there, and is always "done".
                    if (remove && ["asked", "there"].includes(state))
                        continue;
                    const one = says.outcome({ state: state, port: "22", text: "a\u202e %1\n  b" }, "nas");
                    verify(one.title.length > 5 && !/%[1-9]|undefined|[kK]ey (is|could)/.test(one.title), one.title);
                    verify(!/\u202e|%[2-9]|undefined|put on nas/.test(one.words + one.quoted), one.words);
                    compare(one.wrong, !["asked", "there", "done"].includes(state), state);
                    verify(one.actions.every(action => ["back", "again", "yes", "done"].includes(action.id)), state);
                    compare(one.actions.some(action => action.id === "yes"), state === "asked", state);
                    verify(!one.actions.some(action => action.id === "yes" && (action.primary || !action.held)),
                        "Return is no yes to what can be longer than the window");
                    if (["asked", "there", "done", "failed"].includes(state))
                        compare([one.words, one.quoted], ["nas says:", "a\ufffd %1\n  b"]);
                }
                for (const stage of ["login", "reached", "agreed"])
                    verify(says.working(stage).title.endsWith("..."));
                verify(says.stopped("login", "nas").endsWith("Nothing was changed on nas."));
            }
            verify(PromptRules.steps(false).stopped("reached", "nas").includes("Nothing"));
            verify(PromptRules.steps(false).stopped("agreed", "nas").includes("may be on nas"));
            verify(PromptRules.steps(true).stopped("reached", "nas").includes("may be gone from nas"));
        }

        function findText(item: Item, text: string): Item {
            if (item.text === text)
                return item;
            for (const child of item.children) {
                const found = findText(child, text);
                if (found)
                    return found;
            }
            return null;
        }

        function test_a_section_ends_the_search() {
            searched("focus");
            mouseClick(findChild(panel, "section4"));
            verify(!panel.finding);
            compare(panel.current, 4);
        }

        function test_focus() {
            panel.current = 0;
            press("clickFocus-false");
            compare(scene.asked, { clickFocus: false });
            verify(findChild(panel, "clickFocus-false").checked);
            verify(!findChild(panel, "clickFocus-true").checked);
        }

        function test_browsers() {
            panel.current = 0;
            press("browserTitle-false");
            compare(scene.asked, { browserTitle: false });
            compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0);
            press("browserColours-false");
            compare(scene.asked, { browserColours: false });
            compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0);
        }

        function test_own_buttons() {
            panel.current = 0;
            press("ownClose-false");
            compare(scene.asked, { ownClose: false });
            compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0);
        }

        function test_colours_at_the_login_screen() {
            panel.current = 0;
            panel.values = Look.settings("{}").values;
            verify(findChild(panel, "loginColours-true").checked, "on from the start");
            press("loginColours-false");
            compare(scene.asked, { loginColours: false });
            compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0);
        }

        // Every button and slider of these pages asks for something that the settings allow.
        function test_pointer_and_keyboard_data() {
            return [{ tag: "leftHanded", page: 4 }, { tag: "pointerAcceleration", page: 4 }, { tag: "padTap", page: 4 },
                { tag: "hidePointerTyping", page: 4 }, { tag: "mouseNatural", page: 4 }, { tag: "padNatural", page: 4 },
                { tag: "padDrag", page: 4 }, { tag: "padDragLock", page: 4 }, { tag: "padOffTyping", page: 4 }];
        }

        function test_pointer_and_keyboard(row) {
            panel.current = row.page;
            const wanted = !panel.values[row.tag];
            press(row.tag + "-" + wanted);
            compare(scene.asked, { [row.tag]: wanted });
            compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0);
        }

        readonly property var mice: [
            { name: "a-mouse", title: "A Mouse", pad: false, connected: true },
            { name: "b-pad", title: "B Pad", pad: true, connected: true }
        ]

        // A part of a line for the device alone.
        function ofDevice(line, name) {
            return findChild(findChild(panel, line), name);
        }

        function test_settings_for_one_device() {
            panel.current = 4;
            verify(!findChild(panel, "device").visible, "without a device there is nothing to set");
            panel.pointers = mice;
            compare(findChild(panel, "device").text, "A Mouse");
            verify(findChild(panel, "own-false").checked);
            verify(!findChild(panel, "ownSpeed").visible);
            pointerAsks.clear();
            press("device");
            compare(pointerAsks.count, 1);
            panel.showPointer("b-pad");
            panel.values = Object.assign({}, panel.values, { pointerSpeed: 4 });

            press("own-true");
            const usual = { name: "b-pad", pointerSpeed: 4, pointerAcceleration: true, leftHanded: false, natural: true };
            compare(scene.asked, { pointers: [usual] }, "it begins with what it followed");
            compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0);
            ofDevice("ownSpeed", "pointerSpeed").forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(scene.asked.pointers[0].pointerSpeed, 5);
            compare(panel.values.pointerSpeed, 4, "the others stay as they are");
            compare(ofDevice("ownSpeed", "pointerSpeed").from, -10);
            for (let i = 0; i < 6; i++)
                keyClick(Qt.Key_Left);
            compare(scene.asked.pointers[0].pointerSpeed, -1, "it goes below nought");
            for (const [line, button, setting, value] of [["ownAcceleration", "pointerAcceleration-false", "pointerAcceleration", false],
                    ["ownButton", "leftHanded-true", "leftHanded", true], ["ownScrolling", "natural-false", "natural", false]]) {
                const part = ofDevice(line, button);
                pressItem(part);
                compare(scene.asked.pointers[0][setting], value);
                verify(part.checked);
            }

            panel.showPointer("a-mouse");
            verify(!findChild(panel, "ownSpeed").visible);
            press("own-true");
            compare(scene.asked.pointers.map(own => own.name), ["b-pad", "a-mouse"]);
            press("own-false");
            compare(scene.asked.pointers.map(own => own.name), ["b-pad"], "the other keeps its own");
            compare(findChild(panel, "device").text, "A Mouse", "and the same one is still shown");
        }

        function test_a_device_that_is_plugged_in_takes_no_place() {
            panel.current = 4;
            panel.pointers = [mice[1]];
            compare(findChild(panel, "device").text, "B Pad");
            panel.pointers = mice;
            compare(findChild(panel, "device").text, "B Pad", "it was shown first");
            panel.pointers = [mice[0]];
            compare(findChild(panel, "device").text, "A Mouse", "but one that is gone is not");
            panel.pointers = mice;
            compare(findChild(panel, "device").text, "A Mouse");
        }

        function test_a_device_that_is_away() {
            panel.current = 4;
            panel.pointers = mice.map(mouse => Object.assign({}, mouse, { connected: mouse.name !== "b-pad" }));
            panel.showPointer("b-pad");
            verify(findChild(panel, "deviceAway").visible);
            panel.showPointer("a-mouse");
            verify(!findChild(panel, "deviceAway").visible);
        }

        function test_search_finds_a_device() {
            compare(searched("trackball"), []);
            panel.stopFinding();
            panel.pointers = mice;
            panel.showPointer("b-pad");
            compare(searched("trackball"), ["Pointing device: Devices, Pointer"]);
            panel.stopFinding();
            compare(searched("speed of the device"), [], "not before it has its own");
            panel.stopFinding();
            panel.values = Look.settings('{"pointers": [{"name": "b-pad"}]}').values;
            compare(searched("speed of the device"), ["Speed of the device: Devices, Pointer"]);
            keyClick(Qt.Key_Return);
            panel.pointers = [];
            panel.showPointer("");
            panel.pointers = mice;
            compare(findChild(panel, "device").text, "B Pad", "the first with its own is shown");
        }

        readonly property var twoScreens: [{ name: "eDP-1", title: "Own screen" }, { name: "DP-1", title: "Big screen" }]
            .map(screen => Object.assign({ width: 1920, height: 1080, modes: [],
                wanted: { on: true, mode: "preferred", scale: 1, turn: 0, x: null, y: null } }, screen))

        function test_windows_side_by_side_in_strip() {
            panel.current = 0;
            panel.screens = [twoScreens[0]];
            verify(!findChild(panel, "stripScreen").visible, "with one screen there is only the one line");
            findChild(panel, "stripWindows").forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(scene.asked, { stripWindows: 3 });
            compare(searched("side by side in strip"), ["Windows side by side in Strip: Appearance, Windows"]);
        }

        function test_a_number_for_one_screen() {
            panel.current = 0;
            panel.screens = twoScreens;
            compare(findChild(panel, "stripScreen").text, "Own screen");
            verify(!findChild(panel, "stripOwnLine").visible);
            stripAsks.clear();
            press("stripScreen");
            compare(stripAsks.count, 1);
            panel.showStripScreen("DP-1");
            press("stripOwn-true");
            compare(scene.asked, { stripScreens: [{ name: "DP-1", windows: 2 }] }, "it begins with the one for all");
            findChild(findChild(panel, "stripOwnLine"), "stripWindows").forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(scene.asked, { stripScreens: [{ name: "DP-1", windows: 3 }] });
            compare(panel.values.stripWindows, 2);
            compare(Look.settings(JSON.stringify(panel.values)).problems.length, 0);
            panel.screens = [twoScreens[0]];
            verify(findChild(panel, "stripScreen").visible, "a screen that is away keeps its number");
            panel.showStripScreen("DP-1");
            verify(findChild(panel, "stripScreenAway").visible);
            press("stripOwn-false");
            compare(scene.asked, { stripScreens: [] });
            verify(!findChild(panel, "stripScreen").visible);
        }

        function test_depth_of_windows() {
            // Each value has a slider, and for a mode a choice whether it has its own.
            const shown = name => findChild(panel, name).visible;
            press("depthDark-false");
            press("depthMode-");
            findChild(panel, "others").forceActiveFocus();
            keyClick(Qt.Key_Home);
            compare(scene.asked, { depth: [{ name: "light", others: 0 }] }, "off is at the far left");
            verify(!shown("othersOwn-true"));

            press("depthDark-true");
            verify(shown("depthUnseen"), "it says that these are not seen now");
            findChild(panel, "others").forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(scene.asked.depth, [{ name: "light", others: 0 }, { name: "dark", others: 15 }], "from the usual 14");

            press("depthMode-strip");
            verify(!shown("others"), "it has the value for all");
            press("othersOwn-true");
            compare(scene.asked.depth[2], { name: "dark-strip", others: 15 }, "it begins with that");
            verify(shown("others"));
            verify(!shown("behind"), "value by value");
            findChild(panel, "others").forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(scene.asked.depth[2], { name: "dark-strip", others: 16 });
            press("depthMode-grid");
            verify(!shown("others"), "a grid has none of it");
            press("depthMode-strip");
            press("othersOwn-false");
            compare(scene.asked.depth.length, 2);

            verify(shown("shadowOwn-true"));
            panel.values = Object.assign({}, panel.values, { gap: 0 });
            verify(!shown("shadowOwn-true") && shown("depthShadowless"), "windows that meet cast no shadow");
            press("depthMode-desktop");
            verify(shown("shadowOwn-true") && !shown("depthShadowless"));

            press("depthMode-");
            panel.values = Object.assign({}, panel.values, { dark: true });
            verify(!shown("depthUnseen"));
            compare(findChild(panel, "depthDark-true").checked, true);
            panel.values = Object.assign({}, panel.values, { dark: false });
            compare(findChild(panel, "depthDark-false").checked, true, "the page follows the look in use");

            verify(!shown("depthWaits"));
            panel.depthAble = false;
            verify(shown("depthWaits"));
            panel.depthAble = true;
            compare(searched("black gap"), ["Black gap around windows over others: Appearance, Depth"]);
        }

        function test_slider_steps() {
            panel.current = 4;
            findChild(panel, "repeatDelay").forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(scene.asked, { repeatDelay: 610 });
        }

        function test_facts() {
            panel.facts = { system: "Some Linux 1" };
            panel.current = 9;
            compare(findChild(panel, "fact-system").text, "Some Linux 1");
            verify(!findChild(panel, "fact-kernel"), "what is not known is left out");
            compare(findChild(panel, "stone").name, "mgem-symbolic", "the stone stands beside the name");
        }

        function test_the_way_to_the_usual_settings() {
            panel.find();
            for (const letter of "reset")
                keyClick(letter);
            keyClick(Qt.Key_Return);
            compare(panel.sections[panel.current].title, "About");
            usualAsks.clear();
            keyClick(Qt.Key_Space);
            compare(usualAsks.count, 1);
        }

        function test_name_of_the_computer() {
            panel.facts = { computer: "first" };
            panel.current = panel.sections.findIndex(section => section.title === "About");
            nameAsks.clear();
            const box = findChild(panel, "computerName"), button = findChild(panel, "rename");
            compare(box.text, "first");
            verify(!button.enabled, "it has that name already");
            const write = text => {
                box.takeFocus();
                box.select(100);
                for (const letter of text)
                    keyClick(letter);
            };
            write("bad-");
            press("rename");
            verify(findChild(panel, "misnamed").visible);
            write("new-1");
            verify(!findChild(panel, "misnamed").visible);
            compare(nameAsks.count, 0);
            keyClick(Qt.Key_Return);
            compare(nameAsks.signalArguments.map(given => given[0]), ["new-1"]);
            panel.naming = { busy: true };
            verify(!button.enabled && !box.enabled, "one at a time");

            panel.naming = { busy: false, trouble: "No." };
            panel.facts = { computer: "first" };
            compare(findChild(panel, "nameTrouble").text, "No.");
            verify(findChild(panel, "nameTrouble").visible);
            compare(box.text, "new-1", "what was typed is still there to try again");
            panel.naming = {};
            panel.facts = { computer: "new-1" };
            verify(!button.enabled);
            panel.facts = { computer: "third" };
            compare(box.text, "third", "nothing is being typed any more");
            panel.facts = {};
            verify(!box.visible);
        }

        function test_search_finds_the_name_of_the_computer() {
            panel.facts = { computer: "first" };
            compare(searched("hostname"), ["Name of the computer: About"]);
            panel.facts = {};
        }

        function test_title_bars_and_frame() {
            panel.current = 0;
            press("gridTitles");
            compare(scene.asked, { gridTitles: false });
            verify(!findChild(panel, "gridTitles").checked);
            verify(findChild(panel, "stripTitles").checked);
            press("activeFrame-false");
            compare(scene.asked, { activeFrame: false });
            verify(findChild(panel, "frameColour-theme").chosen);
            press("frameColour-ink");
            compare(scene.asked, { frameColour: "ink" });
            verify(!findChild(panel, "frameColour-theme").chosen);
        }

        function test_stacks_stay() {
            panel.current = 0;
            verify(findChild(panel, "stacksStay-false").checked);
            press("stacksStay-true");
            compare(scene.asked, { stacksStay: true });
            verify(findChild(panel, "stacksStay-true").checked);
        }

        function test_title_styles() {
            panel.current = 0;
            for (const setting of ["titleStyle", "tiledTitleStyle"]) {
                for (const style of Titles.names()) {
                    press(setting + "-" + style);
                    compare(scene.asked, { [setting]: style });
                    verify(findChild(panel, setting + "-" + style).name !== "", style + " has a name");
                    verify(findChild(panel, setting + "-" + style).chosen);
                }
            }
            verify(!findChild(panel, "titleStyle-lines").chosen);
        }

        function test_choices_by_the_keyboard() {
            panel.current = 0;
            const at = style => findChild(panel, "titleStyle-" + style);
            const ring = style => findChild(at(style), "ring");
            waitForPolish(panel.Window.window);
            at("lines").forceActiveFocus();
            verify(at("lines").chosen);
            verify(ring("lines").visible && ring("lines").focused, "the chosen one shows the keyboard too");
            for (const [key, style] of [[Qt.Key_Right, "fine"], [Qt.Key_Down, "slanted"], [Qt.Key_Left, "double"],
                    [Qt.Key_Left, "bars"], [Qt.Key_Up, "bars"], [Qt.Key_Down, "crossed"]]) {
                keyClick(key);
                verify(at(style).activeFocus, style);
            }
            verify(!ring("lines").focused);
            verify(ring("lines").visible, "it is still the chosen one");
            compare(scene.asked, {}, "going there chooses nothing");
            keyClick(Qt.Key_Tab);
            verify(findChild(panel, "tiledTitleStyle-ink").activeFocus, "Tab goes on to the next line, to what is chosen");
            keyClick(Qt.Key_Backtab);
            verify(at("lines").activeFocus);
            const theme = findChild(panel, "theme-mono");
            verify(theme.activeFocusOnTab, "with none chosen the first can be reached");
        }

        function test_what_a_choice_belongs_to() {
            compare(findChild(panel, "titleStyle-dots").Accessible.name, "Active window's title: Dots");
            compare(findChild(panel, "tiledTitleStyle-dots").Accessible.name, "Active window's title in Strip and Grid: Dots");
            compare(findChild(panel, "otherFrames-ink").Accessible.name, "Other frames' colour: Ink");
        }

        function test_pictures_on_whole_pixels() {
            for (const ratio of [1, 1.25, 1.5, 2]) {
                panel.pixels.ratio = ratio;
                waitForPolish(panel.Window.window);
                for (const style of Titles.names()) {
                    const item = findChild(panel, "titleStyle-" + style);
                    for (const value of [item.x, item.y, item.width, item.height])
                        fuzzyCompare(value * ratio, Math.round(value * ratio), 1e-6, `${style} at ${ratio}`);
                }
            }
            panel.pixels.ratio = 1;
        }

        function test_no_style_for_titles_that_are_not_there() {
            const tiled = "Active window's title in Strip and Grid: Appearance, Windows";
            verify(searched("title pattern").includes(tiled));
            panel.stopFinding();
            panel.values = Object.assign({}, panel.values, { stripTitles: false });
            verify(searched("title pattern").includes(tiled), "a grid still has them");
            panel.stopFinding();
            panel.values = Object.assign({}, panel.values, { gridTitles: false });
            compare(searched("title pattern"), ["Active window's title: Appearance, Windows"]);
            keyClick(Qt.Key_Return);
            tryVerify(() => findChild(panel, "titleStyle-lines").activeFocus);
            verify(!findChild(panel, "tiledTitleStyle-ink").visible);
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Space);
            compare(scene.asked, { titleStyle: "fine" });
        }

        function test_frame_colours_are_allowed() {
            panel.current = 0;
            for (const setting of ["frameColour", "otherFrames"]) {
                for (const name of ["theme", "ink", "#2f6bff", "#d6336c", "#f2b705"]) {
                    press(setting + "-" + name);
                    compare(scene.asked, { [setting]: name });
                    compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0, name);
                }
            }
        }

        function test_other_frames_can_be_left_out() {
            panel.current = 0;
            press("otherFrames-none");
            compare(scene.asked, { otherFrames: "none" });
            verify(findChild(panel, "otherFrames-none").chosen);
            verify(!findChild(panel, "frameColour-none"), "the active one always has a colour");
        }

        function test_stack_colours() {
            panel.current = 0;
            for (const [setting, name] of [["stackActive", "Stacks: window in front"], ["stackOther", "Stacks: other windows"]]) {
                verify(findChild(panel, setting + "-theme").chosen);
                compare(findChild(panel, setting + "-ink").Accessible.name, name + ": Ink");
                for (const value of ["ink", "#2f6bff", "theme"]) {
                    press(setting + "-" + value);
                    compare(scene.asked, { [setting]: value });
                    verify(findChild(panel, setting + "-" + value).chosen);
                    compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0, value);
                }
                verify(!findChild(panel, setting + "-none"), "a part always has a colour");
            }
        }

        function test_own_colours() {
            for (const [page, setting] of [[0, "deskColour"], [0, "accentColour"], [0, "frameColour"], [0, "otherFrames"], [0, "stackActive"],
                    [0, "stackOther"]]) {
                panel.current = page;
                colourAsks.clear();
                press(setting + "-own");
                compare(colourAsks.signalArguments[0][0], setting);
                panel.values = Object.assign({}, panel.values, { [setting]: "#102030" });
                verify(findChild(panel, setting + "-#102030").chosen, "it has a dot of its own");
                waitForRendering(panel);
                const line = findChild(panel, setting + "-own").parent;
                verify(line.implicitWidth <= line.width, "and the line has room for it");
                press(setting + "-theme");
                compare(scene.asked, { [setting]: "theme" });
                verify(!findChild(panel, setting + "-#102030"));
            }
        }

        function test_accent_colour() {
            verify(findChild(panel, "accentColour-theme").chosen);
            compare(findChild(panel, "accentColour-theme").Accessible.name, "Accent colour: The theme's colour");
            for (const value of ["#2f6bff", "#8e5cd9", "#d6336c", "#e8730c", "#f2b705", "theme"]) {
                press("accentColour-" + value);
                compare(scene.asked, { accentColour: value });
                verify(findChild(panel, "accentColour-" + value).chosen);
                compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0, value);
            }
            compare(searched("accent colour")[0], "Accent colour: Appearance, Look");
        }

        function test_colour_by_its_sliders() {
            colours.colour = "#2f6bff";
            const at = name => findChild(colours, name).value;
            compare([at("hue"), at("saturation"), at("brightness")], [223, 82, 100]);
            compare(findChild(colours, "sample").color, Qt.color("#2f6bff"));
            findChild(colours, "brightness").forceActiveFocus();
            keyClick(Qt.Key_Home);
            compare(colours.colour, "#000000");
            keyClick(Qt.Key_End);
            compare([at("hue"), at("saturation")], [223, 82], "black does not lose the hue");
            findChild(colours, "saturation").forceActiveFocus();
            keyClick(Qt.Key_Home);
            compare(colours.colour, "#ffffff");
            compare(at("hue"), 223, "nor does white");
        }

        function test_colour_by_its_code() {
            const code = findChild(colours, "code");
            colours.colour = "#000000";
            compare(code.text, "#000000");
            code.takeFocus();
            code.select(7);
            for (const letter of "4FC36b")
                keyClick(letter);
            compare(colours.colour, "#4fc36b", "just as it was typed");
            compare(findChild(colours, "hue").value, 134);
            keyClick(Qt.Key_Backspace);
            compare(colours.colour, "#4fc36b", "half a code changes nothing");
            keyClick(Qt.Key_Return);
            compare(code.text, "#4fc36b");
        }

        function test_sliders_know_their_limits_data() {
            const pages = [["fontSize", "barFontSize", "terminalFontSize", "fixedFontSize", "corners"], ["gap", "frameWidth"],
                ["pointerSpeed", "hidePointer", "volumeStep"], ["repeatDelay", "repeatRate"]];
            return [].concat(...pages.map((names, page) => names.map(name => ({ tag: name, page: page < 2 ? 0 : 4 }))));
        }

        function test_sliders_know_their_limits(row) {
            panel.current = row.page;
            findChild(panel, row.tag).forceActiveFocus();
            keyClick(Qt.Key_End);
            const most = scene.asked[row.tag];
            compare(Look.settings(JSON.stringify({ [row.tag]: most })).problems.length, 0);
            compare(Look.settings(JSON.stringify({ [row.tag]: most + 1 })).problems.length, 1);
        }

        function test_notice() {
            const before = panel.view.height, notice = findChild(panel, "notice");
            verify(!notice.visible);
            panel.notice = "The file has a mistake in it and is left as it is.";
            verify(notice.visible);
            tryVerify(() => panel.view.height < before, 1000, "the section makes room for it");
            panel.notice = "";
        }

        function test_buttons() {
            press("save");
            press("cancel");
            press("font");
            compare([saves.count, cancels.count, fontAsks.count], [1, 1, 1]);
        }

        function test_cancel_says_close_while_there_is_nothing_to_take_back() {
            const button = findChild(panel, "cancel");
            compare(button.text, "Close");
            panel.undoable = true;
            compare(button.text, "Cancel");
            panel.undoable = false;
        }

        function test_list() {
            list.showCurrent();
            compare(list.currentIndex, 1);
            keyClick(Qt.Key_Down);
            compare(scene.picked, "", "moving through the list changes nothing yet");
            keyClick(Qt.Key_Return);
            compare(scene.picked, "GAMMA");
            mouseClick(findChild(list, "item0"));
            compare(scene.picked, "ALPHA");
            for (const letter of "gamma t")
                keyClick(letter);
            compare(list.currentIndex, 3, "typing goes to a name");
            compare(scene.picked, "ALPHA");
        }

        function test_layouts() {
            panel.current = 4;
            panel.computer = { layouts: ["us", "se"], options: [] };
            panel.layouts = [{ value: "us", name: "English (US)" }];
            verify(findChild(panel, "computerLayouts").checked);
            // The new lines are put in their places a moment later.
            const top = name => findChild(panel, name).mapToItem(panel, 0, 0).y;
            tryVerify(() => top("remove1") > top("remove0"));
            compare(findChild(panel, "layout0").text, "English (US)");
            verify(findChild(panel, "layoutSwitch-grp:alt_shift_toggle").checked);
            press("up1");
            compare(scene.asked, { layouts: "se,us" });
            verify(!findChild(panel, "computerLayouts").checked);
            press("remove0");
            compare(scene.asked, { layouts: "us" });
            verify(!findChild(panel, "remove0").visible, "the last one stays");
            press("addLayout");
            compare(layoutAsks.count, 1);
            press("computerLayouts");
            compare(scene.asked, { layouts: "" });
        }

        function test_displays() {
            const screen = (name, x) => ({ name: name, title: name, width: 1920, height: 1080,
                modes: ["1920x1080@60.00", "1280x720@60.00"],
                wanted: { on: true, mode: "preferred", scale: 1, turn: 0, x: x, y: 0 } });
            panel.current = 1;
            panel.screens = [screen("A", 0), screen("B", 1920)];
            const top = name => findChild(panel, name).mapToItem(panel, 0, 0).y;
            tryVerify(() => top("apply") > top("mode") && top("mode") >= top("map") + findChild(panel, "map").height);
            verify(!findChild(panel, "apply").enabled);
            press("screen1");
            compare(panel.screen.name, "B");
            press("turn1");
            panel.setMode("1280x720@60.00");
            press("apply");
            const wanted = JSON.parse(applies.signalArguments[0][0]);
            compare([wanted.A.turn, wanted.B.turn, wanted.B.mode], [0, 1, "1280x720@60.00"]);
            verify(ScreenRules.checked(applies.signalArguments[0][0]), "the shell takes it");
            compare(findChild(panel, "map").main, "A", "the first, until one is chosen");
            press("main");
            compare(findChild(panel, "map").main, "B");
            press("screen-false");
            verify(!panel.screen.wanted.on);
            compare(findChild(panel, "map").main, "A", "one that is off is not the main one");
            press("undoScreens");
            verify(panel.screen.wanted.on);
            press("mode");
            compare(modeAsks.count, 1);
            const box = findChild(panel, "screen1");
            waitForPolish(panel.Window.window);
            panel.reveal(box);
            mousePress(box, 10, 10);
            mouseMove(box, -40, 10);
            mouseMove(box, -200, 10);
            mouseRelease(box, 10, 10);
            compare([panel.screen.wanted.x, findChild(panel, "apply").enabled], [0, true], "dragged to the other side");
        }

        function test_refresh_rates() {
            const screen = (name, internal, canVary, wanted) => ({ name: name, title: name, width: 1920, height: 1080,
                internal: internal, canVary: canVary,
                modes: ["1920x1080@144.00", "1920x1080@60.00", "1280x720@60.00"],
                wanted: Object.assign({ on: true, mode: "preferred", scale: 1, turn: 0, x: 0, y: 0, vrr: "off",
                    battery: 0 }, wanted) });
            panel.current = 1;
            panel.screens = [screen("eDP-1", true, false), screen("DP-1", false, true, { x: 1920 })];
            verify(findChild(panel, "batteryLine").visible);
            verify(!findChild(panel, "vrrLine").visible, "only where the screen can do it");
            verify(!findChild(panel, "vrrWords").visible);
            compare([findChild(panel, "battery0").text, findChild(panel, "battery1").text], ["Same", "60 Hz"]);
            verify(findChild(panel, "battery0").checked);
            press("battery1");
            verify(findChild(panel, "battery1").checked && !findChild(panel, "battery0").checked);
            press("screen1");
            verify(!findChild(panel, "batteryLine").visible, "another screen has no rate for the battery");
            verify(findChild(panel, "vrrLine").visible && findChild(panel, "vrrWords").visible);
            verify(findChild(panel, "vrr-off").checked);
            press("vrr-full");
            verify(findChild(panel, "vrr-full").checked);
            press("apply");
            const wanted = ScreenRules.checked(applies.signalArguments[applies.count - 1][0]);
            compare([wanted["eDP-1"].battery, wanted["eDP-1"].vrr], [60, undefined]);
            compare([wanted["DP-1"].battery, wanted["DP-1"].vrr], [undefined, "full"]);
            // At a resolution without that rate it is as if none were chosen.
            panel.screens = [screen("eDP-1", true, false, { mode: "1920x1080@144.00", battery: 48 })];
            verify(findChild(panel, "battery0").checked);
            compare(searched("vrr"), []);
            panel.stopFinding();
            panel.screens = [screen("eDP-1", true, true)];
            compare(searched("vrr"), ["Variable refresh rate: Displays"]);
            panel.stopFinding();
            compare(searched("on battery hz"), ["Refresh rate on battery: Displays"]);
        }

        function test_sound() {
            const entry = (id, volume, muted) =>
                ({ id: id, name: "n" + id, title: "Title " + id, volume: volume, muted: muted });
            const speakers = entry(40, 50.4, false), microphone = entry(41, 130, true);
            panel.current = 2;
            verify(!findChild(panel, "output").enabled, "without a device there is nothing to choose");
            verify(!findChild(panel, "outputVolume").enabled);
            panel.sound = { output: speakers, outputs: [speakers], input: microphone, inputs: [microphone],
                programs: [entry(50, 100, false), entry(51, 20, false)], level: 0.5 };
            compare(findChild(panel, "output").text, "Title 40");
            compare(findChild(panel, "outputVolume").value, 50);
            compare(findChild(panel, "inputVolume").value, 100, "the knob stays on the slider");
            verify(findChild(panel, "inputMute").checked);
            const level = findChild(panel, "level");
            fuzzyCompare(level.width, level.parent.width / 2, 1);
            const top = name => findChild(panel, name).mapToItem(panel, 0, 0).y;
            tryVerify(() => top("program1Volume") > top("program0Volume"));

            const asked = () => soundAsks.signalArguments[soundAsks.count - 1];
            findChild(panel, "outputVolume").forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare([asked()[0], asked()[1]], [40, { volume: 51 }]);
            press("inputMute");
            compare([asked()[0], asked()[1]], [41, { muted: false }]);
            press("program1Mute");
            compare([asked()[0], asked()[1]], [51, { muted: true }]);
            const slider = findChild(panel, "program1Volume");
            panel.sound = Object.assign({}, panel.sound, { programs: [entry(50, 100, false), entry(51, 30, false)] });
            compare(findChild(panel, "program1Volume"), slider, "a slider stays while it is moved");
            press("input");
            compare(deviceAsks.signalArguments[0][0], "input");
            panel.sound = {};
        }

        function test_power() {
            panel.current = 3;
            verify(!findChild(panel, "battery").visible);
            verify(!findChild(panel, "source-battery").visible, "without a battery there is one set of times");
            verify(!findChild(panel, "lid-none").visible);
            verify(!findChild(panel, "profile-saver"));
            findChild(panel, "mainsSleep").forceActiveFocus();
            keyClick(Qt.Key_Right);
            compare(scene.asked, { mainsSleep: 5 });

            panel.power = { battery: { percent: 63, charging: false, seconds: 7500 }, unplugged: true,
                profiles: ["saver", "balanced"], profile: "balanced" };
            compare(findChild(panel, "battery").text, "63%, 2 h 5 min left");
            verify(findChild(panel, "profile-balanced").checked);
            verify(!findChild(panel, "profile-performance"));
            const top = name => findChild(panel, name).mapToItem(panel, 0, 0).y;
            tryVerify(() => top("lid-none") > top("powerKey-none") && top("batteryDim") > top("source-battery"));
            press("profile-saver");
            compare(profileAsks.signalArguments[0][0], "saver");
            findChild(panel, "batteryOff").forceActiveFocus();
            keyClick(Qt.Key_Home);
            compare(scene.asked, { batteryOff: 0 });
            press("source-mains");
            verify(findChild(panel, "mainsOff"), "the other times are shown");
            for (const name of ["powerKey-sleep", "powerKey-none", "lid-none"]) {
                press(name);
                compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0, name);
                verify(findChild(panel, name).checked);
            }
            panel.power = {};
        }

        function test_special_keys_data() {
            return ["layoutSwitch-grp:ctrl_shift_toggle", "layoutSwitch-grp:caps_toggle", "capsLock-none", "capsLock-ctrl:nocaps",
                "capsLock-caps:escape", "composeKey-none", "composeKey-compose:ralt", "composeKey-compose:menu"].map(name => ({ tag: name }));
        }

        function test_special_keys(row) {
            const [setting, value] = row.tag.split("-");
            panel.current = 4;
            panel.computer = { layouts: ["us", "se"], options: [] };
            press(row.tag);
            compare(scene.asked, { [setting]: value });
            compare(Look.settings(JSON.stringify(scene.asked)).problems.length, 0);
        }
    }
}
