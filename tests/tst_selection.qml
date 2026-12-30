// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit
import Mgem.Files
import "../qml/Mgem/Settings/Look.js" as Look
import "../qml/Mgem/Toolkit/Contrast.js" as Contrast
import "../qml/Mgem/Programs/Gtk.js" as Gtk

// What is selected is filled with the accent.
Item {
    id: scene
    width: 800
    height: 400

    Menu {
        id: menu
        width: implicitWidth
        height: implicitHeight
        MenuItem { text: "Open"; keys: "Enter" }
    }

    // Wide texts, so that the menu's width is theirs and not its least one.
    Menu {
        id: wide
        width: implicitWidth
        height: implicitHeight
        visible: true
        MenuItem { text: "Minimize all the windows of this program"; keys: "Shift+Ctrl+M" }
        MenuItem { text: "Move all the windows of this program to"; more: true }
        MenuItem { text: "Cannot"; enabled: false }
    }

    PickList {
        id: list
        y: 60
        width: 200
        height: 100
        items: [{ name: "One", value: "1", icon: "folder" }, { name: "Two", value: "2", icon: "folder" }]
    }

    FileGrid {
        id: grid
        y: 180
        width: 800
        height: 220
    }

    TestCase {
        name: "Selection"
        when: windowShown

        property var usual

        function initTestCase() {
            usual = { paper: Theme.paper, ink: Theme.ink, accent: Theme.accent, accentInk: Theme.accentInk };
            Theme.accent = "#3366cc";
            Theme.accentInk = "#fefefe";
        }

        function cleanupTestCase() {
            for (const name in usual)
                Theme[name] = usual[name];
        }

        function cleanup() {
            Theme.accentFaint = false;
        }

        // The rectangles that are seen in an item, not those inside its pictures and words.
        function fills(item: Item): var {
            return Array.from(item.children).filter(child => child.visible && child.color !== undefined && child.border !== undefined);
        }

        function filled(item: Item, colour: color): var {
            return fills(item).find(child => Qt.colorEqual(child.color, colour)) ?? null;
        }

        function words(item: Item, text: string): var {
            return Array.from(item.children).find(child => child.visible && child.text === text);
        }

        function icon(item: Item): var {
            for (const child of item.children) {
                const found = child.ink !== undefined && child.name !== undefined ? child : icon(child);
                if (found)
                    return found;
            }
            return null;
        }

        function test_menu() {
            menu.current = 0;
            const row = findChild(menu, "row0"), fill = filled(row, Theme.accent);
            verify(fill, "filled with the accent");
            compare(fill.border.width, 0);
            verify(Qt.colorEqual(words(row, "Open").color, Theme.accentInk));
            verify(Qt.colorEqual(words(row, "Enter").color, Theme.accentInk), "the shortcut too");
            Theme.accentFaint = true;
            compare(fill.border.width, 1, "a faint accent gets a line");
            verify(Qt.colorEqual(fill.border.color, Theme.ink));
            menu.current = -1;
            verify(!filled(row, Theme.accent));
        }

        function test_menu_bold_data() {
            return [{ tag: "proportional", family: "Noto Sans" }, { tag: "fixed", family: "Cascadia Mono NF" }];
        }

        function test_menu_bold(data) {
            wide.fontFamily = data.family;
            wait(0);
            const width = wide.implicitWidth;
            for (const index of [0, 1]) {
                wide.current = index;
                const row = findChild(wide, "row" + index);
                const word = words(row, wide.items[index].text), shortcut = words(row, wide.items[index].keys || ">");
                verify(word.font.bold, "the selected one is bold");
                compare(wide.implicitWidth, width, "and the menu is as wide as before");
                verify(word.x + word.implicitWidth <= shortcut.x, `${word.x + word.implicitWidth} runs into ${shortcut.x}`);
                compare(shortcut.x + shortcut.width, row.width - 9);
                verify(!shortcut.font.bold);
                wide.current = -1;
                verify(!word.font.bold);
            }
            // One that cannot be chosen, were it ever the present one.
            wide.current = 2;
            verify(!words(findChild(wide, "row2"), "Cannot").font.bold);
            wide.current = -1;
        }

        function test_list() {
            list.currentIndex = 1;
            const row = list.itemAtIndex(1), other = list.itemAtIndex(0);
            verify(filled(row, Theme.accent));
            verify(!filled(other, Theme.accent));
            compare(String(icon(row).ink), String(Theme.accentInk));
            compare(String(icon(row).paper), String(Theme.accent));
            compare(String(icon(other).ink), String(Theme.ink));
        }

        function files(view: string): Item {
            grid.fileView = view;
            grid.items = [{ uri: "file:///tmp/letters", name: "letters", folder: true, icon: "folder", emblem: "" }];
            grid.mark(0);
            wait(0);
            return grid.itemAtIndex(0);
        }

        function test_icon_view() {
            const cell = files("icons"), name = findChild(cell, "name"), fill = filled(cell, Theme.accent);
            compare(fills(cell).length, 1, "the name alone is filled");
            compare(fill.y, name.y);
            compare(fill.height, name.height);
            verify(Qt.colorEqual(name.color, Theme.accentInk));
            compare(String(icon(cell).ink), String(Theme.ink), "the icon is drawn as usual");
            compare(String(icon(cell).paper), String(Theme.paper));
        }

        function test_rows_data() {
            return [{ tag: "list" }, { tag: "details" }];
        }

        function test_rows(row) {
            const cell = files(row.tag), fill = filled(cell, Theme.accent);
            compare(fills(cell).length, 1);
            compare(fill.width, cell.width, "the whole line");
            verify(Qt.colorEqual(findChild(cell, "name").color, Theme.accentInk));
            if (row.tag === "details")
                verify(Qt.colorEqual(findChild(cell, "date").color, Theme.accentInk));
            compare(String(icon(cell).ink), String(Theme.accentInk));
            compare(String(icon(cell).paper), String(Theme.accent));
        }

        function test_read_on_every_theme_data() {
            const rows = [];
            for (const theme of ["green", "night", "clay", "mono"])
                for (const dark of [false, true])
                    rows.push({ tag: theme + (dark ? ", dark" : ", light"), theme: theme, dark: dark });
            return rows;
        }

        function test_read_on_every_theme(row) {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../themes/" + row.theme + ".json"), false);
            request.send();
            const theme = Look.theme(request.responseText, row.dark).values;
            const ratio = Contrast.contrast(theme.accentInk, theme.accent);
            verify(ratio >= 4.5, ratio);
        }

        function test_gtk() {
            const values = Look.settings("{}").values;
            const colours = Look.dressed(Look.theme("{}", false).values, values);
            const css = Gtk.css(4, values, colours).replace(/:not\(#mgem\)/g, "");
            const rule = start => new RegExp("\\n" + start + "[^{]*\\{([^}]*)\\}").exec(css)[1];
            for (const start of ["popover modelbutton:hover", "\\*:selected, row:selected"])
                verify(rule(start).includes(`background-color: ${colours.accent}; color: ${colours.accentInk};`), rule(start));
            verify(rule("selection, ").includes("background-color: " + colours.ink), "selected text stays in ink");
            verify(!css.includes("inset 0 0 0 1px"));
            const faint = Object.assign({}, colours, { accent: "#fff3a0" });
            verify(Gtk.css(4, values, faint).includes("inset 0 0 0 1px " + colours.ink));
        }
    }
}
