// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Choosing

TestCase {
    name: "FileTypes"

    function fits(pattern: string, name: string): bool {
        return FileTypes.test({ patterns: [pattern], kinds: [] })({ name, type: "text/plain", folder: false });
    }

    function test_patterns_data() {
        return [
            { tag: "*.txt", is: ["a.txt", ".txt", "a.b.txt"], not: ["a.TXT", "a.txt ", "atxt", "txt"] },
            { tag: "*.[jJ][pP]*[gG]", is: ["a.jpg", "a.JPEG", "a.jp.g"], not: ["a.jp", "a.pg"] },
            { tag: "*.[jJ][pP][gG]", is: ["a.jpg", "a.JpG"], not: ["a.jpeg", "jpg"] },
            { tag: "a?c", is: ["abc", "a🙂c", "a?c"], not: ["ac", "abbc"] },
            { tag: "a", is: ["a"], not: ["ab", "ba", ""] },
            { tag: "*a*b*", is: ["ab", "xaxbx", "aab"], not: ["ba", "a"] },
            { tag: "**a", is: ["a", "ba"], not: ["ab"] },
            { tag: "[!a-c]x", is: ["dx", "-x"], not: ["ax", "cx", "x"] },
            { tag: "[^a]", is: ["b"], not: ["a"] },
            { tag: "[]a]", is: ["]", "a"], not: ["b", "[]a]"] },
            { tag: "[a-]", is: ["a", "-"], not: ["b"] },
            { tag: "[z-a]", is: [], not: ["a", "m", "z"] },
            { tag: "[ab", is: ["[ab"], not: ["a"] },
            { tag: "\\*", is: ["*"], not: ["a", "\\*"] },
            { tag: "a\\", is: ["a\\"], not: ["a"] },
            { tag: "(a+)+$.txt", is: ["(a+)+$.txt"], not: ["aa.txt"] },
            { tag: "{a,b}", is: ["{a,b}"], not: ["a"] }
        ];
    }

    function test_patterns(row) {
        for (const name of row.is)
            verify(fits(row.tag, name), `${name} fits`);
        for (const name of row.not)
            verify(!fits(row.tag, name), `${name} does not`);
    }

    function test_kinds() {
        const is = FileTypes.test({ patterns: ["*.odd"], kinds: ["image/*", "text/x-a"] });
        const item = (name, type, folder) => ({ name, type, folder: !!folder });
        verify(is(item("a", "image/png")));
        verify(is(item("a", "text/x-a")));
        verify(is(item("a.odd", "text/plain")));
        verify(!is(item("a", "text/plain")));
        verify(!is(item("a", "")));
        verify(is(item("a", "inode/directory", true)), "a folder can have some in it");
    }

    function test_all_files() {
        verify(FileTypes.isAll({ patterns: ["*.a", "*"], kinds: [] }));
        verify(FileTypes.isAll({ patterns: [], kinds: ["*/*"] }));
        verify(!FileTypes.isAll({ patterns: ["*.*"], kinds: ["image/*"] }));
        verify(!FileTypes.test({ patterns: [], kinds: [] })({ name: "a", type: "a/b", folder: false }), "nothing is of no type");
    }

    // Tried one after the other, the ways to fit this pattern would take longer than anybody lives.
    function test_a_pattern_that_is_meant_to_take_long() {
        const long = "a".repeat(255), began = Date.now();
        verify(!fits("*a".repeat(32) + "*b", long));
        verify(!fits("*" + "a".repeat(60) + "?b*", long));
        verify(!fits("*[a-z]".repeat(10) + "*[!a-z]", long));
        verify(Date.now() - began < 200, `it took ${Date.now() - began} ms`);
    }
}
