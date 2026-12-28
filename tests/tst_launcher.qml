// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Launcher
import "../qml/Mgem/Launcher" as Inside

Item {
    id: scene
    width: 600
    height: 600

    function program(name: string, detail: string, words: string): var {
        return { value: name.toLowerCase(), name, detail, words, icon: "application-x-executable" };
    }

    readonly property var programs: [
        program("Calculator", "", "sum;"), program("Files", "File manager", "folder;"),
        program("Firefox", "Web browser", "internet;"), program("GNU Image Editor", "", "photo;"),
        program("Profiler", "", ""), program("Web Mail", "", "")
    ]

    Inside.LauncherBox {
        id: box
        width: 560
        programs: scene.programs
    }

    Inside.ProgramFinder {
        id: shared
        y: 400
        width: 560
        rows: 3
        twice: true
        programs: scene.programs
    }

    Component { id: fresh; Inside.ProgramFinder {} }

    SignalSpy { id: chosen; target: shared; signalName: "chosen" }
    SignalSpy { id: starts; target: box; signalName: "started" }

    TestCase {
        name: "Launcher"
        when: windowShown

        function init() {
            box.text = "";
            findChild(box, "list").currentIndex = 0;
            findChild(box, "entry").takeFocus();
            starts.clear();
            wait(0);
        }

        function names(text: string): string {
            return ProgramRules.ranked(scene.programs, text).map(item => item.name).join(", ");
        }

        function test_ranked() {
            compare(names("fi"), "Files, Firefox, Profiler", "the beginning first, then within");
            compare(names("web"), "Web Mail, Firefox", "a name before what is said about it");
            compare(names("ed im"), "GNU Image Editor", "the words in any order");
            compare(names("web fox"), "Firefox");
            compare(names("  PHOTO "), "GNU Image Editor");
            compare(names("nothing"), "");
            compare(names(""), scene.programs.map(item => item.name).join(", "));
            compare(names(".*("), "", "signs mean themselves");
        }

        function test_typing_and_return() {
            for (const letter of "fi")
                keyClick(letter);
            wait(0);
            keyClick(Qt.Key_Return);
            compare(starts.signalArguments[0][0], "files");
        }

        function test_the_first_is_lit_again() {
            keyClick("f");
            wait(0);
            keyClick(Qt.Key_Down);
            compare(findChild(box, "list").currentIndex, 1);
            keyClick("i");
            wait(0);
            compare(findChild(box, "list").currentIndex, 0);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(starts.signalArguments[0][0], "firefox");
        }

        function test_return_right_after_a_letter() {
            for (let i = 0; i < 4; i++)
                keyClick(Qt.Key_Down);
            keyClick("f");
            keyClick(Qt.Key_Return);
            compare(starts.count, 1);
            compare(starts.signalArguments[0][0], "files");
        }

        function test_ends_of_the_list() {
            keyClick(Qt.Key_Up);
            compare(findChild(box, "list").currentIndex, 0);
            keyClick(Qt.Key_PageDown);
            compare(findChild(box, "list").currentIndex, 5);
        }

        function test_whole_rows() {
            const list = findChild(box, "list");
            box.programs = Array.from({ length: 30 }, (_, i) => scene.program("Program " + i, "", ""));
            tryCompare(list, "count", 30);
            const row = findChild(box, "item0").height;
            compare(list.height, 8 * row);
            verify(box.height - list.y - list.height >= 8, "there is a margin below the last one");
            for (let i = 0; i < 11; i++)
                keyClick(Qt.Key_Down);
            compare(list.contentY % row, 0);
            mouseWheel(list, 50, 50, 0, -50);
            tryVerify(() => !list.moving && list.contentY % row === 0);
            box.programs = Qt.binding(() => scene.programs);
            tryCompare(list, "count", 6);
        }

        function test_nothing_found() {
            for (const letter of "zzz")
                keyClick(letter);
            wait(0);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Down);
            compare(starts.count, 0);
        }

        function test_click() {
            mouseClick(findChild(box, "item2"));
            compare(starts.signalArguments[0][0], "firefox");
        }

        function test_two_clicks() {
            chosen.clear();
            shared.takeFocus();
            mouseClick(findChild(shared, "item1"));
            wait(600);
            compare(chosen.count, 0, "one only selects");
            verify(findChild(shared, "entry").typing, "and what is typed still goes to the box");
            mouseDoubleClickSequence(findChild(shared, "item2"));
            compare(chosen.count, 1);
            compare(chosen.signalArguments[0][0], "firefox");
        }

        function test_nothing_is_lit_by_itself() {
            const finder = createTemporaryObject(fresh, scene, { y: 400, width: 560, eager: false });
            chosen.target = finder;
            chosen.clear();
            finder.programs = scene.programs;
            finder.takeFocus();
            wait(0);
            keyClick(Qt.Key_Return);
            compare(chosen.count, 0);
            verify(!finder.lit);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(chosen.signalArguments[0][0], "calculator");
            keyClick("p");
            keyClick(Qt.Key_Return);
            compare(chosen.signalArguments[1][0], "profiler", "what is typed for is lit");
            chosen.target = shared;
        }

        function test_words_data() {
            return [
                { tag: "plain", exec: "app  --new %U ", words: ["app", "--new", "%U"] },
                { tag: "quotes", exec: '"/opt/my app/run" "" --x="a b"c', words: ["/opt/my app/run", "", "--x=a bc"] },
                { tag: "single", exec: "sh -c 'echo \"$1\"' sh %f", words: ["sh", "-c", 'echo "$1"', "sh", "%f"] },
                // In the file each backslash is written twice, and a quoted one twice again.
                { tag: "backslashes", exec: String.raw`"c\\\\d" "e\\$f" u\\ v`, words: ["c\\d", "e$f", "u v"] },
                { tag: "nothing", exec: " ", words: [] }
            ];
        }

        function test_words(row) {
            compare(ProgramRules.words(row.exec), row.words);
        }

        function test_takes() {
            compare(ProgramRules.takes("a %U"), "uri");
            compare(ProgramRules.takes("a --file=%f"), "path");
            compare(ProgramRules.takes("a %f %u"), "uri");
            compare(ProgramRules.takes("a %i %c"), "");
            compare(ProgramRules.takes("a 100%%f"), "", "a percent sign and a letter");
        }

        function test_commands_data() {
            const one = "\x01file:///1\x01", two = "\x01file:///2\x01";
            return [
                { tag: "together", exec: "a -n %F -z", found: [["a", "-n", one, two, "-z"]] },
                { tag: "one at a time", exec: "a %u", found: [["a", one], ["a", two]] },
                { tag: "within a word", exec: "a --f=%F", found: [["a", "--f=" + one], ["a", "--f=" + two]] },
                { tag: "other codes", exec: "a %i -t %c %k 5%% %d%f",
                    found: [["a", "--icon", "pen", "-t", "My %f", "5%", one], ["a", "--icon", "pen", "-t", "My %f", "5%", two]] },
                { tag: "no code", exec: "a b", found: [["a", "b"]] },
                { tag: "without files", exec: "a @@u %U @@ x%u %f", files: [], found: [["a", "@@u", "@@", "x"]] }
            ];
        }

        function test_commands(row) {
            compare(ProgramRules.commands(row.exec, row.files ?? ["file:///1", "file:///2"], "My %f", "pen"), row.found);
        }

        function test_kind() {
            const text = ProgramRules.kind("file text/plain FALSE here\nfile text/plain TRUE away\nname Plain text\nusual a.b\nfits c\nfits a.b\n");
            compare([text.type, text.name, text.usual, text.fit.join(), text.away, text.program, text.mixed].join("|"),
                "text/plain|Plain text|a.b|c,a.b|true|false|false");
            verify(ProgramRules.kind("file text/x-python FALSE here\nfile text/x-python TRUE here\n").program, "one of them is enough");
            verify(ProgramRules.kind("file application/x-executable FALSE here\n").program);
            const mixed = ProgramRules.kind("file text/plain FALSE here\nfile image/png FALSE here\n");
            verify(mixed.mixed && mixed.type === "");
            const gone = ProgramRules.kind("file text/plain FALSE here\nfile none TRUE away\n");
            verify(!gone.mixed && gone.type === "");
            compare(ProgramRules.kind("").type, "");
            compare(ProgramRules.kind("file a/b FALSE here\n").name, "a/b", "a kind without a name");
        }

        function test_openers() {
            const programs = [["a", "uri"], ["b", ""], ["c", "path"], ["d", "uri"], ["e", "path"]].map(([value, takes]) => ({ value, takes }));
            const found = (fit, usual, away) => ProgramRules.openers(programs, { fit, usual, away })
                .map(item => item.value + (item.usual ? "*" : "") + (item.fits ? "+" : "")).join(" ");
            compare(found(["b", "c", "d", "e"], "e", false), "e*+ c+ d+ a");
            compare(found([], "", false), "a c d e");
            compare(found(["c", "d"], "c", true), "d+ a", "what has no path is not for all");
            compare(found([], "e", false), "e*+ a c d", "the usual one need not say that it opens them");
        }
    }
}
