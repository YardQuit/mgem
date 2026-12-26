// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import "../qml/Mgem/Shell/Tones.js" as Tones
import "../qml/Mgem/Settings/Look.js" as Look

TestCase {
    name: "Tones"

    // Points of grey, each as often as it is given.
    function points(...greys) {
        return [].concat(...greys.map(grey => [grey, grey, grey, 255]));
    }

    function test_levels() {
        const pale = Tones.levels(points(...Array.from({ length: 101 }, (_, i) => 100 + i)));
        verify(Math.abs(pale.black * 255 - 102) <= 1, pale.black * 255);
        verify(Math.abs(pale.white * 255 - 199) <= 1, pale.white * 255);
        const flat = Tones.levels(points(90, 90, 90));
        compare([flat.black, flat.white], [0, 1], "one tone is not stretched");
        compare(Tones.levels([]).white, 1);
    }

    function test_colours_follow_the_theme() {
        for (const dark of [false, true]) {
            const theme = Look.theme("{}", dark).values, tones = Tones.coloursOf(theme);
            compare(tones.low, dark ? theme.paper : theme.ink);
            compare(tones.middle, theme.desk);
            compare(tones.high, dark ? theme.ink : theme.paper);
        }
    }

    function test_setting() {
        const read = path => Look.settings(JSON.stringify({ wallpaper: path })).values.wallpaper;
        compare(read("/home/me/a b.png"), "/home/me/a b.png");
        for (const wrong of ["a.png", "http://example.org/a.png", "/a\nb", 3])
            compare(read(wrong), "", String(wrong));
    }
}
