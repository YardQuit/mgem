// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Hyprland
import Mgem.Programs
import Mgem.Settings
import Mgem.Toolkit

TestCase {
    name: "Look"
    readonly property var computer: Keyboard.computer("", "")

    function test_empty_settings_are_the_usual_ones() {
        const found = Look.settings("{}");
        compare(found.values, { theme: "green", dark: false, font: "Cascadia Mono NF", fontSize: 14, barFont: "", barFontSize: 0, terminalFont: "",
            terminalFontSize: 0, fixedFont: "", fixedFontSize: 0, documentFont: "", documentFontSize: 0, firstMenu: "logo", barParts: [], barHidden: "", background: [], notDisturbed: false, notices: [], corners: 9, depth: [],
            stripLayouts: [], stripUses: [], windowSizes: [], sizeFramed: false, programList: false, collections: [], programCategories: [],
            iconSize: 48, sheets: 2, gap: 10, stripTitles: true, gridTitles: true, stripWindows: 2, stripScreens: [], titleStyle: "lines", tiledTitleStyle: "ink", activeFrame: true, frameColour: "theme", otherFrames: "theme", stackActive: "theme", stackOther: "theme", deskColour: "theme", accentColour: "theme",
            screenshotPointer: false, screenshotFrame: true, screenshotDelay: 0, recordPointer: true, pickerForm: "hex", textWrap: true, textNumbers: true,
            frameWidth: 3, wallpaper: "", wallpaperToned: false, loginColours: true, fileView: "icons", fileOrder: "name", oneClick: false, stacksStay: false, clickFocus: true, browserTitle: true, browserColours: true, ownClose: true, volumeStep: 2, pointerSpeed: 0,
            pointerAcceleration: true, leftHanded: false, pointers: [], hidePointer: 0, hidePointerTyping: false, mouseNatural: false,
            padNatural: true, padTap: true, padDrag: true, padDragLock: false, padOffTyping: true, repeatDelay: 600,
            repeatRate: 25, layouts: "", layoutSwitch: "", capsLock: "", composeKey: "",
            mainsDim: 10, mainsOff: 15, mainsSleep: 0, batteryDim: 3, batteryOff: 5, batterySleep: 15,
            powerKey: "", lockAfter: 15, sleepLocks: true, fingerUnlock: true, lid: "", keyReminder: true,
            keyServer: "hkps://keys.openpgp.org",
            region: "", clockHours: "", clockSeconds: false, clockDate: true, clockTime: true, clockWeek: false, weekStart: "",
            terminalRemote: true, prompt: true, promptSudo: true, promptRemote: true, promptContainer: true, promptGit: true, promptCounts: true,
            promptTime: true, promptFolders: 3, promptLines: 2 });
        compare(found.problems.length, 0);
        verify(!found.broken);
    }

    function test_ink_can_always_be_read() {
        const inkOf = (paper, ink) => Look.theme(JSON.stringify({ light: { paper: paper, ink: ink } }), false);
        compare(inkOf("#ffffff", "#ffffff").values.ink, "#000000");
        compare(inkOf("#101010", "#151515").values.ink, "#ffffff");
        compare(inkOf("#101010", "#151515").problems.length, 1);
        compare(inkOf("#808080", "#808080").values.ink, "#000000");
        compare(inkOf("#fafafa", "#404040").values.ink, "#404040", "a grey that can be read stays");
        compare(inkOf("#fafafa", "#404040").problems, []);
    }

    // "mgem reset" has to know every setting that this has, and the theme that is the usual one.
    function test_each_setting_is_in_a_part() {
        const request = new XMLHttpRequest();
        request.open("GET", Qt.resolvedUrl("../helpers/cmd/mgem-reset/parts.go"), false);
        request.send();
        // The first list of each part has its settings, the second its files.
        const lists = request.responseText.match(/", \[\]string\{[^}]*\}, (nil|\[\]string)/g), text = lists.join("");
        compare(lists.length, 5);
        // Those of the whole file, that nobody is shut out by. A new setting goes into a part or in here.
        const rest = ["loginColours", "notDisturbed", "notices", "fileView", "fileOrder", "textWrap", "textNumbers", "volumeStep", "stripLayouts",
            "mainsDim", "mainsOff", "mainsSleep", "batteryDim", "batteryOff", "batterySleep", "powerKey", "lockAfter", "sleepLocks",
            "fingerUnlock", "lid", "keyReminder", "keyServer", "region", "clockHours", "clockSeconds", "clockDate",
            "clockTime", "clockWeek", "weekStart", "screenshotPointer", "screenshotFrame", "screenshotDelay",
            "recordPointer", "pickerForm", "programList", "collections", "programCategories"];
        const known = Object.keys(Look.settings("{}").values), quoted = text.match(/"[A-Za-z]+"/g).map(name => name.slice(1, -1));
        for (const name of known)
            verify(quoted.includes(name) !== rest.includes(name), name);
        // What older settings have in place of a newer one goes with that.
        const older = ["deskWord", "shadow", "dimOthers"];
        for (const name of quoted)
            verify(known.includes(name) || older.includes(name), name);
        verify(request.responseText.includes(`"${Look.settings("{}").values.theme}.json"`));
    }

    function test_settings_are_read() {
        const found = Look.settings('{"theme": "night", "fontSize": 16, "gap": 0, "later": true}');
        compare(found.values.theme, "night");
        compare(found.values.fontSize, 16);
        compare(found.values.gap, 0);
        compare(found.values.corners, 9);
        compare(found.problems.length, 0);
    }

    function test_the_first_menu_of_older_settings() {
        const menu = given => Look.settings(JSON.stringify(given)).values.firstMenu;
        compare(menu({ deskWord: true }), "name");
        compare(menu({ deskWord: false }), "logo");
        compare(menu({ deskWord: true, firstMenu: "both" }), "both", "what is chosen now goes before it");
        compare(menu({ deskWord: "yes", firstMenu: "none" }), "logo");
        compare(Look.settings('{ "firstMenu": "none" }').problems.length, 1);
    }

    function test_a_size_can_be_left_to_the_system() {
        const found = Look.settings('{"barFontSize": 0, "terminalFontSize": 0, "terminalFont": ""}');
        compare(found.problems.length, 0);
        compare(found.values.barFontSize, 0);
        compare(Look.settings('{"fontSize": 0}').values.fontSize, 10, "but not that of the system");
    }

    function test_places_of_background_programs() {
        let values = Look.settings("{}").values;
        compare(Look.placeOf(values, "steam"), "bar", "one that is new is shown");
        const put = (program, place) => values = Look.settings(JSON.stringify({
            background: Look.withPlace(values, program, place) })).values;
        put("steam", "list");
        put("discord", "hidden");
        compare([Look.placeOf(values, "steam"), Look.placeOf(values, "discord")], ["list", "hidden"]);
        put("steam", "bar");
        compare(values.background, [{ name: "discord", place: "hidden" }], "the usual place is not kept");
        for (let i = 0; i < 70; i++)
            put("p" + i, "hidden");
        compare([values.background.length, Look.placeOf(values, "p69"), Look.placeOf(values, "discord")], [64, "hidden", "bar"]);
        compare(Look.settings('{"background": [{"name": "a", "place": "../x"}, {"name": "b\\nc"}, 4, null]}').values.background,
            [{ name: "a", place: "bar" }]);
        compare(Look.settings('{"background": "all"}').values.background, []);
    }

    function test_notices_of_programs() {
        let values = Look.settings("{}").values;
        compare([values.notDisturbed, Look.noticesOf(values, "Mail")], [false, "yes"]);
        const choose = (program, show) => values = Look.settings(JSON.stringify({ notices: Look.withNotices(values, program, show) })).values;
        choose("Mail", "keep");
        choose("org.box.App", "never");
        compare([Look.noticesOf(values, "Mail"), Look.noticesOf(values, "org.box.App")], ["keep", "never"]);
        choose("Mail", "yes");
        compare(values.notices, [{ name: "org.box.App", show: "never" }], "the usual choice is not kept");
        compare(Look.settings('{"notices": [{"name": "a", "show": "loud"}, {"name": "b\\nc", "show": "keep"}]}').values.notices
            .filter(one => one.show !== "yes" && one.name !== ""), []);
    }

    function bar(found) {
        return Look.settings(JSON.stringify(found)).values;
    }

    readonly property var usual: ["background", "notices", "windows", "workspaces", "applet:a", "applet:b", "awake", "vpn",
        "layout", "bluetooth", "network", "volume", "battery", "clock"]

    function test_the_usual_places_of_the_menu_bar() {
        compare(Look.barLayout(bar({}), ["a", "b"]), { left: [], centre: [], right: usual, hidden: [] });
        verify(!Look.hides(bar({}), "clock"));
    }

    function test_old_settings_of_the_menu_bar() {
        const values = bar({ barHidden: "clock,applet:a,nothing" });
        const layout = Look.barLayout(values, ["a", "b"]);
        compare(layout.hidden, ["applet:a", "clock"]);
        compare(layout.right, usual.filter(part => !["applet:a", "clock"].includes(part)));
        verify(Look.hides(values, "clock") && Look.hides(values, "applet:a") && !Look.hides(values, "applet:b"));
        // The new form goes before it, part by part, and the rest of the old one still counts.
        const moved = bar({ barHidden: "clock,volume", barParts: [{ name: "clock", zone: "centre" }] });
        compare([Look.zoneOf(moved, "clock"), Look.zoneOf(moved, "volume")], ["centre", "hidden"]);
    }

    function test_zones_of_the_menu_bar() {
        const values = bar({ barParts: [{ name: "clock", zone: "right" }, { name: "workspaces", zone: "left" },
            { name: "volume", zone: "right" }, { name: "applet:gone", zone: "left" }, { name: "newer", zone: "centre" },
            { name: "doing", zone: "left" }, { name: "battery", zone: "hidden" }] });
        const layout = Look.barLayout(values, ["a"]);
        compare(layout.left, ["workspaces"], "what is not installed or not known takes no room");
        compare(layout.centre, []);
        compare(layout.hidden, ["battery"]);
        // What is not named comes to the right, before the first there that it usually stands before.
        compare(layout.right, ["background", "notices", "windows", "applet:a", "awake", "vpn", "layout", "clock",
            "bluetooth", "network", "volume"]);
    }

    // A bar that was arranged before there was a network in it gets it beside the volume.
    function test_the_network_stands_beside_the_volume() {
        const layout = list => Look.barLayout(bar({ barParts: list }), []);
        const at = (name, zone) => ({ name: name, zone: zone });
        compare(layout([at("volume", "left")]).left, ["bluetooth", "network", "volume"]);
        compare(layout([at("clock", "right"), at("volume", "right"), at("battery", "right")]).right.slice(-3),
            ["network", "volume", "battery"]);
        const away = layout([at("volume", "hidden")]);
        compare([away.hidden, away.right.includes("network")], [["volume"], true]);
        compare(layout([at("network", "centre"), at("volume", "left")]).centre, ["bluetooth", "network"],
            "where it was put");
        compare(Look.barLayout(bar({ barHidden: "network" }), []).hidden, ["network"]);
    }

    // Bluetooth came after the network and belongs with it, and where that is not shown, where it would have stood.
    function test_bluetooth_stands_beside_the_network() {
        const layout = list => Look.barLayout(bar({ barParts: list }), []);
        const at = (name, zone) => ({ name: name, zone: zone });
        compare(layout([]).right.slice(-5), ["bluetooth", "network", "volume", "battery", "clock"]);
        compare(layout([at("network", "left")]).left, ["bluetooth", "network"]);
        compare(layout([at("volume", "left")]).left, ["bluetooth", "network", "volume"]);
        compare(layout([at("network", "hidden"), at("volume", "centre")]).centre, ["bluetooth", "volume"]);
        compare(layout([at("network", "hidden"), at("volume", "hidden")]).right.slice(-3),
            ["bluetooth", "battery", "clock"]);
        compare(layout([at("bluetooth", "centre")]).centre, ["bluetooth"], "where it was put");
        const without = Look.barLayout(bar({ barHidden: "bluetooth" }), []);
        compare([without.hidden, without.right.includes("network")], [["bluetooth"], true]);
    }

    function test_gaps_of_the_menu_bar() {
        let text = JSON.stringify({ barHidden: "vpn" });
        const layout = () => Look.barLayout(Look.settings(text).values, []);
        const save = list => text = Look.changed(text, { barParts: list });
        const add = (zone, before) => {
            const values = Look.settings(text).values, name = Look.newGap(values);
            save(Look.withZone(values, [], name, zone, before));
            return name;
        };
        compare(add("right", "clock"), "gapa");
        // An older version accepts a name of small letters, and keeps what it does not know.
        verify(/^[a-z]+$/.test("gapa") && /^[a-z]+$/.test("gapp"));
        compare(add("right", "clock"), "gapb", "several");
        compare(add("left", ""), "gapc");
        compare([layout().left, layout().right.slice(-3)], [["gapc"], ["gapa", "gapb", "clock"]]);
        compare(Look.settings(text).problems, []);
        save(Look.withZone(Look.settings(text).values, [], "gapa", "centre", ""));
        compare(layout().centre, ["gapa"], "moved as other parts are");
        save(Look.withZone(Look.settings(text).values, [], "gapa", "hidden", ""));
        verify(!text.includes("gapa") && !layout().hidden.includes("gapa"), "and taken out");
        compare(add("right", ""), "gapa", "its name is free again");
        // No more than there can be.
        while (Look.newGap(Look.settings(text).values) !== "")
            add("right", "");
        compare(layout().left.concat(layout().right).filter(part => Look.isGap(part)).length, 16);
        verify(!Look.isGap("gapq") && !Look.isGap("gap") && !Look.isGap("clock"));
        // One that was written by hand as not shown is in no box, and its name can be used.
        const values = bar({ barParts: [{ name: "gapa", zone: "hidden" }] });
        compare(Look.barLayout(values, []).hidden, []);
        compare(Look.newGap(values), "gapa");
    }

    function test_a_damaged_list_of_the_menu_bar_data() {
        return [
            { tag: "a text", given: "clock" }, { tag: "a number", given: 4 }, { tag: "null", given: null },
            { tag: "an object", given: { clock: "left" } }, { tag: "of texts", given: ["clock", null, 3, []] },
            { tag: "a path", given: [{ name: "applet:../x", zone: "left" }] }
        ];
    }

    function test_a_damaged_list_of_the_menu_bar(row) {
        const found = Look.settings(JSON.stringify({ barParts: row.given }));
        compare(Look.barLayout(found.values, []), Look.barLayout(bar({}), []));
        verify(found.problems.length > 0);
    }

    function test_doubles_and_wrong_zones_of_the_menu_bar() {
        const values = bar({ barParts: [{ name: "clock", zone: "left" }, { name: "clock", zone: "centre" },
            { name: "vpn", zone: "top" }] });
        compare(Look.barLayout(values, []).left, ["clock"]);
        compare(Look.zoneOf(values, "vpn"), "right");
        const many = Array.from({ length: 80 }, (_, i) => ({ name: "applet:n" + i, zone: "left" }));
        compare(bar({ barParts: many }).barParts.length, 64);
    }

    function test_moving_parts_of_the_menu_bar() {
        let text = JSON.stringify({ barHidden: "vpn", barParts: [{ name: "applet:gone", zone: "left", note: "mine" }] });
        const move = (part, zone, before) => {
            const values = Look.settings(text).values;
            text = Look.changed(text, { barParts: Look.withZone(values, ["a"], part, zone, before) });
            return Look.barLayout(Look.settings(text).values, ["a"]);
        };
        let layout = move("clock", "centre", "");
        compare(layout.centre, ["clock"]);
        compare(layout.hidden, ["vpn"], "what was chosen before stays");
        layout = move("volume", "right", "notices");
        compare(layout.right, ["background", "volume", "notices", "windows", "workspaces", "applet:a",
            "awake", "layout", "bluetooth", "network", "battery"]);
        layout = move("vpn", "left", "");
        compare([layout.left, layout.hidden], [["vpn"], []]);
        layout = move("applet:a", "hidden", "");
        compare(layout.hidden, ["applet:a"]);
        layout = move("workspaces", "left", "vpn");
        compare(layout.left, ["workspaces", "vpn"]);
        const gone = JSON.parse(text).barParts.find(one => one.name === "applet:gone");
        compare([gone.zone, gone.note], ["left", "mine"], "what is not installed now keeps its place");
        compare(Look.barLayout(Look.settings(text).values, ["gone", "a"]).left[0], "applet:gone");
    }

    function test_wrong_values_data() {
        return [
            { tag: "too large", key: "gap", given: 900, value: 32 },
            { tag: "too small", key: "gap", given: -1, value: 0 },
            { tag: "not whole", key: "corners", given: 4.6, value: 5 },
            { tag: "text for a number", key: "gap", given: "10", value: 10 },
            { tag: "no value", key: "gap", given: null, value: 10 },
            { tag: "text for yes or no", key: "dark", given: "yes", value: false },
            { tag: "a path as a theme", key: "theme", given: "../../etc/passwd", value: "green" },
            { tag: "an empty theme", key: "theme", given: "", value: "green" },
            { tag: "a list as a theme", key: "theme", given: ["night"], value: "green" },
            { tag: "a line break in a font", key: "font", given: "A\nB", value: "Cascadia Mono NF" },
            { tag: "a colour that is none", key: "frameColour", given: "red", value: "theme" },
            { tag: "a desk of ink", key: "deskColour", given: "ink", value: "theme" },
            { tag: "code for a colour", key: "frameColour", given: "#000000\"", value: "theme" },
            { tag: "code for a region", key: "region", given: "sv_SE; id", value: "" },
            { tag: "hours of no clock", key: "clockHours", given: "13", value: "" },
            { tag: "a day no week begins with", key: "weekStart", given: "friday", value: "" },
            { tag: "a quote in a font", key: "font", given: "A\"B", value: "Cascadia Mono NF" },
            { tag: "a quote in a terminal's font", key: "terminalFont", given: "A\"B", value: "" },
            { tag: "a bar too small to read", key: "barFontSize", given: 4, value: 10 },
            { tag: "a huge document font", key: "documentFontSize", given: 90, value: 20 },
            { tag: "a title of no style", key: "titleStyle", given: "lines|", value: "lines" },
            { tag: "a title's parts for its style", key: "tiledTitleStyle", given: "paper ink ink:", value: "ink" },
            { tag: "a path for an applet", key: "barHidden", given: "applet:../x", value: "" }
        ];
    }

    function test_wrong_values(row) {
        const found = Look.settings(JSON.stringify({ [row.key]: row.given }));
        compare(found.values[row.key], row.value);
        compare(found.problems.length, 1);
        verify(found.problems[0].includes(row.key));
    }

    function test_broken_files() {
        for (const text of ["", "{", "[]", "null", "3", '{"gap": 3,}']) {
            verify(Look.settings(text).broken, text);
            verify(Look.theme(text, false).broken, text);
        }
    }

    function test_only_the_mode_of_settings() {
        compare(Look.modeOnly('{"dark": true, "font": "No such font", "theme": "gone"}'), '{"dark":true}');
        for (const text of ["", "{", "[]", "null", '{"dark": "yes"}', '{"font": "No such font"}'])
            compare(Look.modeOnly(text), '{"dark":false}', text);
    }

    function test_theme_colours_are_checked() {
        const found = Look.theme(JSON.stringify({ name: "Sea",
            light: { paper: "#ABCDEF", ink: "red", desk: "#fff", dim: "#1234567" } }), false);
        compare(found.values.name, "Sea");
        compare(found.values.paper, "#ABCDEF");
        compare(found.values.ink, "#000000");
        compare(found.values.desk, "#4fc36b");
        compare(found.values.dim, "#737373");
        compare(found.problems.length, 3);
    }

    function test_theme_light_and_dark() {
        const both = '{"light": {"paper": "#eeeeee"}, "dark": {"paper": "#111111"}}';
        compare(Look.theme(both, false).values.paper, "#eeeeee");
        compare(Look.theme(both, true).values.paper, "#111111");
        const one = Look.theme('{"dark": {"paper": "#111111"}}', false);
        compare(one.values.paper, "#111111");
        verify(one.values.ink !== "#000000", "what is missing fits the dark ones");
        verify(Look.theme('{"name": "None"}', false).broken);
        verify(Look.theme('{"light": 3, "dark": null}', true).broken);
    }

    function test_changing_keeps_the_rest() {
        const text = Look.changed('{"later": [1, 2], "theme": "mono", "gap": 4}', { theme: "clay" });
        compare(JSON.parse(text), { later: [1, 2], theme: "clay", gap: 4 });
        compare(JSON.parse(Look.changed("", { gap: 1 })), { gap: 1 });
        compare(Look.changed('{"gap": 4', { gap: 1 }), null);
    }

    function test_going_back_leaves_what_others_changed() {
        const before = '{"gap": 4,   "theme": "mono"}';
        const now = Look.changed(before, { gap: 9, corners: 3 });
        compare(Look.restored(now, before, ["gap", "corners"]), before, "as it was written");
        const more = Look.changed(now, { stripLayouts: [{ name: "Code", widths: [40, 60] }] });
        compare(JSON.parse(Look.restored(more, before, ["gap", "corners", "gap"])),
            { theme: "mono", gap: 4, stripLayouts: [{ name: "Code", widths: [40, 60] }] });
        compare(JSON.parse(Look.restored('{"gap": 9, "dark": true}', "", ["gap"])), { dark: true });
        compare(Look.restored('{"gap": 9}', "", ["gap"]), "");
        compare(Look.restored("{", before, ["gap"]), null);
    }

    function test_hyprland_look() {
        const text = Config.look(Look.settings('{"gap": 3}').values, Look.theme('{"light": {"desk": "#23303a"}}', false).values, computer);
        verify(text.includes('    desk = "23303a",\n'));
        verify(text.includes("    gap = 3,\n"));
        verify(text.includes('    paper = "fafafa",\n'));
        verify(text.includes('    font = "Cascadia Mono NF",\n    font_size = 14,\n'));
        verify(text.includes("    strip_titles = true,\n"));
        verify(text.includes("    stacks_stay = false,\n"));
        verify(text.includes("    strip_windows = 2,\n    strip_screens = {  },\n"));
        verify(text.endsWith("}\n"));
    }

    function test_no_code_gets_into_the_hyprland_look() {
        const bad = '000000", os.execute("x"), "';
        const text = Config.look(Look.settings(JSON.stringify({ gap: bad, corners: bad, layouts: bad, capsLock: bad })).values,
            Look.theme(JSON.stringify({ light: { ink: bad, desk: "#00000\n" } }), false).values, computer);
        verify(!text.includes("execute"));
        compare(text.split("\n").length, 48);
    }

    function test_windows_side_by_side_on_a_screen() {
        const found = Look.settings(JSON.stringify({ stripWindows: 9, stripScreens: [{ name: "DP-1", windows: 3 },
            { name: "eDP-1", windows: 0 }, { name: 'x"] = os.exit() --', windows: 2 }, { name: "DP-1", windows: 4 }] }));
        compare(found.values.stripWindows, 6);
        compare(found.values.stripScreens, [{ name: "DP-1", windows: 3 }, { name: "eDP-1", windows: 1 }]);
        verify(found.problems.length >= 3);
        const many = Array.from({ length: 20 }, (_, number) => ({ name: "DP-" + number, windows: 3 }));
        compare(Look.settings(JSON.stringify({ stripScreens: many })).values.stripScreens.length, 16);
        const text = Config.look(found.values, Look.theme("{}", false).values, computer);
        verify(text.includes('    strip_screens = { ["DP-1"] = 3, ["eDP-1"] = 1 },\n'));
        const kept = Look.changed('{"stripScreens": [{"name": "DP-1", "windows": 3, "later": 1}]}',
            { stripScreens: [{ name: "DP-1", windows: 4 }] });
        compare(JSON.parse(kept).stripScreens, [{ name: "DP-1", windows: 4, later: 1 }]);
    }

    readonly property var handedOver: ["paper", "ink", "desk", "accent", "accentInk", "dim"]

    // The login screen is in the very colours that the desktop has.
    function test_colours_for_the_login_screen() {
        const themes = ["green", "clay", "mono", "night"].map(name => {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl(`../themes/${name}.json`), false);
            request.send();
            return request.responseText;
        });
        for (const text of themes.concat('{"light": {"red": "#a00000"}}'))
            for (const dark of [false, true])
                for (const own of ["{}", '{"deskColour": "#123456"}', '{"accentColour": "#f2b705"}']) {
                    const colours = Look.dressed(Look.theme(text, dark).values, Look.settings(own).values);
                    const found = LoginColours.read(LoginColours.numbers(colours)), where = `${colours.name} ${dark} ${own}`;
                    for (const name of handedOver.concat("accentFaint"))
                        compare(found[name], colours[name], where + " " + name);
                    compare(Palette.palette(found).red, Palette.palette(colours).red, where + " red");
                }
    }

    // AccountsService keeps the numbers alone, also from one version to the next, so each has its place for good.
    function test_the_order_of_the_colours_for_the_login_screen() {
        const colours = Object.assign(Look.theme(Look.usualTheme, false).values, { paper: "#fffff1", ink: "#000002",
            desk: "#000003", accent: "#000004", accentInk: "#fffff5", dim: "#000006" });
        const red = parseInt(Palette.palette(colours).red.slice(1), 16);
        compare(LoginColours.numbers(colours), [0xfffff1, 2, 3, 4, 0xfffff5, 6, red]);
    }

    function test_which_settings_have_a_mistake() {
        for (const [text, names] of [['{}', []], ['{"loginColours": false, "gap": 12, "of another version": 1}', []],
                ['{"loginColours": "no"}', ["loginColours"]], ['{"loginColours": null, "dark": 1}', ["dark", "loginColours"]],
                ['{"collections": 7, "deskColour": "red"}', ["collections", "deskColour"]]])
            compare(Look.settings(text).mistaken.sort(), names, text);
    }

    function test_without_colours_the_login_screen_has_the_usual_ones() {
        const usual = Look.theme("{}", false).values;
        for (const copy of [undefined, null, [], [1, 2], ["x", {}, NaN, undefined, -1, 1.5, 0x1000000]])
            for (const name of handedOver)
                compare(LoginColours.read(copy)[name], usual[name], JSON.stringify(copy) + " " + name);
    }

    function test_the_login_screen_can_be_read_whatever_the_colours_are() {
        const steps = [0, 0x808080, 0xffffff, 0xfafafa, 0xff0000, 0x00ff00, 0x0000ff, 0x777777];
        // The same in each run.
        let seed = 7;
        const next = () => seed = seed * 48271 % 2147483647;
        const copies = steps.map(one => Array(7).fill(one));
        for (let i = 0; i < 400; i++)
            copies.push(Array.from({ length: 7 }, () => i % 2 ? next() % 0x1000000 : steps[next() % steps.length]));
        for (const copy of copies) {
            const found = LoginColours.read(copy), on = (one, other) => Contrast.contrast(found[one], found[other]);
            for (const [text, ground] of [["ink", "paper"], ["dim", "paper"], ["red", "paper"], ["accentInk", "accent"]])
                verify(on(text, ground) >= 3, `${text} on ${ground} of ${copy}`);
            compare(Palette.palette(found).red, found.red);
        }
    }

    function test_desk_colour() {
        const colours = Look.theme('{"light": {"desk": "#123456", "ink": "#654321"}}', false).values;
        compare(Look.dressed(colours, Look.settings("{}").values).desk, "#123456");
        const own = Look.dressed(colours, Look.settings('{"deskColour": "#abcdef"}').values);
        compare(own.desk, "#abcdef");
        compare(own.ink, "#654321", "the rest is the theme's");
        compare(colours.desk, "#123456");
    }

    function test_accent_of_ones_own_data() {
        const rows = [];
        for (const [name, accent] of [["light yellow", "#fff3a0"], ["dark blue", "#0b1a5c"], ["white", "#ffffff"],
                ["black", "#000000"]])
            for (const dark of [false, true])
                rows.push({ tag: name + (dark ? ", dark" : ", light"), accent: accent, dark: dark,
                    faint: dark ? name === "black" || name === "dark blue" : name === "white" || name === "light yellow" });
        return rows;
    }

    function test_accent_of_ones_own(row) {
        const theme = Look.theme("{}", row.dark).values;
        const found = Look.dressed(theme, Look.settings(JSON.stringify({ accentColour: row.accent })).values);
        compare(found.accent, row.accent);
        compare(found.accentInk, Contrast.readableOn(row.accent, theme));
        verify(Contrast.contrast(found.accentInk, row.accent) >= 3, "it is read on it");
        compare(found.accentFaint, row.faint);
        compare(found.paper, theme.paper);
    }

    function test_accent_of_the_theme_is_left_alone() {
        const theme = Look.theme('{"light": {"accent": "#abcdef", "accentInk": "#123456"}}', false).values;
        const found = Look.dressed(theme, Look.settings("{}").values);
        compare([found.accent, found.accentInk], ["#abcdef", "#123456"]);
        const wrong = Look.settings('{"accentColour": "ink"}');
        compare(wrong.values.accentColour, "theme");
        compare(wrong.problems.length, 1);
    }

    function test_accent_reaches_other_programs() {
        const values = Look.settings('{"accentColour": "#fff3a0", "tiledTitleStyle": "accent"}').values;
        const colours = Look.dressed(Look.theme("{}", false).values, values);
        verify(Gtk.css(4, values, colours).includes("@define-color accent_bg_color #fff3a0;"));
        const filled = css => /progressbar progress \{([^}]*)\}/.exec(css.replace(/:not\(#mgem\)/g, ""))[1].replace(/\s+/g, " ");
        compare(filled(Gtk.css(4, values, colours)),
            " background: #fff3a0; border: 1px solid #000000; margin: 0; min-height: 4px; ", "a faint one has a line");
        const usual = Look.dressed(Look.theme("{}", false).values, Look.settings("{}").values);
        compare(filled(Gtk.css(4, values, usual)), " background: #35a152; border: none; ");
        verify(Icons.files({ sheets: 2 }, colours).some(file => file.text.includes("#fff3a0")));
        verify(Kitty.config(values, colours, "/own").includes("url_color " + Contrast.readable("#fff3a0", colours, 4.5)));
        const hyprland = Config.look(values, colours, computer);
        verify(hyprland.includes('"fff3a0 000000 ink: line 0 0, line 12 0"'), hyprland);
    }

    function test_frame_colours_data() {
        return [
            { tag: "the active one", setting: "frameColour", name: "frame", usual: "123456" },
            { tag: "the others", setting: "otherFrames", name: "other_frames", usual: "7890ab" }
        ];
    }

    function test_frame_colours(data) {
        const colours = Look.theme('{"light": {"frame": "#123456", "dim": "#7890ab", "ink": "#654321"}}', false).values;
        const frame = choice => Config.look(Look.settings(JSON.stringify({ [data.setting]: choice })).values, colours, computer)
            .match(new RegExp(` ${data.name} = "(.*)"`))[1];
        compare(frame("theme"), data.usual);
        compare(frame("ink"), "654321");
        compare(frame("#abcdef"), "abcdef");
    }

    function test_stack_colours_for_hyprland() {
        const colours = Look.theme('{"light": {"paper": "#fefefe", "ink": "#010101"}}', false).values;
        const rows = given => Config.look(Look.settings(JSON.stringify(given)).values, colours, computer)
            .match(/stack_\w+ = "\w+"/g).map(row => row.split('"')[1]);
        compare(rows({}), ["00000000", "00000000", "00000000", "00000000"]);
        compare(rows({ stackActive: "#102060", stackOther: "#f2b705" }), ["102060ff", "fefefeff", "f2b705ff", "010101ff"]);
        compare(rows({ stackActive: "ink" }), ["010101ff", "fefefeff", "00000000", "00000000"]);
        compare(rows({ stackOther: "theme", stackActive: "none" }), ["00000000", "00000000", "00000000", "00000000"]);
    }

    function test_what_is_read_on_a_colour_data() {
        return [
            { tag: "white", colour: "#ffffff", usual: "#000000", dark: "#080d15" },
            { tag: "black", colour: "#000000", usual: "#fafafa", dark: "#dadada" },
            { tag: "a middle grey", colour: "#808080", usual: "#000000", dark: "#080d15" },
            { tag: "a darker grey", colour: "#707070", usual: "#fafafa", dark: "#ffffff" },
            { tag: "yellow", colour: "#f2b705", usual: "#000000", dark: "#080d15" },
            { tag: "navy", colour: "#102060", usual: "#fafafa", dark: "#dadada" }
        ];
    }

    function test_what_is_read_on_a_colour(data) {
        compare(Contrast.readableOn(data.colour, Look.theme("{}", false).values), data.usual);
        compare(Contrast.readableOn(data.colour, Look.theme("{}", true).values), data.dark);
    }

    function test_title_styles_for_hyprland() {
        const colours = Look.theme('{"light": {"frame": "#123456", "accent": "#abcdef", "accentInk": "#fedcba"}}', false).values;
        const styles = given => Config.look(Look.settings(JSON.stringify(given)).values, colours, computer).match(/title_style = ".*"/g);
        compare(styles({}), ['title_style = "paper ink ink: line 0 0, line 4 0, line 8 0, line 12 0"', 'title_style = "ink paper ink:"']);
        verify(styles({ titleStyle: "coloured" })[0].includes('"paper ink 123456: line'));
        verify(styles({ titleStyle: "coloured", frameColour: "#00ff00" })[0].includes('"paper ink 00ff00: line'), "the one that was chosen");
        verify(styles({ titleStyle: "coloured", frameColour: "ink" })[0].includes('"paper ink 000000: line'));
        verify(styles({ tiledTitleStyle: "accent" })[1].includes('"abcdef fedcba ink:"'));
    }

    function test_only_other_frames_can_be_left_out() {
        const values = Look.settings('{"frameColour": "none", "otherFrames": "none"}').values;
        compare([values.frameColour, values.otherFrames], ["theme", "none"]);
        verify(Config.look(values, Look.theme("{}", false).values, computer).includes(' other_frames = "00000000"'));
    }
}
