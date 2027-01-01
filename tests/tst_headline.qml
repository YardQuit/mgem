// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit

Item {
    id: scene
    width: 400
    height: 200

    Rectangle { anchors.fill: parent; color: Theme.paper }
    Headline { id: headline; x: 20; y: 20; width: 300; text: "Fonts" }

    TestCase {
        name: "Headline"
        when: windowShown

        function init() {
            headline.text = "Fonts";
            headline.lit = false;
        }

        function pixel(x, y): color {
            return grabImage(scene).pixel(x, y);
        }

        function label(): var {
            return Array.from(headline.children).find(item => item instanceof Label);
        }

        function test_the_band_is_as_wide_as_the_part() {
            const band = pixel(300, 20 + headline.height / 2), paper = pixel(340, 20 + headline.height / 2);
            verify(!Qt.colorEqual(band, paper), `${band} is as the paper`);
            verify(Qt.colorEqual(pixel(300, 24 + headline.height), paper), "and it ends below the letters");
        }

        function test_the_letters_are_large_and_follow_the_font() {
            verify(label().font.bold);
            verify(label().font.pixelSize > Theme.fontSize);
            verify(label().y >= 0 && label().y + label().height <= headline.height, "they are within the band");
        }

        function test_what_was_searched_for_is_shown_as_selected() {
            verify(!Qt.colorEqual(pixel(25, 20 + headline.height / 2), Theme.accent));
            headline.lit = true;
            tryVerify(() => Qt.colorEqual(pixel(25, 20 + headline.height / 2), Theme.accent));
            verify(!Qt.colorEqual(pixel(300, 20 + headline.height / 2), Theme.accent), "only the name is");
        }

        function test_a_long_name_stays_within_the_band() {
            headline.text = "A name that is a good deal longer than the band has room for";
            verify(label().truncated);
            verify(label().x + label().width <= headline.width);
        }
    }
}
