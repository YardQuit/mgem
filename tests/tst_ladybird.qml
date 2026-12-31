// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Settings
import "../qml/Mgem/Settings/Look.js" as Look
import "../qml/Mgem/Programs/Ladybird.js" as Ladybird

TestCase {
    name: "Ladybird"

    function dark(theme, settings) {
        const request = new XMLHttpRequest();
        request.open("GET", Qt.resolvedUrl(`../themes/${theme}.json`), false);
        request.send();
        const found = Look.theme(request.responseText, true);
        compare(found.problems, [], theme);
        compare(found.values.name.toLowerCase(), theme, "the file was read");
        return Look.dressed(found.values, Look.settings(JSON.stringify(settings || {})).values);
    }

    function test_ready_made_themes_data() {
        return [{ tag: "green", takes: "harbor" }, { tag: "clay", takes: "copper" }, { tag: "mono", takes: "neutral" },
            { tag: "night", takes: "moss" }];
    }

    function test_ready_made_themes(row) {
        compare(Ladybird.theme(dark(row.tag)), row.takes);
    }

    // The accent colours of the Control Panel, on the grey paper where the accent decides.
    function test_accent_on_grey_paper_data() {
        return [{ tag: "#2f6bff", takes: "harbor" }, { tag: "#8e5cd9", takes: "lavender" },
            { tag: "#d6336c", takes: "cherry" }, { tag: "#e8730c", takes: "copper" },
            { tag: "#f2b705", takes: "saffron" }, { tag: "#888888", takes: "neutral" }];
    }

    function test_accent_on_grey_paper(row) {
        compare(Ladybird.theme(dark("mono", { accentColour: row.tag })), row.takes);
    }

    function test_the_paper_goes_before_the_accent() {
        compare(Ladybird.theme(dark("green", { accentColour: "#d6336c" })), "harbor");
    }

    function test_every_theme_of_ladybird_can_be_chosen() {
        const own = { harbor: "#2f6fd6", glacier: "#1798b8", lagoon: "#12957f", moss: "#3b8f3e", saffron: "#c99500",
            copper: "#d0631c", cherry: "#d1344b", blossom: "#d2459a", lavender: "#7563d4" };
        for (const [name, colour] of Object.entries(own))
            compare(Ladybird.theme({ paper: "#161616", accent: colour }), name);
    }
}
