// SPDX-License-Identifier: GPL-3.0-or-later
// Turns what GIO's command "gio list" prints into the items of a file window,
// and says how folders, sizes and names are shown.
.pragma library
.import Mgem.Region as Region
.import Mgem.Toolkit as Toolkit

const attributes = ["standard::fast-content-type", "standard::is-symlink", "access::can-read",
                    "access::can-execute", "time::modified"];

/**
 * Returns the command that lists `folder`, a URI. GIO goes by names alone and opens no files. With `deep` it
 * lists the folders within as well, eight levels down on the same drive, but no hidden ones and none behind a link.
 */
function command(folder, hidden, deep) {
    const list = ["gio", "list", "--print-uris", ...(hidden ? ["--hidden"] : []), "--attributes=" + attributes.join()];
    if (!deep || !folder.startsWith("file:///"))
        return [...list, folder];
    // One that cannot be read is passed over, but not the first.
    return ["sh", "-c", 'top="$1"; shift; "$@" "$top" || exit; '
        + 'find "$top" -xdev -mindepth 1 -maxdepth 8 -name ".*" -prune -o -type d -print0 | xargs -0 -r "$@"; exit 0',
        "sh", pathOf(folder), ...list];
}

/** Returns the last part of a URI as text. Bytes that are no text become the replacement character. */
function nameOf(uri) {
    const last = uri.replace(/\/+$/, "").replace(/^.*\//, "");
    try {
        return decodeURIComponent(last);
    } catch (error) {
        return last.replace(/(%[0-9a-f]{2})+/gi, bytes => {
            try {
                return decodeURIComponent(bytes);
            } catch (error) {
                return bytes.replace(/%[89a-f][0-9a-f]/gi, "\ufffd").replace(/%[0-7][0-9a-f]/gi, decodeURIComponent);
            }
        });
    }
}

// What cannot be seen in a name, or changes how the rest of it reads.
const hidden = /[\x00-\x1f\x7f-\x9f\xad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180e\u200b\u200e\u200f\u2028-\u202e\u2060-\u206f\u2800\u3164\ufeff\uffa0]|\udb40[\udc00-\udc7f]/g;

/**
 * Returns a name as it is shown, on one line. Characters that cannot be seen but
 * change how the rest reads, such as those that turn the direction of the text,
 * could make a program look like a letter, so they are shown as a mark.
 */
function shown(name) {
    return name.replace(hidden, "\ufffd");
}

/** Returns a text with what \c shown marks written as \uXXXX, for where it must still be told which it was. */
function spelled(text) {
    return text.replace(hidden, found => found.split("")
        .map(sign => "\\u" + sign.charCodeAt(0).toString(16).padStart(4, "0")).join(""));
}

/** Returns a text with others in the place of its %1, %2 and so on, whatever stands in those. A name can have "%2". */
function fill(text, ...others) {
    return text.replace(/%([1-9])/g, (mark, at) => others[at - 1] ?? mark);
}

/**
 * Returns `text` with at most `most` letters. A longer one keeps its first `head` letters and as many of its last as
 * there is then room for, with a mark between. An emoji counts as one and is not parted.
 */
function cut(text, most, head) {
    // Qt's engine parts the two halves of such a letter in Array.from.
    const letters = text.match(/[\ud800-\udbff][\udc00-\udfff]|[^]/g) ?? [];
    if (letters.length <= most)
        return text;
    const start = letters.slice(0, head).join(""), end = letters.slice(letters.length - (most - 1 - head)).join("");
    // No space is left beside a mark at either end.
    return (end ? start : start.replace(/\s+$/, "")) + "\u2026" + (start ? end : end.replace(/^\s+/, ""));
}

// What Unicode calls Default_Ignorable_Code_Point, all of which takes no room, from DerivedCoreProperties.txt of
// Unicode 18.0.0. Qt's engine has no name for the property, and matches those past U+FFFF by their two halves.
const unseen = "(?:[\\u00ad\\u034f\\u061c\\u115f\\u1160\\u17b4\\u17b5\\u180b-\\u180f\\u200b-\\u200f\\u202a-\\u202e"
    + "\\u2060-\\u206f\\u3164\\ufe00-\\ufe0f\\ufeff\\uffa0\\ufff0-\\ufff8]"
    + "|\\ud82f[\\udca0-\\udca3]|\\ud834[\\udd73-\\udd7a]|[\\udb40-\\udb43][\\udc00-\\udfff])";
// Two spaces or more in a row, and one at either end, whatever stands unseen between them.
const blanks = new RegExp("(?:\\s" + unseen + "*){2,}|^" + unseen + "*\\s|\\s" + unseen + "*$", "g");

// Names that give the same here look the same. What is only unseen is kept in what is shown, where it joins the letters
// of some scripts and of emoji.
function look(title) {
    const all = new RegExp(unseen, "g");
    return title.replace(all, "").normalize("NFKC").replace(all, "").replace(/\s+/g, " ").trim();
}

/**
 * Returns what each of `things` is called, by its key. Each has a `key` and its name as `shown`. A name is cut by
 * `shorten`, spaces that would not be noticed are drawn, and one that ends in dots is set in quotation marks, so that
 * it is not taken for a line that opens a window. Two that would look alike are told apart by what `markOf` gives for
 * each, where that differs, and otherwise by a number, which the first does without.
 */
function toldApart(things, markOf, shorten) {
    const drawn = name => name.replace(blanks, run => run.replace(/\s/g, "\u2423"));
    const named = text => /(\.\.|\u2026)$/.test(look(text)) ? "\u201c" + text + "\u201d" : text;
    const title = thing => named(shorten(drawn(thing.shown)));
    const list = things.map(thing => ({ key: thing.key, mark: markOf(thing), title: title(thing) }));
    // Grouped by their look, which is worked out once for each: a window can hold very many.
    const groups = new Map();
    for (const one of list) {
        const shape = look(one.title);
        groups.set(shape, (groups.get(shape) ?? []).concat(one));
    }
    for (const alike of groups.values()) {
        if (alike.some(other => other.mark !== alike[0].mark))
            alike.forEach(one => one.title += " (" + one.mark + ")");
    }
    // What is still alike gets a number that no name has already.
    const looks = list.map(one => look(one.title)), taken = new Set(looks), seen = new Set(), found = {};
    list.forEach((one, place) => {
        let title = one.title;
        if (seen.has(looks[place])) {
            let number = 2;
            while (taken.has(look(one.title + " (" + number + ")")))
                number++;
            title = one.title + " (" + number + ")";
            taken.add(look(title));
        }
        seen.add(looks[place]);
        found[one.key] = title;
    });
    return found;
}

/**
 * Returns the command that runs `words`, a program which goes on until it is stopped, so that
 * it ends with this one however this one ends; alone it would stay behind. The Process that runs
 * it has its input open, with stdinEnabled: it is the closing of the input that is noticed.
 */
function tied(words) {
    return ["sh", "-c", 'exec 3<&0; "$@" 3<&- & watch=$!; { read -r _ <&3; kill $watch; } & input=$!; '
        + 'trap "kill $watch" TERM; wait $watch; kill $input', "sh", ...words];
}

/** Returns the URI of a path in the file system, spelled as GIO spells it. */
function uriOf(path) {
    return "file://" + encodeURIComponent(path).replace(/%(2F|24|26|2B|2C|3A|3D|40)/g, decodeURIComponent);
}

/** Returns the folder that holds `uri`, or "" for the top. */
function parentOf(uri) {
    const [, start, path] = /^([^:]*:\/\/[^/]*)(\/.*)$/.exec(uri) ?? [];
    if (!path || path === "/")
        return "";
    return start + (path.replace(/\/+$/, "").replace(/\/[^/]*$/, "") || "/");
}

// The kinds that glycin reads. applications/mgem-pictures.desktop and mgem-mimeapps.list have the same.
const pictures = [
    "image/jpeg", "image/png", "image/webp", "image/gif", "image/svg+xml", "image/svg+xml-compressed",
    "image/heif", "image/heic", "image/avif", "image/jxl", "image/bmp", "image/tiff", "image/x-tga",
    "image/vnd.microsoft.icon", "image/x-portable-pixmap", "image/qoi"
];

/** Whether a file of this type is a picture that MGEM can show itself. */
function isPicture(type) {
    return pictures.includes(type);
}

/**
 * Whether the window that changes a picture takes one of this type. It makes one picture that stands still, and nobody
 * would be told that the rest of a moving one is missing.
 */
function isEditable(type) {
    return isPicture(type) && type !== "image/gif";
}

/** Returns the path of a file's URI, or "" when it has none that can be written as text. */
function pathOf(uri) {
    try {
        return uri.startsWith("file:///") ? decodeURIComponent(uri.slice(7)) : "";
    } catch (error) {
        return "";
    }
}

/**
 * Returns the URI of what is typed in the folder `folder`, a URI: a name, a path from there, from the top or, with "~",
 * from the folder `home`.
 */
function resolved(folder, typed, home) {
    const atHome = /^~(\/|$)/.test(typed), start = atHome ? home : typed.startsWith("/") ? "file:///" : folder;
    const parts = start.replace(/^file:\/\//, "").split("/");
    for (const part of (atHome ? typed.slice(1) : typed).split("/")) {
        if (part === "..")
            parts.pop();
        else if (part !== "" && part !== ".")
            parts.push(uriOf("/" + part).slice("file:///".length));
    }
    return "file:///" + parts.filter(part => part !== "").join("/");
}

/** Returns the folder of the drive that `uri` is on, where UDisks mounts drives, or "". */
function driveOf(uri) {
    return /^file:\/\/\/run\/media\/[^\/]+\/[^\/]+/.exec(uri)?.[0] ?? "";
}

/** Returns the name a drive is shown with. A label that imitates a place on the desktop is marked. */
function driveName(label) {
    const name = shown(label.trim());
    // Signs that take no room would make it look the same without being the same.
    const seen = name.replace(/[\u200b-\u200f\u2060\ufe00-\ufe0f\ufeff]/g, "").trim();
    return /^(home|system|trash)$/i.test(seen) ? name + " (drive)" : name;
}

/** Whether `uri` is `folder` or lies in it. */
function within(uri, folder) {
    return uri === folder || uri.startsWith(folder.replace(/\/$/, "") + "/");
}

/** Returns a folder's title, such as "Home/letters/", "Trash/" or "STICK/letters/" for a drive. */
function titleOf(uri, home) {
    const drive = driveOf(uri), inHome = within(uri, home);
    const top = drive ? driveName(nameOf(drive)) : uri.startsWith("trash:") ? "Trash" : "System";
    const rest = uri.slice(inHome ? home.length : drive ? drive.length : uri.replace(/^([^:]*:\/\/[^/]*).*$/, "$1").length);
    const parts = rest.split("/").filter(part => part !== "").map(part => shown(nameOf(part)));
    return [inHome ? "Home" : top, ...parts, ""].join("/");
}

// The first that fits decides. The names are those of the toolkit's icons.
const kinds = [
    // By its name an OpenType font, .otf, is also a template for formulas.
    [/^(font\/|application\/(x-font|vnd\.ms-opentype))|formula-template$/, "font-x-generic"],
    [/^application\/pdf$/, "application-pdf"],
    [/^(text\/html|application\/xhtml)/, "text-html"],
    [/^application\/epub/, "application-epub+zip"],
    [/^message\//, "message-rfc822"],
    [/rpm|debian.*package|vnd\.debian|flatpak/, "application-x-rpm"],
    [/cd-image|iso9660|efi\.iso|raw-disk-image|qemu-disk/, "application-x-cd-image"],
    [/spreadsheet|ms-excel|text\/(csv|tab-separated)/, "x-office-spreadsheet"],
    [/presentation|powerpoint/, "x-office-presentation"],
    [/opendocument\.(text|graphics|formula)|wordprocessing|msword|rtf|\/postscript/, "text-x-generic"],
    [/^image\//, "image-x-generic"],
    [/^(audio\/|application\/ogg)/, "audio-x-generic"],
    [/^video\//, "video-x-generic"],
    [/zip|tar$|compress|\/x-7z|\/(x-|vnd\.)?rar|xz|zstd|\/x-(ar|cpio|lz\w*)$|java-archive/, "package-x-generic"],
    [/x-(ms-dos-)?executable|x-pie-executable|appimage|x-desktop|portable-executable/, "application-x-executable"],
    [/^application\/x-zerosize$|^text\/(plain|markdown|org|x-(log|readme|copying|authors|changelog|install|tex|bibtex|todo-txt|credits|news))/, "text-x-generic"],
    [/^text\/|json|xml|yaml|toml|javascript|script|sql|\/x-(perl|php|ruby|awk)/, "text-x-script"]
];

// Icons by type, since a folder holds many files of few types.
const known = new Map();

/** Returns the icon for a file of the content type `type`. */
function iconFor(type, executable) {
    if (!known.has(type))
        known.set(type, kinds.find(([pattern]) => pattern.test(type))?.[1] ?? "");
    return known.get(type) || (executable ? "application-x-executable" : "unknown");
}

/** Returns why an item, as `parse` returns it, cannot be read, as a sentence, or "" when it can. */
function unreadable(item) {
    return item.type === "inode/symlink" ? "What this link points to is gone."
        : item.readable ? "" : "You have no permission to read this file.";
}

// Types that some program on a desktop runs, or that hold code for one.
const programs = new RegExp("executable|appimage|sharedlib|x-desktop|x-bat|ms-(dos|win|installer|shortcut)|\\/x-ms|microsoft"
    + "|windows|java|jnlp|python-bytecode|\\/hta$|vbs|jscript|powershell|x-shar$|x-(elf|core|object)|mswinurl");
// Documents whose types look like the above.
const documents = /^(image|audio|video|font)\/|^text\/x-java$|officedocument|ms-(excel|word|powerpoint|opentype|fontobject)|javascript/;
const scripts = /^text\/x-|script|\/x-(perl|php|ruby|awk)/;

/**
 * Whether opening a file of the content type `type` could start a program. Such
 * files are not opened: a folder may hold files from anywhere. A script counts
 * when it is marked as one that may be run.
 */
function isProgram(type, executable) {
    if (programs.test(type) && !documents.test(type))
        return true;
    return executable && (scripts.test(type) || type === "" || type === "application/octet-stream");
}

/** What is said when a program is to be opened. */
const programRefused = "This file may be a program. Programs are not started from here.";

/** Returns the command that finds out what files really are, from their contents. `facts` reads what it prints. */
function checkCommand(uris) {
    // Some of the words that are read would be in the person's language.
    return ["env", "-u", "LANGUAGE", "LC_ALL=C.UTF-8",
        "gio", "info", "--attributes=standard::type,standard::content-type,access::can-execute", ...uris];
}

/**
 * Returns what `checkCommand` printed about each file: its `type`, or "", whether it may be marked as one that `runs`,
 * and whether it is `here`, with a path. One that is gone is left out. A path with line feeds in it could look like an
 * answer or like another file. That only adds to the list, since what is true of each file is printed after its path.
 */
function facts(output) {
    return ("\n" + output).split("\nuri: ").slice(1).map(part => {
        const lines = part.split("\n");
        const last = label => lines.filter(line => line.startsWith("  " + label + ": ")).pop()?.slice(label.length + 4);
        return {
            type: last("standard::content-type") ?? "", runs: last("access::can-execute") !== "FALSE",
            here: lines.some(line => line.startsWith("local path: "))
        };
    });
}

/** Whether a file may be opened, by what `checkCommand` printed about it. */
function mayOpen(output) {
    const found = facts(output);
    return found.length > 0 && found.every(({ type, runs }) => type !== "" && !isProgram(type, runs));
}

/** Whether the items are files, all of one kind and to be read, so that one program can be asked to open them. */
function oneKind(items) {
    return items.length > 0 && items.every(item => item.type && item.type === items[0].type && item.readable && !item.folder
        && !item.type.startsWith("inode/"));
}

/** Returns the command that opens a file. What the opened program prints goes nowhere, not to the window. */
function openCommand(uri) {
    return ["sh", "-c", 'exec gio open "$1" >/dev/null 2>&1', "sh", uri];
}

// Returns what stands between `label` and the next space.
function valueOf(text, label) {
    const at = text.indexOf(label);
    if (at < 0)
        return "";
    const start = at + label.length, end = text.indexOf(" ", start);
    return text.slice(start, end < 0 ? undefined : end);
}

/**
 * Returns the items in what `command` printed. `places` maps the URI of a folder
 * with a purpose, such as the one for music, to its icon.
 */
function parse(output, places) {
    const items = [];
    for (const line of output.split("\n")) {
        const parts = line.split("\t");
        if (parts.length < 4)
            continue;
        const [uri, size, kind, rest] = parts;
        const folder = kind === "(directory)", link = rest.includes("::is-symlink=TRUE");
        const readable = !rest.includes("::can-read=FALSE"), executable = rest.includes("::can-execute=TRUE");
        const type = valueOf(rest, "content-type="), name = nameOf(uri);
        items.push({
            uri, name, folder, type, link, readable, executable,
            size: folder ? 0 : Number(size),
            modified: Number(valueOf(rest, "::modified=")),
            icon: folder ? places?.[uri] ?? "folder" : iconFor(type, executable),
            emblem: link ? "link" : readable && (executable || !folder) ? "" : "lock",
            key: name.replace(/^\.+/, "").toLowerCase().replace(/\d+/g, digits => digits.padStart(12, "0")),
            folded: Toolkit.Search.folded(name)
        });
    }
    return items;
}

const orders = {
    name: () => 0,
    date: (a, b) => b.modified - a.modified,
    size: (a, b) => b.size - a.size,
    type: (a, b) => (a.type > b.type) - (a.type < b.type)
};

/**
 * Returns the items in the order "name", "date", "size" or "type", folders first. The newest and largest come first,
 * and those that are alike go by name.
 */
function sorted(items, order) {
    return [...items].sort((a, b) => b.folder - a.folder || orders[order](a, b) || a.key.localeCompare(b.key)
        || (a.uri < b.uri ? -1 : 1));
}

/** Returns a size as text: "48,213 bytes" or "3.2 GB". */
function sizeText(bytes) {
    if (bytes < 1e6)
        return Region.Format.number(bytes) + (bytes === 1 ? " byte" : " bytes");
    const [unit, name] = [[1e12, "TB"], [1e9, "GB"], [1e6, "MB"]].find(([least]) => bytes >= least);
    return Region.Format.number(bytes / unit, 1) + " " + name;
}

/** Returns a time, in seconds since 1970, in the short form of the region, or "" when there is none. */
function dateText(seconds) {
    return seconds > 0 ? Region.Format.moment(new Date(seconds * 1000)) : "";
}

/**
 * Returns the info line of a folder, or of the \a chosen items when they are several. Folders in it
 * count as items, not with their contents.
 */
function summary(items, chosen = []) {
    if (items.length === 0)
        return "No items.";
    if (chosen.length > 1)
        return `${sizeText(chosen.reduce((sum, item) => sum + item.size, 0))} in ${chosen.length} of ${items.length} items.`;
    const bytes = items.reduce((sum, item) => sum + item.size, 0);
    return `${sizeText(bytes)} used in ${Region.Format.number(items.length)} item${items.length === 1 ? "" : "s"}.`;
}

/** Returns the files in a "text/uri-list", or an empty list when something else is in it. */
function filesIn(list) {
    const uris = list.split(/\r?\n/).filter(line => line !== "" && !line.startsWith("#"));
    return uris.every(uri => uri.startsWith("file:///")) ? uris : [];
}

/** Whether two URIs mean the same file. Programs differ in which letters they write as numbers. */
function same(one, other) {
    return one === other || pathOf(one) !== "" && pathOf(one) === pathOf(other);
}

/** Returns a name for another version of a file, with `word` before the ending that tells its kind. */
function besideName(name, word) {
    const stem = stemLength({ name: name, folder: false });
    return name.slice(0, stem) + word + name.slice(stem);
}

/** Returns a name, or the first of NAME-2, NAME-3 and so on before its ending, that none of `names` is. */
function freeName(names, name) {
    let free = name;
    for (let number = 2; names.includes(free); number++)
        free = besideName(name, "-" + number);
    return free;
}

/** Returns how many letters of a name come before the ending that tells its kind. */
function stemLength(item) {
    const dot = item.name.lastIndexOf(".");
    return item.folder || dot <= 0 ? item.name.length : dot;
}
