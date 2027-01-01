// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Hyprland

TestCase {
    name: "MistakeRules"

    readonly property string own: "/home/a/.config/mgem/hyprland.lua"

    function test_none() {
        for (const text of ["", "\n\n"])
            compare(MistakeRules.found(text), null);
    }

    function test_the_first_and_how_many_more() {
        // As Hyprland prints two mistakes of which the second ends the reading of the file.
        const text = own + ":2: unknown config key 'general.a'\n" + own + ":3: attempt to index a nil value\n"
            + "stack traceback:\n[C]: in global 'error'\n/usr/share/mgem/hypr/mgem.lua:493: in main chunk\n";
        compare(MistakeRules.found(text), { file: own, line: 2, message: "unknown config key 'general.a'", more: 1,
            missing: [] });
    }

    function test_a_message_of_many_lines_is_made_plain() {
        const text = own + ":1: two\nlines\t\x1b[31m <b>x</b>\u202e\x07\nstack traceback:\n";
        compare(MistakeRules.found(text), { file: own, line: 1, message: "two lines <b>x</b>", more: 0, missing: [] });
    }

    function test_without_a_place() {
        compare(MistakeRules.found("stack traceback:\n[C]: in global 'error'\n"),
            { file: "", line: 0, message: "", more: 0, missing: [] });
        compare(MistakeRules.found("something\n"), { file: "", line: 0, message: "something", more: 0, missing: [] });
    }

    function test_a_name_with_what_looks_like_a_line_or_a_line_break() {
        const odd = MistakeRules.found("/home/a/x:12: y.lua:3: bad\n");
        compare([odd.file, odd.line, odd.message], ["/home/a/x:12: y.lua", 3, "bad"]);
        const broken = MistakeRules.found("/home/a/two\nlines.lua:4: bad\n");
        compare([broken.file, broken.line], ["/home/a/two\nlines.lua", 4]);
    }

    function test_a_file_that_cannot_be_opened() {
        const found = MistakeRules.found("cannot open /home/a/more.lua: No such file or directory\nstack traceback:\n");
        compare([found.file, found.missing], ["", ["/home/a/more.lua"]]);
    }
}
