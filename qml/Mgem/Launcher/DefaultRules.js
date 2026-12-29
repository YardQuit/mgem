// SPDX-License-Identifier: GPL-3.0-or-later
// What the usual programs are chosen for, and which kinds of files each of these is.
.pragma library
.import Mgem.Files as Files

// The first kind of each is the one that a program has to open to be offered. A kind stands here by its name in the
// system's list and not by another name for it, since GIO finds no program by those.
const purposes = {
    terminal: ["terminal"],
    web: ["x-scheme-handler/https", "x-scheme-handler/http", "text/html", "application/xhtml+xml"],
    mail: ["x-scheme-handler/mailto"],
    files: ["inode/directory"],
    text: ["text/plain", "text/markdown", "application/json", "application/toml", "application/yaml",
        "application/x-zerosize"],
    pictures: ["image/jpeg", "image/png", "image/webp", "image/gif", "image/svg+xml", "image/svg+xml-compressed",
        "image/heif", "image/avif", "image/jxl", "image/bmp", "image/tiff", "image/x-tga", "image/vnd.microsoft.icon",
        "image/x-portable-pixmap", "image/qoi"],
    music: ["audio/mpeg", "audio/flac", "audio/x-vorbis+ogg", "audio/x-opus+ogg", "audio/ogg", "audio/mp4", "audio/aac",
        "audio/vnd.wave", "audio/matroska", "audio/x-ms-wma"],
    video: ["video/mp4", "video/matroska", "video/webm", "video/vnd.avi", "video/quicktime", "video/mpeg", "video/ogg",
        "video/x-theora+ogg", "video/3gpp", "video/mp2t", "video/x-flv", "video/x-ms-wmv"],
    pdf: ["application/pdf"]
};

/** Returns all the kinds, for kinds.sh. */
function allTypes() {
    return [].concat(...Object.values(purposes));
}

// Whether a program says that it opens a kind.
function opens(item, type, known) {
    return type === "terminal" ? item.emulator : (known[type]?.says ?? []).includes(item.value);
}

/**
 * Returns for each purpose, by its name, what there is to choose. `programs` are as ProgramList has them and
 * `known` is what ProgramRules.kindsIn returns. Each has its `choices`, as PickList has its items, the `usual` one by its id and its
 * `title`, both "" when there is none, and the `others`, which open some of the kinds in its place: the `title` of each
 * and the `kinds` in words. Kinds that no program opens are left out.
 */
function found(programs, known) {
    const titleOf = id => programs.find(item => item.value === id)?.name ?? Files.Listing.shown(id);
    const all = {};
    for (const [purpose, types] of Object.entries(purposes)) {
        const usual = known[types[0]]?.usual ?? "", others = {};
        for (const type of types) {
            const kind = known[type];
            if (kind?.usual && kind.usual !== usual)
                others[kind.usual] = (others[kind.usual] ?? []).concat(Files.Listing.shown(kind.name || type));
        }
        all[purpose] = {
            usual, title: titleOf(usual),
            choices: programs.filter(item => item.value === usual || opens(item, types[0], known))
                .map(({ name, value, detail }) => ({ name, value, detail })),
            others: Object.entries(others).map(([id, kinds]) => ({ title: titleOf(id), kinds }))
        };
    }
    return all;
}

/** Returns the kinds of a purpose that a program says it opens, and always the first one. */
function typesFor(purpose, program, programs, known) {
    const item = programs.find(item => item.value === program), types = purposes[purpose];
    return types.filter((type, index) => index === 0 || item && opens(item, type, known));
}
