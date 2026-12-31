// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Settings
import "Gtk.js" as Gtk
import "Icons.js" as Icons
import "Kitty.js" as Kitty
import "Ladybird.js" as Ladybird

/*!
    Passes the look on to other programs.

    GTK programs get a theme made here, in the person's folder for themes. In
    hyprland/mgem.lua Qt programs are told to take theirs from it. Newer GNOME programs bring their own look and
    take only light or dark and the font.

    MGEM's icons are written out as an icon theme, in the colours of the look. Both themes are kept for light and
    for dark mode, so that a switch only has to tell the programs. look.sh does the writing and the telling.

    Which themes, fonts and mode to use is kept where GNOME keeps its own choice, so
    bin/mgem-session puts that back when the session ends.

    The terminal, kitty, is given a config folder of MGEM's for the session, also in
    hyprland/mgem.lua. A person's own kitty.conf is read from there and not changed.
    Open terminals see by themselves that the file is new.

    Programs that draw a title bar themselves are told there too which buttons it has.

    Firefox and Ladybird are told in their profiles whether they have the desktop's title bar, and Ladybird which
    of its colour themes to have.
*/
Scope {
    id: look

    /*! The settings, with the theme. */
    required property Settings settings
    readonly property var values: settings.values
    readonly property var colours: settings.colours

    // The themes for the look in use, and those that are kept ready for the other mode, so that a switch writes
    // nothing. Both are as themesFor returns them.
    property var themes: null
    property var otherThemes: null
    readonly property string data: Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share"
    readonly property string state: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/mgem"
    // Each is a schema, a key and a value. bin/mgem-session puts back what was there, and so does an empty value
    // at once, for a key that had been given one.
    readonly property list<string> choices: [
        "interface", "gtk-theme", themes?.gtk ?? "",
        "interface", "icon-theme", themes?.icons ?? "",
        "interface", "color-scheme", values.dark ? "prefer-dark" : "prefer-light",
        "interface", "font-name", gtkFont("", 0),
        "interface", "monospace-font-name", gtkFont(values.fixedFont, values.fixedFontSize),
        "interface", "document-font-name",
        values.documentFont ? gtkFont(values.documentFont, values.documentFontSize) : "",
        // Hyprland cannot minimize, and an Electron program that has tried to takes no more clicks on its buttons.
        "wm.preferences", "button-layout", values.ownClose ? "appmenu:close" : ":"
    ]

    // A font as GTK names it, with that of the system for what is not given. GTK counts in points, of which there
    // are 72 to 96 pixels.
    function gtkFont(family: string, size: int): string {
        return `${family || values.font} ${(size || values.fontSize) * 0.75}`;
    }

    // Returns the themes in these colours: the names, `gtk` and `icons`, and what they are made from. A name comes
    // from the text of the files, so the icons stay when only the font changes.
    function themesFor(colours: var): var {
        const made = { colours: colours, values: values, drawn: JSON.stringify([values.sheets, colours]) };
        made.gtk = nameOf(gtkFiles(made));
        // Drawing over 500 icons to learn their name takes as long as some frames of the menu bar.
        const known = [themes, otherThemes].find(one => one?.drawn === made.drawn);
        made.icons = known?.icons ?? nameOf(iconFiles(made));
        return made;
    }

    // Each file has a path in its theme and a text.
    function gtkFiles(made: var): var {
        return [3, 4].map(version => ({ path: `gtk-${version}.0/gtk.css`, text: Gtk.css(version, made.values, made.colours) }))
            // While the desktop is dark GTK 4 looks for this file alone, and takes its own look when there is none.
            .concat({ path: "gtk-4.0/gtk-dark.css", text: '@import url("gtk.css");\n' },
                { path: "index.theme", text: "[Desktop Entry]\nType=X-GNOME-Metatheme\nName=MGEM\n" });
    }

    function iconFiles(made: var): var {
        return Icons.files(made.values, made.colours).concat({ path: "index.theme", text: Icons.index(made.colours) });
    }

    function nameOf(files: var): string {
        return Gtk.nameFor(files.map(file => file.path + file.text).join(""));
    }

    // Returns the files as look.sh reads them.
    function listed(folder: string, files: var): string {
        return files.map(file => `${folder}/${file.path}\n${file.text}\x1e`).join("") + "\x1e";
    }

    // What Firefox and Ladybird are told, as browsers.py takes it: the title bar, and Ladybird's colour theme, which
    // goes by the dark colours in either mode, as Ladybird.js says. follow sets it, when the settings and the colours
    // are both the new ones.
    property var forBrowsers: []

    function followBrowsers() {
        const wanted = [values.browserTitle ? "desktop" : "own",
            values.browserColours ? Ladybird.theme(settings.themeColours(true, "")) : "own"];
        // At each start too, for profiles that are new.
        if (wanted.join() !== forBrowsers.join()) {
            forBrowsers = wanted;
            browsers.tell();
        }
    }

    function follow() {
        followBrowsers();
        const before = themes;
        themes = themesFor(colours);
        if (before && before.values.dark !== values.dark)
            otherThemes = before;
        tell();
    }

    // The choices that programs were told last, and whether the other mode's themes have been written since.
    property string told: ""
    property bool ready: false

    // Most settings are nothing to other programs, and then nothing is started.
    function tell() {
        // One at a time, or the end of one would take away the themes of the next. It comes back here.
        if (setter.running)
            return;
        const wanted = [...choices].join("\n");
        if (wanted !== told) {
            told = wanted;
            ready = false;
            setter.start(themes, otherThemes, choices);
        } else if (!ready) {
            ahead.restart();
        }
    }

    // Writes the themes of the other mode, once the look has stayed for a moment.
    Timer {
        id: ahead
        interval: 1000
        onTriggered: {
            look.ready = true;
            look.otherThemes = look.themesFor(look.settings.themeColours(!look.values.dark, ""));
            setter.start(look.otherThemes, look.themes, []);
        }
    }

    // Settings and theme change together.
    onValuesChanged: Qt.callLater(follow)
    onColoursChanged: Qt.callLater(follow)
    Component.onCompleted: Qt.callLater(follow)

    GeneratedFile {
        name: "kitty/kitty.conf"
        text: Kitty.config(look.values, look.colours,
            (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/kitty/kitty.conf")
    }

    Process {
        id: browsers
        property bool again: false
        // Never "running = true" on one that runs: Quickshell would start it again by itself, and this once more.
        function tell() {
            if (running)
                again = true;
            else
                running = true;
        }
        command: ["/usr/bin/python3", "-I", Qt.resolvedUrl("browsers.py").toString().replace("file://", ""),
            ...look.forBrowsers]
        onExited: {
            if (again) {
                again = false;
                Qt.callLater(tell);
            }
        }
    }

    // Writes themes, unless they are there, sets the choices and takes away the themes of earlier looks.
    Process {
        id: setter
        property var made: null

        function start(themes: var, others: var, choices: var) {
            ahead.stop();
            made = themes;
            command = ["sh", Qt.resolvedUrl("look.sh").toString().replace("file://", ""), look.data, look.state,
                themes.gtk, themes.icons, others?.gtk ?? "", others?.icons ?? "", ...choices];
            running = true;
        }

        stdinEnabled: true
        // It asks for the files of a theme that is not there.
        stdout: SplitParser {
            onRead: asked => setter.write(asked === "icons" ? look.listed("icons/" + setter.made.icons, look.iconFiles(setter.made))
                : look.listed("themes/" + setter.made.gtk, look.gtkFiles(setter.made)))
        }
        onExited: Qt.callLater(look.tell)
    }
}
