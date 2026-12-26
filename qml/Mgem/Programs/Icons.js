// SPDX-License-Identifier: GPL-3.0-or-later
// An icon theme for other programs, from the drawings in Mgem.Toolkit. What is not
// drawn there comes from GNOME's icons or KDE's.
.pragma library
.import Mgem.Toolkit 1.0 as Toolkit
.import "Colours.js" as Colours

// Drawn for each of these sizes, so that outlines are whole pixels; the last one also
// serves for everything larger.
const sizes = [16, 22, 24, 32, 48, 96];

// Other names that programs ask for, and what is shown.
const aliases = {
    "inode-directory": "folder", "folder-open": "folder", "folder-publicshare": "folder",
    "folder-templates": "folder", "folder-new": "folder", "user-desktop": "folder",
    "folder-downloads": "folder-download", "folder-images": "folder-pictures", "folder-image": "folder-pictures",
    "folder-sound": "folder-music", "folder-video": "folder-videos", "folder-development": "folder-code",
    "folder-home": "user-home", "x-office-document": "text-x-generic", "text-plain": "text-x-generic",
    "application-octet-stream": "unknown", "application-x-zerosize": "unknown", "drive-optical": "media-optical",
    "drive-harddisk-solidstate": "drive-harddisk", "drive-harddisk-system": "drive-harddisk",
    "folder-remote": "network-workgroup", "network-server": "network-workgroup"
};

/** Returns the files of the theme, each with its `path` in it and its `text`, on one line for a drawing. */
function files(values, colours) {
    const painted = { ink: colours.ink, paper: colours.paper, accent: colours.accent, onaccent: colours.accentInk };
    const found = [];
    for (const size of sizes) {
        const drawn = new Map(Toolkit.Drawings.names().map(name =>
            [name, Toolkit.Drawings.svg(name, size, values.sheets, "", painted)]));
        for (const alias of Object.keys(aliases))
            drawn.set(alias, drawn.get(aliases[alias]));
        for (const [name, text] of drawn)
            found.push({ path: `${size}/${name}.svg`, text: text });
    }
    return found;
}

/** Returns the theme's index.theme. */
function index(colours) {
    const folder = size => `[${size}]\nSize=${size}\nContext=Places\n`
        + (size === 96 ? "Type=Scalable\nMinSize=64\nMaxSize=1024\n" : "Type=Threshold\nThreshold=2\n");
    return "[Icon Theme]\nName=MGEM\nComment=Made by MGEM from its settings\nInherits=Adwaita,"
        + (Colours.isDark(colours) ? "breeze-dark" : "breeze") + ",hicolor\nDirectories=" + sizes.join(",") + "\n\n"
        + sizes.map(folder).join("\n");
}
