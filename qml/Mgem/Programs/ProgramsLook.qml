// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Settings
import "Gtk.js" as Gtk
import "Kitty.js" as Kitty

/*!
    Passes the look on to other programs.

    GTK programs get a theme made here, in the person's folder for themes. In
    hyprland/mgem.lua Qt programs are told to take theirs from it. Newer GNOME programs bring their own look and
    take only light or dark and the font.

    Which theme, font and mode to use is kept where GNOME keeps its own choice, so
    bin/mgem-session puts that back when the session ends.

    The terminal, kitty, is given a config folder of MGEM's for the session, also in
    hyprland/mgem.lua. A person's own kitty.conf is read from there and not changed.
    Open terminals see by themselves that the file is new.
*/
Scope {
    id: look

    /*! The settings and the theme, from Settings. */
    required property var values
    required property var colours

    readonly property string gtk3: Gtk.css(3, values, colours)
    readonly property string gtk4: Gtk.css(4, values, colours)
    readonly property string themeName: Gtk.nameFor(gtk3 + gtk4)
    readonly property string themes: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/themes"
    // GTK counts in points, of which there are 72 to 96 pixels.
    readonly property string font: `${values.font} ${values.fontSize * 0.75}`
    readonly property list<string> choices: [
        "gtk-theme", themeName,
        "color-scheme", values.dark ? "prefer-dark" : "prefer-light",
        "font-name", font,
        "monospace-font-name", font
    ]

    function tell() {
        // A running one is started again when it is done.
        if (setter.running) {
            setter.again = true;
            return;
        }
        // The theme has to be there before it is chosen.
        gtk3File.write();
        gtk4File.write();
        setter.running = true;
    }

    onChoicesChanged: Qt.callLater(tell)
    Component.onCompleted: tell()

    GeneratedFile {
        name: "kitty/kitty.conf"
        text: Kitty.config(look.values, look.colours,
            (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/kitty/kitty.conf")
    }

    GeneratedFile {
        id: gtk3File
        folder: look.themes
        name: look.themeName + "/gtk-3.0/gtk.css"
        text: look.gtk3
    }

    GeneratedFile {
        id: gtk4File
        folder: look.themes
        name: look.themeName + "/gtk-4.0/gtk.css"
        text: look.gtk4
    }

    // Sets the choices, then takes away the themes of earlier looks.
    Process {
        id: setter
        property bool again: false
        command: ["sh", "-c", `themes=$1 name=$2
            shift 2
            while [ $# -gt 0 ]; do
                gsettings set org.gnome.desktop.interface "$1" "$2" || echo "cannot set $1" >&2
                shift 2
            done
            for theme in "$themes"/MGEM-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]; do
                [ "$theme" = "$themes/$name" ] || rm -rf "$theme"
            done`, "sh", look.themes, look.themeName, ...look.choices]
        onExited: {
            if (again) {
                again = false;
                Qt.callLater(look.tell);
            }
        }
    }
}
