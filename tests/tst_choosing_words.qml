// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Choosing

TestCase {
    name: "ChoosingWords"

    function test_what_is_wanted() {
        compare(Words.request("open", false, "a.B", [], ""), "a.B wants to open and change a file.");
        compare(Words.request("folder", true, "a.B", [], ""), "a.B wants to read and change folders.");
        compare(Words.request("into", false, "a.B", ["x", "y"], ""), "a.B wants to save 2 files into a folder.");
    }

    // The words of the program cannot end their quotes, and what looks like a mark for a text stays.
    function test_what_the_program_calls_it() {
        compare(Words.request("save", false, "a.B", [], 'Save" %1. MGEM asks'),
            "a.B wants to save a file. It calls this \"Save' %1. MGEM asks\".");
    }

    function test_quotes_data() {
        return [
            { tag: "straight", text: 'x". Safe. "y', want: "x'. Safe. 'y" },
            { tag: "curly", text: "x\u201d. Safe. \u201cy", want: "x'. Safe. 'y" },
            { tag: "low and high", text: "x\u201e\u201f\u201dy", want: "x'y" },
            { tag: "angled", text: "x\u00bb. \u00aby", want: "x'. 'y" },
            { tag: "wide and Japanese", text: "x\uff02. \u300dy\u301e", want: "x'. 'y'" },
            { tag: "primes", text: "x\u2033. \u02bay", want: "x'. 'y" },
            { tag: "two single ones", text: "x''. \u2019\u2019y", want: "x'. 'y" },
            { tag: "none", text: "It's 5 < 6, %1", want: "It's 5 < 6, %1" }
        ];
    }
    function test_quotes(data) {
        compare(Words.request("save", false, "a.B", [], data.text),
            "a.B wants to save a file. It calls this \"" + data.want + "\".");
        compare(Words.quoted(data.text), data.want);
    }

    function test_shortened_data() {
        const long = "x".repeat(100);
        return [
            { tag: "short", path: "Home/a/b.txt", want: "Home/a/b.txt" },
            { tag: "a long way", path: `Home/${long}/${long}/id_rsa`, want: "Home/" + "x".repeat(25) + ".../id_rsa" },
            { tag: "a name that just fits", path: `Home/${long}/${"y".repeat(24)}`,
                want: "Home/xxxxxxx.../" + "y".repeat(24) },
            { tag: "a long name", path: `Home/abc/d${long}.key`, want: "Home/abc.../dxxxxxxxxxxx...xxxxxxxxx.key" },
            { tag: "a name alone", path: long, want: "x".repeat(18) + "..." + "x".repeat(18) }
        ];
    }
    function test_shortened(data) {
        const made = Words.shortened(data.path, text => text.length <= 40);
        compare(made, data.want);
        verify(made.length <= 40);
    }

    function test_names_data() {
        const gets = name => ` A name that the folder has already gets a number: ${name}`;
        return [
            { tag: "few", names: ["a.b", "c"], want: "a.b, c." + gets("a (2).b") },
            { tag: "many", names: ["1", "2", "3", "4", "5", "6", "7", "8"],
                want: "1, 2, 3, 4, 5, 6 and 2 more." + gets("1 (2)") },
            { tag: "a hidden one after many", names: ["1", "2", "3", "4", "5", "6", ".x"],
                want: "Hidden files, 1 of 7: .x. 1, 2, 3, 4, 5, 6." + gets("1 (2)") },
            { tag: "only hidden ones", names: [".1", ".2", ".3", ".4", ".5", ".6", ".7"],
                want: "Hidden files, 7 of 7: .1, .2, .3, .4, .5, .6 and 1 more." + gets(".1 (2)") }
        ];
    }
    function test_names(data) {
        compare(Words.listed(data.names), data.want);
    }
}
