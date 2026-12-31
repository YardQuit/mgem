// SPDX-License-Identifier: GPL-3.0-or-later
// A theme for GTK 3 and GTK 4, made from the settings. Qt programs take their
// colours from the GTK 3 one.
.pragma library
.import Mgem.Toolkit as Toolkit

const sources = {
    3: { light: "/org/gtk/libgtk/theme/Adwaita/gtk-contained.css",
        dark: "/org/gtk/libgtk/theme/Adwaita/gtk-contained-dark.css" },
    4: { light: "/org/gtk/libgtk/theme/Default/Default-light.css",
        dark: "/org/gtk/libgtk/theme/Default/Default-dark.css" }
};

// GTK's own theme is read first, for its measures, and has rules for many special
// cases. A selector that also names what no widget is called weighs more than those.
function weighty(rules) {
    return rules.replace(/([^{}]+)\{/g, (_, selectors) =>
        selectors.replace(/\s+$/, "").split(",").map(selector => selector + ":not(#mgem)").join(",") + " {");
}

/** Returns the style sheet for GTK `version`, 3 or 4. Takes what Settings.qml has. */
function css(version, values, colours) {
    const { paper, ink, accent, accentInk, dim } = colours;
    const line = `1px solid ${ink}`, thin = `1px solid ${Toolkit.Contrast.mix(paper, ink, 0.25)}`;
    const radius = Math.min(6, values.corners), trough = Toolkit.Contrast.mix(paper, ink, 0.25);
    // Without a line, how far a bar is filled could not be seen with an accent close to what is around it.
    // GTK's own theme puts the filled part over the trough's border, where the trough would cut the line off.
    const edged = Toolkit.Contrast.faint(accent, paper) || Toolkit.Contrast.faint(accent, trough);
    const popups = version === 3 ? "menu, .menu, .context-menu, popover.background" : "popover > contents";
    const items = version === 3 ? "menuitem" : "popover modelbutton";
    // Chromium takes this for its menus but not the line around them. In light mode their shadow parts them from the
    // window, and in dark mode it is not seen.
    const dark = Toolkit.Contrast.isDark(colours);
    const raised = dark ? Toolkit.Contrast.mix(paper, Toolkit.Contrast.faint(accent, paper) ? ink : accent, 0.16) : paper;
    // Names that programs, and Qt, look colours up by.
    const names = {
        theme_bg_color: paper, theme_fg_color: ink, theme_base_color: paper, theme_text_color: ink,
        theme_selected_bg_color: ink, theme_selected_fg_color: paper, insensitive_bg_color: paper,
        insensitive_fg_color: dim, insensitive_base_color: paper, theme_unfocused_bg_color: paper,
        theme_unfocused_fg_color: ink, theme_unfocused_base_color: paper, theme_unfocused_text_color: ink,
        theme_unfocused_selected_bg_color: ink, theme_unfocused_selected_fg_color: paper, borders: ink,
        unfocused_borders: ink, accent_color: Toolkit.Contrast.readable(accent, colours, 4.5), accent_bg_color: accent,
        accent_fg_color: accentInk
    };
    // What is selected in a list or a menu, as in MGEM's own. Selected text stays in ink.
    const selected = `background-color: ${accent}; color: ${accentInk};`
        + (Toolkit.Contrast.faint(accent, paper) ? ` box-shadow: inset 0 0 0 1px ${ink};` : "");
    return `/* Made by MGEM from its settings. Changes made here are lost. */
@import url("resource://${sources[version][dark ? "dark" : "light"]}");
${Object.keys(names).map(name => `@define-color ${name} ${names[name]};`).join("\n")}
${weighty(`
* { text-shadow: none; -gtk-icon-shadow: none; transition: none; }
window, .background, dialog, stack, box.sidebar, viewport, scrolledwindow, notebook > stack, paned,
actionbar, statusbar, toolbar, .toolbar, .view, view, textview, textview text, iconview, treeview.view, list,
listview, columnview, calendar, tooltip.background, infobar {
    background-color: ${paper};
    background-image: none;
    color: ${ink};
}
label { color: inherit; }
label:disabled, .dim-label { color: ${dim}; opacity: 1; }
link, button.link, button.link label { color: ${Toolkit.Contrast.readable(accent, colours, 4.5)}; }

headerbar, .titlebar, menubar, notebook > header {
    background: ${paper};
    color: ${ink};
    border: none;
    border-bottom: ${line};
    box-shadow: none;
}
headerbar:backdrop, .titlebar:backdrop { background: ${paper}; color: ${dim}; }

button, spinbutton, entry, combobox button {
    background: ${paper};
    color: ${ink};
    border: ${line};
    border-radius: ${radius}px;
    box-shadow: none;
}
button:hover { background: ${Toolkit.Contrast.mix(paper, ink, 0.08)}; }
button:active, button:checked { background: ${ink}; color: ${paper}; }
button:disabled, entry:disabled { background: ${paper}; color: ${dim}; border-color: ${dim}; }
button.suggested-action { background: ${accent}; color: ${accentInk}; }
button.suggested-action:active { background: ${ink}; color: ${paper}; }
button.flat, button.titlebutton, spinbutton button, headerbar button.flat, modelbutton {
    background: transparent;
    border-color: transparent;
}
button.flat:hover, button.titlebutton:hover, spinbutton button:hover { background: ${Toolkit.Contrast.mix(paper, ink, 0.08)}; }
button.flat:active, button.flat:checked { background: ${ink}; color: ${paper}; }
entry:focus, entry:focus-within, button:focus { outline: 1px dashed ${dim}; outline-offset: -4px; }

${popups} {
    background: ${raised};
    color: ${ink};
    border: ${line};
    border-radius: ${values.corners}px;
    box-shadow: none;
}
${items} { color: ${ink}; }
${items}:hover, ${items}:selected { ${selected} }
menubar > menuitem:hover, menubar > menuitem:selected, menubar > item:selected { background: ${ink}; color: ${paper}; }
${items}:disabled { color: ${dim}; }

*:selected, row:selected, treeview.view:selected, iconview:selected { ${selected} }
selection, selection:selected, textview text selection:selected, entry selection:selected {
    background-color: ${ink};
    color: ${paper};
}
row:selected label { color: ${accentInk}; }

check, radio { background: ${paper}; color: ${ink}; border: ${line}; box-shadow: none; }
check:checked, radio:checked, check:indeterminate { background: ${ink}; color: ${paper}; }
switch { background: ${paper}; border: ${line}; }
switch:checked { background: ${accent}; }
switch slider, scale slider { background: ${paper}; border: ${line}; box-shadow: none; }
scale trough, progressbar trough { background: ${trough}; border: none;${edged ? " min-height: 6px;" : ""} }
scale highlight, progressbar progress {
    background: ${accent};
    border: ${edged ? `${line}; margin: 0; min-height: 4px` : "none"};
}

scrollbar { background: ${paper}; border: none; }
scrollbar slider { background: ${ink}; border-radius: 8px; }
notebook > header tab { color: ${dim}; }
notebook > header tab:checked { color: ${ink}; box-shadow: inset 0 -3px ${ink}; }
frame > border, separator { border-color: ${Toolkit.Contrast.mix(paper, ink, 0.25)}; }
separator { background: ${Toolkit.Contrast.mix(paper, ink, 0.25)}; }
tooltip, tooltip.background { border: ${thin}; border-radius: ${radius}px; }
tooltip * { color: ${ink}; }
`)}`;
}

/**
 * Returns a name for the theme with this text. GTK reads a theme once and then goes
 * by its name, so another look needs another name.
 */
function nameFor(text) {
    let sum = 5381;
    for (let i = 0; i < text.length; i++)
        sum = (sum * 33 + text.charCodeAt(i)) % 4294967296;
    return "MGEM-" + sum.toString(16).padStart(8, "0");
}
