// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Launcher
import "../qml/Mgem/Launcher" as Inside
import "../qml/Mgem/Launcher/DefaultRules.js" as DefaultRules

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

        function test_a_word_within_a_name_goes_before_a_part_of_one() {
            const named = names => names.map(name => ({ name, detail: "", words: "", value: "" }));
            for (const name of ["Visual Code", "Visual-Code", "Visual (Code)", "Ögon Code"])
                compare(ProgramRules.ranked(named(["Barcode", name]), "code").map(item => item.name), [name, "Barcode"]);
        }

        function test_told_pictures() {
            const name = "0123456789abcdef".repeat(4) + "-96x48.png";
            compare(ProgramRules.pictureIn("12 " + name), [12, name]);
            for (const line of ["", name, "12", "x " + name, "12 ../" + name, "12 " + name + "\n", "12 " + name.replace("0", "/"), "12 " + name + " more"])
                compare(ProgramRules.pictureIn(line), [], line);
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
                { tag: "no code", exec: "a b", files: [], found: [["a", "b"]] },
                { tag: "without files", exec: "a @@u %U @@ x%u %f", files: [], found: [["a", "@@u", "@@", "x"]] }
            ];
        }

        function test_commands(row) {
            compare(ProgramRules.commands(row.exec, row.files ?? ["file:///1", "file:///2"], "My %f", "pen"), row.found);
        }

        function test_quoted_codes_data() {
            return [
                { tag: "for a shell", exec: 'sh -c "say %f"' },
                { tag: "alone", exec: 'say "%f"' },
                { tag: "single", exec: "sh -c 'say %u'" },
                { tag: "beside quotes", exec: 'sh -c "say "%f' },
                { tag: "a space by a backslash", exec: String.raw`sh -c say\\ %F` },
                { tag: "a sign that belongs in quotes", exec: "sh -c true;%f" },
                { tag: "besides a good one", exec: 'say %f "x %f"' }
            ];
        }

        function test_quoted_codes(row) {
            compare(ProgramRules.takes(row.exec), "", "it takes no files");
            compare(ProgramRules.commands(row.exec, ["file:///$(touch%20x)"], "n", "").length, 0, "and is given none");
            compare(ProgramRules.commands(row.exec, [], "n", "").length, 1, "but starts without");
        }

        function test_quotes_elsewhere() {
            compare(ProgramRules.takes('"/opt/my app/run" "a;b" --x=%f'), "path");
            compare(ProgramRules.commands("a b", ["file:///1"], "n", "").length, 0, "one without a code is given none either");
        }

        function test_single() {
            verify(ProgramRules.single("a %f"));
            verify(ProgramRules.single("a --x=%F"));
            verify(!ProgramRules.single("a %F"));
            verify(!ProgramRules.single("a %i"));
        }

        function test_kind() {
            const file = (type, runs, here) => ({ type, runs, here });
            const text = ProgramRules.kind([file("text/plain", false, true), file("text/plain", true, false)], 2);
            compare([text.type, text.away, text.program, text.mixed].join(), "text/plain,true,false,false");
            verify(ProgramRules.kind([file("text/x-python", false, true), file("text/x-python", true, true)], 2).program, "one of them is enough");
            const mixed = ProgramRules.kind([file("text/plain", false, true), file("image/png", false, true)], 2);
            verify(mixed.mixed && mixed.type === "");
            const gone = ProgramRules.kind([file("text/plain", false, true)], 2);
            verify(!gone.mixed && gone.type === "");
            compare(ProgramRules.kind([], 1).type, "");
            for (const type of ["", "inode/directory", "x-scheme-handler/http", "a/../../b", "-a/b", "a/b\nusual c", "a/b c"])
                compare(ProgramRules.kind([file(type, false, true)], 1).type, "", type);
        }

        function test_programs_for() {
            const all = ProgramRules.kindsIn("type text/plain\nname A type of text\nusual a.b\nfits c\nfits a.b\nsays c\ntype a/b\n");
            const found = all["text/plain"];
            compare([found.name, found.usual, ...found.fit, ...found.says].join("|"), "A type of text|a.b|c|a.b|c");
            compare(all["a/b"], { name: "", usual: "", fit: [], says: [], failed: false, before: "" });
            compare(ProgramRules.kindsIn(""), {});
        }

        function test_default_programs() {
            const programs = ["kitty", "foot", "Fox", "Paint", "View"].map(name =>
                ({ name: name, value: name.toLowerCase(), emulator: ["kitty", "foot"].includes(name) }));
            const kind = (usual, says, name) => ({ name: name ?? "", usual, fit: says, says });
            const known = {
                terminal: kind("kitty", []), "x-scheme-handler/https": kind("fox", ["fox"]),
                "image/jpeg": kind("view", ["paint", "view"]), "image/png": kind("paint", ["paint", "view"], "PNG image"),
                "image/webp": kind("fox", ["fox"], "WebP image"), "image/gif": kind("paint", ["paint"]), "image/qoi": kind("", []),
                "application/pdf": kind("not.there", []), "text/plain": { name: "", usual: "", fit: ["fox"], says: [] }
            };
            const found = DefaultRules.found(programs, known);
            const names = purpose => found[purpose].choices.map(item => item.value).join();
            compare([names("terminal"), names("web"), names("pictures")], ["kitty,foot", "fox", "paint,view"]);
            compare([found.pictures.usual, found.pictures.title], ["view", "View"]);
            compare(found.pictures.others, [{ title: "Paint", kinds: ["PNG image", "image/gif"] }, { title: "Fox", kinds: ["WebP image"] }]);
            compare(found.web.others, [], "what no program opens is not told of");
            compare([names("mail"), names("text"), found.mail.title], ["", "", ""], "one that opens a wider kind only is not offered");
            compare([names("pdf"), found.pdf.title], ["", "not.there"]);
            compare(DefaultRules.typesFor("pictures", "paint", programs, known), ["image/jpeg", "image/png", "image/gif"]);
            compare(DefaultRules.typesFor("terminal", "foot", programs, known), ["terminal"]);
            compare(DefaultRules.typesFor("pdf", "gone", programs, known), ["application/pdf"]);
        }

        function test_what_is_lit_stays() {
            const finder = createTemporaryObject(fresh, scene, { y: 400, width: 560 });
            chosen.target = finder;
            chosen.clear();
            finder.takeFocus();
            const some = names => scene.programs.filter(item => names.includes(item.name));
            finder.programs = some(["Files", "Firefox", "Profiler"]);
            wait(0);
            keyClick(Qt.Key_Down);
            finder.programs = scene.programs;
            keyClick(Qt.Key_Return);
            compare(chosen.signalArguments[0][0], "firefox", "also right after the change");
            finder.programs = some(["Calculator", "Files"]);
            wait(0);
            verify(!finder.lit, "one that is gone leaves none lit");
            keyClick(Qt.Key_Return);
            compare(chosen.count, 1);
            finder.programs = scene.programs;
            wait(0);
            verify(finder.lit, "until it is back");
            keyClick("p");
            wait(0);
            keyClick(Qt.Key_Return);
            compare(chosen.signalArguments[1][0], "profiler", "typing goes to the first");
            chosen.target = shared;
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
