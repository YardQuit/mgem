// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.About

Item {
    id: scene
    width: 600
    height: 600

    property var copied: []
    property int finishes: 0

    AboutSheet {
        id: sheet
        width: implicitWidth
        height: implicitHeight
        program: Catalogue.programs["mgem-pdf"]
        onCopyAsked: text => scene.copied.push(text)
        onFinished: scene.finishes++
    }

    TestCase {
        name: "About"
        when: windowShown

        function init() {
            sheet.program = Catalogue.programs["mgem-pdf"];
            sheet.version = "0.0.1";
            sheet.build = "12, commit 1a2b3c4, 2026-12-29";
            sheet.facts = { hyprland: "0.57.0", system: "Some Linux 1", computer: "private-name" };
            sheet.reset();
            scene.copied = [];
        }

        function fact(key: string): var {
            return findChild(sheet, "fact-" + key)?.text;
        }

        function test_what_is_shown() {
            compare(findChild(sheet, "name").text, "PDF");
            compare(findChild(sheet, "sentence").text, "Shows PDF documents.");
            compare(fact("version"), "0.0.1");
            compare(fact("build"), "12, commit 1a2b3c4, 2026-12-29");
            compare(fact("author"), "Michael A Jones");
            compare(fact("copyright"), "(C) 2026 Michael A Jones");
            verify(fact("licence").includes("version 3 or later"));
            compare(fact("restsOn"), "Poppler");
            verify(findChild(sheet, "terms").text.includes("It comes with absolutely no warranty."));
            sheet.program = Catalogue.programs["mgem-files"];
            compare(fact("restsOn"), undefined);
        }

        function test_from_the_source_tree_there_is_no_build() {
            sheet.version = "from source";
            sheet.build = "";
            compare(fact("version"), "from source");
            compare(fact("build"), undefined);
        }

        function test_a_program_with_a_version_of_its_own() {
            sheet.program = Object.assign({ version: "2.0" }, Catalogue.programs["mgem-text"]);
            compare(fact("version"), "2.0");
            compare(fact("build"), undefined);
        }

        function test_copy() {
            const button = findChild(sheet, "copy");
            mouseClick(button);
            compare(scene.copied, ["Program: PDF\nVersion: 0.0.1\nBuild: 12, commit 1a2b3c4, 2026-12-29\n"
                + "Hyprland: 0.57.0\nSystem: Some Linux 1\n"]);
            compare(button.text, "Copied");
            sheet.reset();
            compare(button.text, "Copy");
            sheet.facts = {};
            compare(sheet.report(), "Program: PDF\nVersion: 0.0.1\nBuild: 12, commit 1a2b3c4, 2026-12-29\n");
        }

        function test_ok() {
            const before = scene.finishes;
            mouseClick(findChild(sheet, "ok"));
            compare(scene.finishes, before + 1);
            sheet.forceActiveFocus();
            keyClick(Qt.Key_Return);
            compare(scene.finishes, before + 2);
            findChild(sheet, "copy").forceActiveFocus();
            keyClick(Qt.Key_Return);
            compare([scene.finishes, scene.copied.length], [before + 2, 1], "Return there copies");
        }

        function test_every_program_has_what_is_shown() {
            for (const key in Catalogue.programs) {
                const one = Catalogue.programs[key];
                verify(one.name && one.icon && one.sentence.endsWith("."), key);
                verify(one.name.length <= 20, "the bar takes no longer name: " + key);
            }
        }
    }
}
