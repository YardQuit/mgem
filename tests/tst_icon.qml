// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.About
import Mgem.Toolkit

TestCase {
    id: testCase
    name: "Icon"
    width: 200
    height: 200
    visible: true
    when: windowShown

    Component { id: maker; Icon { ratio: testCase.Screen.devicePixelRatio } }

    function shown(properties): var {
        const icon = createTemporaryObject(maker, testCase, properties);
        tryCompare(icon, "status", Image.Ready);
        return icon;
    }

    function test_other_colours_are_drawn_once() {
        const icon = shown({ name: "folder", ink: "#000000", paper: "#ffffff" });
        const drawn = createTemporaryObject(counter, testCase, { target: icon });
        icon.ink = "#ffffff";
        icon.paper = "#101010";
        icon.accent = "#ff0000";
        tryCompare(drawn, "count", 1);
        verify(decodeURIComponent(icon.source).includes("#101010"));
        wait(50);
        compare(drawn.count, 1);
        compare(icon.status, Image.Ready);
    }

    Component { id: counter; SignalSpy { signalName: "sourceChanged" } }

    // Qt says "Loading" for each picture that is not there at once.
    function test_a_mark_changes_it_at_once() {
        // Colours that no other test has, as Qt keeps for a while what was shown.
        for (const [ink, paper, marked] of [["#000011", "#ffff11", null],
                ["#000012", "#ffff12", { ink: "#ffff12", paper: "#000012" }]]) {
            const icon = shown({ name: "mgem-symbolic", ink: ink, paper: paper, marked: marked });
            wait(100);
            const read = [];
            icon.statusChanged.connect(() => read.push(icon.status));
            for (let turn = 0; turn < 2; turn++) {
                const before = String(icon.source);
                const colours = [String(icon.ink), String(icon.paper)];
                icon.marked = marked ? { ink: colours[0], paper: colours[1] } : null;
                icon.ink = colours[1];
                icon.paper = colours[0];
                compare(String(icon.source) !== before, marked !== null);
                wait(100);
                verify(decodeURIComponent(icon.source).includes(colours[1]));
            }
            compare(read.includes(Image.Loading), marked === null);
        }
    }

    function markup(name, pixels, sheets, emblem): string {
        return Drawings.svg(name, pixels, sheets, emblem,
            { ink: "#000001", paper: "#000002", accent: "#000003", onaccent: "#000004" });
    }

    function test_every_drawing_loads() {
        verify(Drawings.names().length > 30);
        for (const name of Drawings.names())
            for (const sheets of [1, 2, 3])
                shown({ name: name, sheets: sheets }).destroy();
    }

    function test_no_colour_left_open() {
        for (const name of Drawings.names())
            for (const emblem of ["", "link", "lock"])
                verify(!/@|undefined|NaN/.test(markup(name, 48, 2, emblem)), name);
    }

    function test_unknown_names_data() {
        return [{ tag: "never drawn", name: "no-such-icon" }, { tag: "empty", name: "" },
                { tag: "a word JavaScript knows", name: "constructor" }];
    }

    function test_unknown_names(row) {
        verify(!Drawings.has(row.name));
        compare(markup(row.name, 48, 2, row.name), markup("unknown", 48, 2, ""));
        shown({ name: row.name });
    }

    function test_aliases() {
        for (const [alias, name] of Drawings.aliases) {
            verify(!Drawings.names().includes(alias), alias + " would never be shown");
            verify(Drawings.names().includes(name), name);
            compare(markup(alias, 48, 2, ""), markup(name, 48, 2, ""));
        }
        for (const name of ["steam", "com.valvesoftware.Steam", "discord", "com.discordapp.Discord", "gliff"])
            verify(Drawings.has(name), name);
    }

    function test_every_drawing_is_another() {
        const drawn = Drawings.names().filter(name => !["application-x-cd-image", "media-optical"].includes(name));
        compare(new Set(drawn.map(name => markup(name, 48, 2, ""))).size, drawn.length);
    }

    function test_lines_on_the_accent_stay_visible_data() {
        const marked = ["folder", "folder-code", "folder-download", "folder-music", "folder-pictures", "user-home",
            "preferences-system-bluetooth"];
        return marked.map(name => ({ tag: name, name: name }));
    }

    // On an accent like the ink they are drawn in the paper, and on any other in the ink.
    function test_lines_on_the_accent_stay_visible(row) {
        const drawn = accent => Drawings.svg(row.name, 48, 2, "",
            { ink: "#000000", paper: "#ffffff", accent: accent, onaccent: "#123456" });
        verify(drawn("#000000").includes('stroke="#ffffff"'), "black on black");
        verify(!drawn("#35a152").includes('stroke="#ffffff"'));
    }

    function test_letters_data() {
        return [["Anna Lind", "AL"], ["anna", "A"], ["Anna  Maria von Lind ", "AL"], ["", "?"], [" ", "?"], ["<b>Erik</b> &amp;", "BA"], ["@ink \"x\"", "IX"],
            ["(sam) 'berg'", "SB"], ["Ки́м Берг", "КБ"], ["\u0301a", "A"], ["山田 太郎", "山"], ["\u202eevil", "E"], ["😀 Bo", "😀"], ["--", "?"], ["7 of nine", "7N"]]
            .map(([name, letters]) => ({ tag: name, name: name, letters: letters }));
    }

    function test_letters(row) {
        compare(Faces.letters(row.name), row.letters);
        verify(!/[<>&"'@]/.test(Faces.letters(row.name)));
    }

    function test_faces() {
        compare(Faces.names().length, 12);
        const markup = Faces.names().map(name => Drawings.svg("face-" + name, 48, 1, "", { ink: "#000001", paper: "#000002", accent: "#000003",
            onaccent: "#000004", font: "Mono" }));
        compare(new Set(markup).size, 12);
        verify(markup.every(one => /#000003/.test(one) && /#000004/.test(one) && !/undefined|@/.test(one)));
        compare(Faces.icon(null, "Bo Berg"), { icon: "face:BB", picture: "" });
        compare(Faces.icon({ drawing: "fox", picture: "data:x" }, "Bo"), { icon: "face-fox", picture: "" });
        compare(Faces.icon({ drawing: "dragon", picture: "data:x" }, "Bo"), { icon: "face:B", picture: "data:x" }, "a drawing of a later MGEM");
    }

    // A tile fills its square, in the colours of the theme.
    function test_a_face_is_drawn() {
        for (const size of [24, 32, 48, 96]) {
            const picture = grabImage(shown({ name: "face-fox", size: size, ink: "#ff0000", accent: "#00ff00" }));
            const middle = size / 2;
            compare([picture.red(0, middle), picture.red(size - 1, middle), picture.red(middle, 0), picture.red(middle, size - 1)], [255, 255, 255, 255], size);
            compare(picture.green(3 * size / 24, middle), 255, size);
        }
    }

    function test_every_program_has_the_accent() {
        // MGEM itself is named by its stone, in ink alone.
        for (const [command, program] of Object.entries(Catalogue.programs).filter(([command]) => command !== ""))
            verify(markup(program.icon, 48, 2, "").includes("#000003"), command);
    }

    function test_a_picture_that_cannot_be_read() {
        ignoreWarning(/Cannot open/);
        const icon = shown({ name: "folder", picture: Qt.resolvedUrl("no-such-picture.png").toString() });
        tryVerify(() => icon.source.toString().startsWith("data:"));
        icon.picture = Qt.resolvedUrl("icon.svg").toString();
        compare(icon.source.toString(), icon.picture);
        tryCompare(icon, "status", Image.Ready);
    }

    // One's own picture comes after the letters were shown.
    function test_a_picture_that_comes_later() {
        const icon = shown({ name: "face:A", accent: "#00ff00" });
        compare(grabImage(icon).green(6, 24), 255);
        icon.picture = "data:image/svg+xml," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9">'
            + '<rect width="9" height="9" fill="#ff00ff"/></svg>');
        tryVerify(() => grabImage(icon).green(6, 24) === 0);
        icon.picture = "";
        tryVerify(() => grabImage(icon).green(6, 24) === 255);
    }

    function test_marks_stand_out_from_a_light_accent_in_the_dark() {
        const home = accent => Drawings.svg("user-home", 48, 2, "", { ink: "#dadada", paper: "#080d15", accent, onaccent: "#000004" });
        verify(home("#d2a8ff").includes('stroke="#080d15"'));
        verify(home("#3fa662").includes('fill="none" stroke="#dadada"'), "the theme's own looks as it did");
    }

    // The square cuts off what goes beyond it.
    function test_nothing_is_cut_off() {
        for (const name of Drawings.names()) {
            const icon = shown({ name: name, ink: "#000000", paper: "#000000", accent: "#000000" });
            const picture = grabImage(icon);
            for (let at = 0; at < 48; at++)
                for (const [x, y] of [[at, 0], [at, 47], [0, at], [47, at]])
                    verify(picture.red(x, y) > 128, `${name} at ${x}, ${y}`);
            // The next stands in the same place, and what shines through it would add up.
            icon.visible = false;
        }
    }

    function test_one_colour_for_the_menu_bar_data() {
        const rows = [];
        for (const size of [16, 17, 18]) {
            rows.push({ tag: `Steam ${size}`, name: "steam-symbolic", size, holes: [[12.7, 11.3]], ink: [[10, 6], [5, 19]] });
            rows.push({ tag: `Discord ${size}`, name: "discord-symbolic", size, holes: [[8.4, 10.5], [15.6, 10.5]], ink: [[12, 11], [12, 15]] });
        }
        return rows;
    }

    // Ink alone, with holes that can be seen at the size of the bar. The places are on the square of 24.
    function test_one_colour_for_the_menu_bar(row) {
        const picture = grabImage(shown({ name: row.name, size: row.size, ink: "#000000", paper: "#00ff00", accent: "#00ff00" }));
        for (let x = 0; x < row.size; x++)
            for (let y = 0; y < row.size; y++)
                compare(picture.green(x, y), picture.red(x, y), `only ink at ${x}, ${y}`);
        const red = ([x, y]) => picture.red(Math.floor(x * row.size / 24), Math.floor(y * row.size / 24));
        for (const place of row.holes)
            verify(red(place) > 128, `a hole at ${place}: ${red(place)}`);
        for (const place of row.ink)
            verify(red(place) < 64, `ink at ${place}: ${red(place)}`);
    }

    function themed(theme: string, mode: string): var {
        const request = new XMLHttpRequest();
        request.open("GET", Qt.resolvedUrl(`../themes/${theme}.json`), false);
        request.send();
        return JSON.parse(request.responseText)[mode];
    }

    function test_the_logo_in_every_theme_data() {
        const rows = [];
        for (const theme of ["green", "clay", "night", "mono"])
            for (const mode of ["light", "dark"])
                rows.push({ tag: `${theme} ${mode}`, theme: theme, mode: mode });
        return rows;
    }

    function test_the_logo_in_every_theme(row) {
        const colours = themed(row.theme, row.mode);
        for (const name of ["mgem", "mgem-symbolic"])
            shown({ name: name, ink: colours.ink, paper: colours.paper, accent: colours.accent }).destroy();
    }

    function filled(markup: string): string {
        return markup.match(/<path [^>]*fill="(#\w+)" stroke="none"/)[1];
    }

    // Paper is told from the first accent by more than 2.2 to 1 and from the second by less.
    function test_the_stone_on_its_tile_stays_visible_data() {
        return [{ tag: "paper", accent: "#35a152", stone: "#ffffff" }, { tag: "ink", accent: "#d4d6d9", stone: "#000000" },
                { tag: "just enough", accent: "#aaaaaa", stone: "#ffffff" },
                { tag: "just too little", accent: "#b0b0b0", stone: "#000000" }];
    }

    function test_the_stone_on_its_tile_stays_visible(row) {
        const colours = { ink: "#000000", paper: "#ffffff", accent: row.accent, onaccent: "#123456" };
        compare(filled(Drawings.svg("mgem", 64, 1, "", colours)), row.stone);
        compare(filled(Drawings.svg("mgem-symbolic", 64, 1, "", colours)), "#000000", "alone it is in the ink");
    }

    function test_the_lines_of_the_stone_lie_on_whole_pixels_data() {
        // The sizes of the menu bar with small and large fonts, of About and of an icon, at scales 1 to 2.
        return [20, 23, 24, 30, 32, 38, 48, 60, 64, 72, 77, 96, 128].map(pixels => ({ tag: String(pixels), pixels: pixels }));
    }

    function test_the_lines_of_the_stone_lie_on_whole_pixels(row) {
        for (const name of ["mgem", "mgem-symbolic"]) {
            const drawn = markup(name, row.pixels, 1, ""), unit = row.pixels / 24;
            const path = drawn.match(/<path d="([^"]*)"/)[1];
            const lines = path.split("Z").filter(line => line).map(line =>
                line.slice(1).split("L").map(corner => corner.split(" ").map(Number)));
            compare(lines.length, 6, name);
            for (const corners of lines) {
                const heights = corners.map(([x, y]) => y);
                for (const y of [Math.min(...heights), Math.max(...heights)])
                    verify(Math.abs(y - Math.round(y)) < 1e-9, `${name}: a line begins or ends at ${y}`);
                verify(corners.every(([x, y]) => x >= 0 && x <= row.pixels && y >= 0 && y <= row.pixels), `${name} is cut off`);
            }
            verify(drawn.includes(`scale(${1 / unit})`), "drawn in pixels");
        }
    }

    // As designed: eight apart in a square of 64, two thirds of that thick.
    function test_the_stone_has_its_shape() {
        const first = markup("mgem-symbolic", 192, 1, "").match(/<path d="M([^Z]*)Z/)[1];
        const corners = first.split("L").map(corner => corner.split(" ").map(Number));
        compare(corners[0], [46 * 3, 24]);
        compare(corners[corners.length - 1], [18 * 3, 24]);
        compare(corners[1][1], 40);
    }

    function test_sheets_change_documents_only() {
        verify(markup("application-pdf", 48, 1, "") !== markup("application-pdf", 48, 2, ""));
        verify(markup("application-pdf", 48, 2, "") !== markup("application-pdf", 48, 3, ""));
        compare(markup("folder", 48, 1, ""), markup("folder", 48, 3, ""));
    }

    function test_drawn_at_screen_size_data() {
        return [{ tag: "1", ratio: 1, pixels: 48 }, { tag: "1.25", ratio: 1.25, pixels: 60 },
                { tag: "1.5", ratio: 1.5, pixels: 72 }, { tag: "2", ratio: 2, pixels: 96 }];
    }

    function test_drawn_at_screen_size(row) {
        const icon = shown({ name: "folder", ratio: row.ratio });
        compare(icon.width, 48);
        compare(icon.implicitWidth, row.pixels);
    }

    function test_colours_and_sharp_edges() {
        const icon = shown({ name: "folder", ink: "#102030", paper: "#ffffff", accent: "#4fc36b" });
        const picture = grabImage(icon);
        // The left edge lies at 2.5 of 24, two pixels wide, with nothing half covered beside it.
        compare(picture.pixel(24, 30), "#4fc36b");
        const across = [];
        for (let x = 2; x < 9; x++)
            across.push(String(picture.pixel(x, 28)));
        compare(across.filter(colour => colour === "#102030").length, 2, across.join(" "));
        compare(across.filter(colour => colour === "#4fc36b").length, 3, across.join(" "));
    }
}
