// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtTest
import Mgem.Toolkit
import Mgem.Files

TestCase {
    name: "Listing"

    function test_dates() {
        compare(Listing.dateText(0), "", "none is known");
        const noon = new Date(2026, 11, 27, 12, 0);
        compare(Listing.dateText(noon.getTime() / 1000), noon.toLocaleString(Qt.locale(), Locale.ShortFormat));
    }

    // As "gio list" printed it for folders made for the purpose.
    function line(uri, size, kind, type, link, readable, executable, modified): string {
        const flag = value => value ? "TRUE" : "FALSE";
        return `${uri}\t${size}\t(${kind})\tstandard::is-symlink=${flag(link)} standard::fast-content-type=${type} `
            + `access::can-read=${flag(readable)} access::can-execute=${flag(executable)} time::modified=${modified}\n`;
    }

    function file(name, type, options): var {
        const has = Object.assign({ size: 3, kind: "regular", link: false, read: true, run: false, time: 5 }, options);
        return Listing.parse(line("file:///tmp/odd/" + name, has.size, has.kind, type, has.link, has.read, has.run,
            has.time), {})[0];
    }

    function test_names_data() {
        return [
            { tag: "space", uri: "file:///tmp/a%20b.txt", name: "a b.txt" },
            { tag: "line break", uri: "file:///tmp/new%0Aline", name: "new\nline" },
            { tag: "percent", uri: "file:///tmp/100%25%20%C3%A9.odt", name: "100% é.odt" },
            { tag: "no text", uri: "file:///tmp/bad%FF%20%C3%A9.txt", name: "bad\ufffd \ufffd\ufffd.txt" },
            { tag: "folder", uri: "file:///tmp/sub/", name: "sub" }
        ];
    }

    function test_names(row) {
        compare(Listing.nameOf(row.uri), row.name);
    }

    function test_cut() {
        compare(Listing.cut("abcdefgh", 8, 5), "abcdefgh");
        compare(Listing.cut("abcdefgh", 6, 3), "abc\u2026gh");
        compare(Listing.cut("ab  defgh", 5, 4), "ab\u2026", "no space is left at the end");
        compare(Listing.cut("abcde  h", 4, 0), "\u2026h");
        compare(Listing.cut("\ud83d\ude00".repeat(4), 3, 2), "\ud83d\ude00".repeat(2) + "\u2026", "none is parted");
        compare(Listing.cut("\ud83d\ude00".repeat(3), 3, 2), "\ud83d\ude00".repeat(3), "each counts as one");
    }

    function test_hidden_characters_are_shown() {
        compare(Listing.shown("a\nb\tc"), "a\ufffdb\ufffdc");
        compare(Listing.shown("letter\u202etxt.exe"), "letter\ufffdtxt.exe");
        compare(Listing.shown("a.pdf\u00ad\u3164\u2800.exe"), "a.pdf\ufffd\ufffd\ufffd.exe");
        compare(Listing.shown("é 日本 ☃ ❤️ 👩‍💻"), "é 日本 ☃ ❤️ 👩‍💻");
        compare(Listing.titleOf("file:///a%E2%80%AEb", "file:///home"), "System/a\ufffdb/");
    }

    function test_uri_as_gio_spells_it() {
        compare(Listing.uriOf("/tmp/a;b/x !$&'()*+,:=@~_.-#?[]%é"),
            "file:///tmp/a%3Bb/x%20!$&'()*+,:=@~_.-%23%3F%5B%5D%25%C3%A9");
    }

    function test_parents() {
        compare(Listing.parentOf("file:///home/a/b"), "file:///home/a");
        compare(Listing.parentOf("file:///home"), "file:///");
        compare(Listing.parentOf("file:///"), "");
        compare(Listing.parentOf("trash:///"), "");
        compare(Listing.parentOf("sftp://host/a"), "sftp://host/");
    }

    function test_titles() {
        const home = "file:///home/kim";
        compare(Listing.titleOf(home, home), "Home/");
        compare(Listing.titleOf(home + "/my%20letters", home), "Home/my letters/");
        compare(Listing.titleOf("file:///home/kimberley", home), "System/home/kimberley/");
        compare(Listing.titleOf("file:///", home), "System/");
        compare(Listing.titleOf("trash:///old", home), "Trash/old/");
        compare(Listing.pathOf("file:///a%20b/%C3%A9.png"), "/a b/é.png");
        compare(Listing.pathOf("file:///a/%FF.png"), "", "a name that is no text");
        compare(Listing.pathOf("trash:///a.png"), "");
        compare(Listing.titleOf("file:///run/media/me/MY%20STICK", home), "MY STICK/");
        compare(Listing.titleOf("file:///run/media/me/MY%20STICK/a", home), "MY STICK/a/");
        compare(Listing.titleOf("file:///run/media/me/Home/Documents", home), "Home (drive)/Documents/");
        compare(Listing.titleOf("file:///run/media/me", home), "System/run/media/me/");
    }

    function test_marks_data() {
        return [
            { tag: "folder", kind: "directory", run: true, emblem: "", folder: true },
            { tag: "closed folder", kind: "directory", read: false, emblem: "lock", folder: true },
            { tag: "folder without entry", kind: "directory", emblem: "lock", folder: true },
            { tag: "link to a folder", kind: "directory", run: true, link: true, emblem: "link", folder: true },
            { tag: "broken link", kind: "symlink", read: false, link: true, emblem: "link", folder: false },
            { tag: "closed file", kind: "regular", read: false, emblem: "lock", folder: false }
        ];
    }

    function test_marks(row) {
        const { kind, read = true, run = false, link = false } = row;
        const item = file("x", "inode/x", { kind, read, run, link });
        compare(item.emblem, row.emblem);
        compare(item.folder, row.folder);
    }

    function test_icons_data() {
        return [
            ["text/plain", "text-x-generic"], ["text/markdown", "text-x-generic"], ["text/x-csrc", "text-x-script"], ["text/x-todo-txt", "text-x-generic"],
            ["application/json", "text-x-script"], ["application/x-shellscript", "text-x-script"],
            ["text/html", "text-html"], ["application/pdf", "application-pdf"],
            ["application/epub+zip", "application-epub+zip"], ["application/zip", "package-x-generic"],
            ["application/x-compressed-tar", "package-x-generic"], ["application/x-xz-compressed-tar", "package-x-generic"],
            ["application/x-rpm", "application-x-rpm"], ["application/vnd.efi.iso", "application-x-cd-image"],
            ["application/vnd.oasis.opendocument.text", "text-x-generic"],
            ["application/vnd.oasis.opendocument.spreadsheet", "x-office-spreadsheet"],
            ["application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "x-office-spreadsheet"],
            ["application/vnd.openxmlformats-officedocument.wordprocessingml.document", "text-x-generic"],
            ["application/vnd.openxmlformats-officedocument.presentationml.presentation", "x-office-presentation"],
            ["image/svg+xml", "image-x-generic"], ["audio/flac", "audio-x-generic"], ["video/mp4", "video-x-generic"],
            ["font/otf", "font-x-generic"], ["application/vnd.oasis.opendocument.formula-template", "font-x-generic"],
            ["application/x-zerosize", "text-x-generic"], ["message/rfc822", "message-rfc822"],
            ["application/octet-stream", "unknown"], ["", "unknown"]
        ].map(([type, icon]) => ({ tag: type, type, icon }));
    }

    function test_icons(row) {
        compare(Listing.iconFor(row.type, false), row.icon);
        verify(Drawings.has(row.icon));
    }

    function test_programs_data() {
        return [
            ["application/vnd.microsoft.portable-executable", false, true], ["application/x-executable", false, true],
            ["application/x-pie-executable", false, true], ["application/x-sharedlib", false, true],
            ["application/vnd.appimage", false, true], ["application/x-desktop", false, true],
            ["application/java-archive", false, true], ["application/x-java", false, true],
            ["application/x-java-jnlp-file", false, true], ["application/x-msi", false, true],
            ["application/x-bat", false, true], ["application/hta", false, true], ["text/vbscript", false, true],
            ["text/vbscript.encode", false, true], ["text/jscript.encode", false, true],
            ["application/x-powershell", false, true], ["application/x-python-bytecode", false, true],
            ["application/x-shar", false, true], ["application/x-ms-shortcut", false, true],
            ["application/x-mswinurl", false, true], ["application/x-ms-dos-executable", false, true],
            ["application/octet-stream", true, true], ["", true, true], ["application/x-shellscript", true, true],
            ["text/x-python", true, true], ["text/x-python3", true, true], ["application/x-perl", true, true],
            ["application/x-shellscript", false, false], ["text/x-python", false, false],
            ["application/octet-stream", false, false], ["text/plain", true, false], ["image/jpeg", true, false],
            ["application/pdf", true, false], ["text/javascript", false, false], ["text/x-java", false, false],
            ["image/vnd.microsoft.icon", false, false], ["application/x-msdownload", false, true],
            ["application/vnd.ms-excel", false, false], ["application/msword", false, false],
            ["application/vnd.openxmlformats-officedocument.wordprocessingml.document", false, false],
            ["video/x-ms-wmv", false, false], ["audio/x-ms-wma", false, false],
            ["application/vnd.oasis.opendocument.text", true, false], ["application/zip", false, false]
        ].map(([type, run, program]) => ({ tag: type + (run ? ", may be run" : ""), type, run, program }));
    }

    function test_programs(row) {
        compare(Listing.isProgram(row.type, row.run), row.program);
    }

    // As "gio info" prints it.
    function answer(path, type, run): string {
        return `uri: file:///tmp/x\nlocal path: ${path}\nunix mount: a b\nattributes:\n  standard::type: 1\n`
            + (type ? `  standard::content-type: ${type}\n` : "") + `  access::can-execute: ${run}\n`;
    }

    function test_may_open() {
        verify(Listing.mayOpen(answer("/tmp/a.txt", "text/plain", "FALSE")));
        verify(!Listing.mayOpen(answer("/tmp/Letter to Anna", "application/vnd.microsoft.portable-executable", "FALSE")));
        verify(!Listing.mayOpen(answer("/tmp/run", "application/x-shellscript", "TRUE")));
        verify(!Listing.mayOpen(answer("/tmp/none", "", "FALSE")));
        verify(!Listing.mayOpen(""));
        const forged = "/tmp/a\n  standard::content-type: text/plain\n  access::can-execute: FALSE";
        verify(!Listing.mayOpen(answer(forged, "application/x-executable", "TRUE")));
        verify(!Listing.mayOpen(answer(forged, "application/x-shellscript", "TRUE")));
    }

    function test_facts() {
        const told = output => Listing.facts(output).map(({ type, runs, here }) => `${type} ${runs} ${here}`).join(", ");
        const text = answer("/tmp/a", "text/plain", "FALSE"), run = answer("/tmp/b", "text/x-python", "TRUE");
        compare(told(text + run), "text/plain false true, text/x-python true true");
        compare(told("uri: trash:///a\nattributes:\n  standard::content-type: a/b\n"), "a/b true false", "nothing said of it running");
        compare(told(""), "");
        // The path imitates a whole answer and the beginning of another file.
        const forged = "/tmp/a\n  standard::content-type: text/plain\n  access::can-execute: FALSE\nuri: file:///tmp/c";
        compare(told(answer(forged, "application/x-executable", "TRUE")), "text/plain false true, application/x-executable true false",
            "what is true is still there");
        verify(!Listing.mayOpen(answer(forged, "application/x-executable", "TRUE")));
    }

    function test_one_kind() {
        const file = (type, more) => Object.assign({ type, readable: true, folder: false }, more);
        verify(Listing.oneKind([file("text/plain")]));
        verify(Listing.oneKind([file("a/b"), file("a/b")]));
        verify(!Listing.oneKind([file("a/b"), file("a/c")]));
        verify(!Listing.oneKind([]));
        verify(!Listing.oneKind([file("a/b"), file("a/b", { readable: false })]));
        verify(!Listing.oneKind([file("inode/directory", { folder: true })]));
        verify(!Listing.oneKind([file("inode/symlink")]), "a link to nothing");
        verify(!Listing.oneKind([{ uri: "drive:1", name: "STICK" }]), "what is no file");
    }

    function test_name_stays_one_argument() {
        const uri = "file:///tmp/$(touch%20x);'\"";
        compare(Listing.checkCommand([uri]).pop(), uri);
        const open = Listing.openCommand(uri);
        compare(open.pop(), uri);
        verify(!open.join(" ").includes("touch"));
    }

    function test_places() {
        const output = line("file:///home/kim/Music", 0, "directory", "inode/directory", false, true, true, 1);
        compare(Listing.parse(output, { "file:///home/kim/Music": "folder-music" })[0].icon, "folder-music");
        compare(Listing.parse(output, {})[0].icon, "folder");
    }

    function test_order() {
        const items = [file("b10.txt", "text/plain", { size: 1, time: 3 }), file("b9.txt", "text/plain", { size: 9, time: 1 }),
                       file(".A.txt", "text/plain", { size: 5, time: 2 }), file("z", "inode/directory", { kind: "directory" })];
        const names = order => Listing.sorted(items, order).map(item => item.name).join(" ");
        compare(names("name"), "z .A.txt b9.txt b10.txt");
        compare(names("date"), "z b10.txt .A.txt b9.txt");
        compare(names("size"), "z b9.txt .A.txt b10.txt");
        compare(items[0].name, "b10.txt");
        const kinds = [file("b.txt", "text/plain", {}), file("c.png", "image/png", {}), file("a.txt", "text/plain", {}),
                       file("y", "inode/directory", { kind: "directory" }), file("d.pdf", "application/pdf", {})];
        compare(Listing.sorted(kinds, "type").map(item => item.name).join(" "), "y d.pdf c.png a.txt b.txt");
    }

    function test_summary() {
        compare(Listing.summary([]), "No items.");
        compare(Listing.summary([{ size: 1 }]), "1 byte used in 1 item.");
        verify(/^48.?213 bytes used in 2 items\.$/.test(Listing.summary([{ size: 48000 }, { size: 213 }])));
        compare(Listing.summary([{ size: 1 }, { size: 2 }, { size: 4 }], [{ size: 1 }, { size: 4 }]), "5 bytes in 2 of 3 items.");
        verify(/^3.2 GB$/.test(Listing.sizeText(3.2e9)));
        verify(/^1.0 MB$/.test(Listing.sizeText(1e6)));
    }

    function test_editable() {
        const types = ["image/png", "image/jpeg", "image/svg+xml", "image/gif", "text/plain", "inode/directory", ""];
        compare(types.map(type => Listing.isPicture(type)).join(), "true,true,true,true,false,false,false");
        compare(types.map(type => Listing.isEditable(type)).join(), "true,true,true,false,false,false,false");
    }

    function test_nothing_printed() {
        const one = line("file:///tmp/a", 1, "regular", "text/plain", false, true, false, 1);
        compare(Listing.parse(one + "\n" + one, {}).length, 2);
        compare(Listing.parse("", {}).length, 0);
        compare(Listing.parse("nonsense\n\n", {}).length, 0);
    }

    function test_command_keeps_the_folder_one_argument() {
        const words = Listing.command("file:///tmp/a%20b", true);
        compare(words[words.length - 1], "file:///tmp/a%20b");
        verify(words.includes("--hidden"));
        verify(!Listing.command("file:///tmp", false).includes("--hidden"));
    }

    function test_command_for_folders_within() {
        const words = Listing.command("file:///tmp/a%20$b", false, true);
        compare(words[0], "sh");
        verify(!words[2].includes("tmp"), "the folder is not part of the script");
        compare(words[4], "/tmp/a $b");
        compare(Listing.command("smb://there/a", false, true)[0], "gio", "elsewhere only the folder itself");
    }

    function test_large_folder() {
        let output = "";
        for (let i = 20000; i > 0; i--)
            output += line("file:///tmp/big/file" + i + ".txt", i, "regular", "text/plain", false, true, false, i);
        const start = Date.now(), items = Listing.sorted(Listing.parse(output, {}), "name");
        const took = Date.now() - start;
        console.info("20000 items took", took, "ms");
        compare(items.length, 20000);
        compare(items[19999].name, "file20000.txt");
        verify(took < 3000);
    }

    function test_files_in_a_list() {
        compare(Listing.filesIn("# a list\r\nfile:///a%20b\r\nfile:///c\r\n"), ["file:///a%20b", "file:///c"]);
        compare(Listing.filesIn("file:///a\nhttps://example.org/b\n"), [], "all or nothing");
        compare(Listing.filesIn("file://host/a\n"), []);
        compare(Listing.filesIn(""), []);
    }

    function test_same_file() {
        verify(Listing.same("file:///a%28b%29", "file:///a(b)"));
        verify(!Listing.same("file:///a", "file:///b"));
        verify(!Listing.same("trash:///a", "trash:///b"));
    }

    function test_a_name_that_no_file_has() {
        compare(Listing.freeName([], "anna-secret.asc"), "anna-secret.asc");
        compare(Listing.freeName(["anna-secret.asc"], "anna-secret.asc"), "anna-secret-2.asc");
        compare(Listing.freeName(["anna-secret.asc", "anna-secret-2.asc"], "anna-secret.asc"), "anna-secret-3.asc");
        compare(Listing.freeName(["key"], "key"), "key-2");
    }

    function test_a_path_that_is_typed_data() {
        return [{ tag: "b c.txt", uri: "/f/b%20c.txt" }, { tag: "../b", uri: "/b" }, { tag: "./b//c/", uri: "/f/b/c" },
            { tag: "/b/c", uri: "/b/c" }, { tag: "/", uri: "/" }, { tag: "../../../..", uri: "/" },
            { tag: "~", uri: "/home/a" }, { tag: "~/b", uri: "/home/a/b" }, { tag: "~b", uri: "/f/~b" },
            { tag: "a%20b?#", uri: "/f/a%2520b%3F%23" }, { tag: "..b", uri: "/f/..b" }];
    }

    function test_a_path_that_is_typed(row) {
        compare(Listing.resolved("file:///f", row.tag, "file:///home/a"), "file://" + row.uri);
    }

    function test_a_text_with_others_in_it() {
        compare(Listing.fill("%1 has %2 and %1, %3", "%2", "%1"), "%2 has %1 and %2, %3");
        compare(Listing.fill("%2 of %1", 3, "$&"), "$& of 3");
    }

    function test_what_cannot_be_read() {
        compare(Listing.unreadable({ type: "a/b", readable: true }), "");
        verify(Listing.unreadable({ type: "a/b", readable: false }) !== "");
        verify(Listing.unreadable({ type: "inode/symlink", readable: true }) !== "");
    }

    function test_what_a_new_name_replaces() {
        const length = (name, folder) => Listing.stemLength({ name: name, folder: !!folder });
        compare(["letter.txt", "a.tar.gz", ".hidden", "none"].map(name => length(name)), [6, 5, 7, 4]);
        compare(length("v1.2", true), 4);
        compare(["a.b.pdf", ".hidden", "none"].map(name => Listing.besideName(name, ".copy")),
            ["a.b.copy.pdf", ".hidden.copy", "none.copy"]);
    }
}
