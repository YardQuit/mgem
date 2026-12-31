// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit
import "../qml/Mgem/Picker/ColourForms.js" as ColourForms
import "../qml/Mgem/Picker/Palettes.js" as Palettes

Item {
    width: 600
    height: 500

    SignalSpy { id: chosen; target: picker; signalName: "chosen" }
    SignalSpy { id: pickAsked; target: picker; signalName: "pickAsked" }
    ColourPicker { id: picker; width: 500; onChosen: colour => picker.colour = colour }

    TestCase {
        name: "ColourForms"

        // The figures are those of the CSS Color specification's own examples and of Python's colorsys.
        function test_written_data() {
            return [
                { tag: "#ff0000", rgb: "rgb(255, 0, 0)", hsl: "hsl(0 100% 50%)", hsv: "hsv(0 100% 100%)", oklch: "oklch(62.8% 0.258 29.2)", unit: "1.000, 0.000, 0.000" },
                { tag: "#ffffff", rgb: "rgb(255, 255, 255)", hsl: "hsl(0 0% 100%)", hsv: "hsv(0 0% 100%)", oklch: "oklch(100.0% 0.000 0.0)", unit: "1.000, 1.000, 1.000" },
                { tag: "#000000", rgb: "rgb(0, 0, 0)", hsl: "hsl(0 0% 0%)", hsv: "hsv(0 0% 0%)", oklch: "oklch(0.0% 0.000 0.0)", unit: "0.000, 0.000, 0.000" },
                { tag: "#30a0c0", rgb: "rgb(48, 160, 192)", hsl: "hsl(193 60% 47%)", hsv: "hsv(193 75% 75%)", unit: "0.188, 0.627, 0.753" },
                { tag: "#ff00fe", hsl: "hsl(300 100% 50%)" },
                { tag: "#ff0001", hsl: "hsl(0 100% 50%)" }
            ];
        }
        function test_written(data) {
            compare(ColourForms.written(data.tag, "hex"), data.tag);
            compare(ColourForms.written(data.tag, "none such"), data.tag);
            for (const form of ["rgb", "hsl", "hsv", "oklch", "unit"])
                if (data[form])
                    compare(ColourForms.written(data.tag, form), data[form]);
        }

        function test_read() {
            for (const [text, wanted] of [["#35A152", "#35a152"], [" 35a152\n", "#35a152"], ["#abc", "#aabbcc"], ["rgb(53, 161, 82)", "#35a152"],
                    ["rgb(53 161 82)", "#35a152"], ["rgb(256, 0, 0)", ""], ["#12345", ""], ["", ""], ["red", ""], ["#35a152; rm", ""]])
                compare(ColourForms.read(text), wanted, text);
            for (const form of ["hex", "rgb"])
                compare(ColourForms.read(ColourForms.written("#35a152", form)), "#35a152");
        }

        function test_nearest() {
            const own = { red: "#c5210f", blue: "#0a66c2", grey: "#6a7282" };
            compare(Palette.nearest("#ff0000", own), "red");
            compare(Palette.nearest("#101060", own), "blue");
            compare(Palette.nearest("#777777", own), "grey");
            compare(Palette.nearest("#777777", {}), "");
        }
    }

    TestCase {
        name: "Palettes"
        readonly property var none: Palettes.read("").palettes

        function test_reading() {
            compare(Palettes.read(""), { palettes: [{ name: "", colours: [] }], broken: false });
            compare(Palettes.read("{").broken, true);
            for (const text of ["null", "[]", "5", '{"palettes": 5}', '{"palettes": [null, 3]}'])
                compare(Palettes.read(text), { palettes: [{ name: "", colours: [] }], broken: false }, text);
            const found = Palettes.read(JSON.stringify({ palettes: [{ name: "a\nb\u202e", colours: [{ colour: "#ABCDEF" },
                { colour: "red" }, null, { colour: "#abcde" }, { colour: "#000000", name: "x".repeat(99) }] }] })).palettes[0];
            compare(found.name, "a b");
            compare(found.colours, [{ colour: "#abcdef", name: "" }, { colour: "#000000", name: "x".repeat(60) }]);
            compare(Palettes.read(Palettes.written([found])).palettes, [found]);
        }

        function test_changing() {
            let all = Palettes.withColour(Palettes.withColour(none, 0, "#111111", "one"), 0, "#222222", "");
            compare(all[0].colours.map(one => one.colour), ["#222222", "#111111"], "the newest is first");
            all = Palettes.withColour(all, 0, "#111111", "");
            compare(all[0].colours, [{ colour: "#111111", name: "one" }, { colour: "#222222", name: "" }], "picked anew it keeps its name");
            all = Palettes.withPalette(Palettes.withName(all, 0, "#222222", " two "), "Mine", []);
            compare(all[0].colours[1].name, "two");
            compare(Palettes.withoutColour(all, 0, "#111111")[0].colours.length, 1);
            compare(Palettes.renamed(all, 1, "Yours")[1].name, "Yours");
            compare(Palettes.withoutPalette(all, 1).length, 1);
            compare(Palettes.withoutPalette(all, 0).map(one => one.colours.length), [0, 0], "the first is only emptied");
            compare(none[0].colours.length, 0, "nothing given is changed");
        }

        function test_limits() {
            let all = none;
            for (let i = 0; i < 510; i++)
                all = Palettes.withColour(all, 0, "#" + i.toString(16).padStart(6, "0"), "");
            compare(all[0].colours.length, 500);
            compare(all[0].colours[0].colour, "#0001fd");
            for (let i = 0; i < 60; i++)
                all = Palettes.withPalette(all, "p", []);
            compare(all.length, 50);
        }

        function test_writing_out() {
            const colours = [{ colour: "#35a152", name: "green" }, { colour: "#0a0b0c", name: "" }];
            compare(Palettes.asText(colours, colour => colour), "#35a152  green\n#0a0b0c\n");
            compare(Palettes.asGimp("Mine", colours), "GIMP Palette\nName: Mine\nColumns: 0\n#\n 53 161  82\tgreen\n 10  11  12\t#0a0b0c\n");
        }
    }

    TestCase {
        name: "ColourPicker"
        when: windowShown

        function test_kept_ones_and_the_magnifier() {
            compare(findChild(picker, "kept"), null);
            picker.kept = ["#35a152", "#0a66c2"].concat(Array(100).fill("#111111"));
            waitForItemPolished(findChild(picker, "kept").parent);
            mouseClick(findChild(picker, "kept"));
            compare(chosen.signalArguments[0][0], "#35a152");
            compare(picker.colour, "#35a152");
            mouseClick(findChild(picker, "pick"));
            compare(pickAsked.count, 1);
            verify(findChild(picker, "done").mapToItem(picker, 0, 0).y < picker.implicitHeight);
        }
    }
}
