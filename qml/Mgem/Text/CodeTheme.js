// SPDX-License-Identifier: GPL-3.0-or-later
// A theme of KDE's syntax highlighting with the colours of the palette, for the text editor.
.pragma library
.import Mgem.Toolkit as Toolkit

// Which colour each kind of word has, by the names that KDE's library has for the kinds. The others are in ink.
const kinds = {
    purple: ["Keyword", "ControlFlow"],
    blue: ["Function"],
    cyan: ["DataType", "BuiltIn", "Extension"],
    green: ["String", "VerbatimString", "Char"],
    sky: ["SpecialString", "SpecialChar", "Information", "RegionMarker"],
    orange: ["DecVal", "BaseN", "Float", "Constant", "Warning"],
    violet: ["Preprocessor", "Import"],
    yellow: ["Attribute", "Annotation"],
    crystal: ["Variable", "CommentVar"],
    grey: ["Comment", "Documentation"],
    red: ["Alert", "Error"]
};
const inInk = ["Normal", "Operator", "Others"];
const bold = ["Keyword", "ControlFlow", "Alert"];

/** Returns the text of a theme file of this name. `colours` are a theme's, as Look.dressed returns them. */
function file(name, colours) {
    const palette = Toolkit.Palette.palette(colours), styles = {};
    const style = (kind, colour) => styles[kind] = { "text-color": colour, "selected-text-color": colours.paper,
        "bold": bold.includes(kind) };
    for (const [colour, found] of Object.entries(kinds))
        found.forEach(kind => style(kind, palette[colour]));
    inInk.forEach(kind => style(kind, colours.ink));
    return JSON.stringify({ "metadata": { "name": name, "revision": 1 }, "text-styles": styles,
        "editor-colors": { "BackgroundColor": colours.paper, "TextSelection": colours.ink } }, null, 4) + "\n";
}
