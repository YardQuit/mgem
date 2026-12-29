// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Settings
import "Gtk.js" as Gtk
import "Icons.js" as Icons
import "Kitty.js" as Kitty

/*!
    Passes the look on to other programs.

    GTK programs get a theme made here, in the person's folder for themes. In
    hyprland/mgem.lua Qt programs are told to take theirs from it. Newer GNOME programs bring their own look and
    take only light or dark and the font.

    MGEM's icons are written out as an icon theme, in the colours of the look.

    Which themes, fonts and mode to use is kept where GNOME keeps its own choice, so
    bin/mgem-session puts that back when the session ends.

    The terminal, kitty, is given a config folder of MGEM's for the session, also in
    hyprland/mgem.lua. A person's own kitty.conf is read from there and not changed.
    Open terminals see by themselves that the file is new.

    Programs that draw a title bar themselves are told there too which buttons it has.

    Firefox and Ladybird are told in their profiles whether they have the desktop's title bar.
*/
Scope {
    id: look

    /*! The settings and the theme, from Settings. */
    required property var values
    required property var colours

    // Each is a theme: files with a path and a text of one line. Its name comes from
    // its text, so the icons stay when only the font changes.
    readonly property var gtk: [3, 4].map(version => ({ path: `gtk-${version}.0/gtk.css`,
        text: Gtk.css(version, values, colours).replace(/\n+/g, " ") }))
    readonly property var icons: Icons.files({ sheets: values.sheets }, colours)
    readonly property string gtkName: nameOf(gtk)
    readonly property string iconName: nameOf(icons)
    readonly property string data: Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share"
    readonly property string state: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/mgem"
    // Each is a schema, a key and a value. bin/mgem-session puts back what was there, and so does an empty value
    // at once, for a key that had been given one.
    readonly property list<string> choices: [
        "interface", "gtk-theme", gtkName,
        "interface", "icon-theme", iconName,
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

    function nameOf(files: var): string {
        return Gtk.nameFor(files.map(file => file.path + file.text).join(""));
    }

    // Returns the files as the script below reads them, two lines for each.
    function listed(folder: string, files: var): string {
        return files.map(file => `${folder}/${file.path}\n${file.text}\n`).join("");
    }

    function tell() {
        // One at a time, or the end of one would take away the themes of the next.
        if (setter.running)
            setter.again = true;
        else
            setter.running = true;
    }

    onChoicesChanged: Qt.callLater(tell)
    Component.onCompleted: {
        tell();
        browsers.tell();
    }

    GeneratedFile {
        name: "kitty/kitty.conf"
        text: Kitty.config(look.values, look.colours,
            (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/kitty/kitty.conf")
    }

    // At each start too, for profiles that are new.
    readonly property bool browserTitle: values.browserTitle
    // Later, when the command has it too.
    onBrowserTitleChanged: Qt.callLater(browsers.tell)

    Process {
        id: browsers
        property bool again: false
        function tell() {
            again = running;
            running = true;
        }
        command: ["/usr/bin/python3", "-I", Qt.resolvedUrl("browsers.py").toString().replace("file://", ""),
            look.browserTitle ? "desktop" : "own"]
        onExited: {
            if (again)
                Qt.callLater(tell);
        }
    }

    // Writes the themes, unless they are there, sets the choices, then takes away the
    // themes of earlier looks. index.theme comes last: with it a theme is complete.
    Process {
        id: setter
        property bool again: false
        command: ["sh", "-c", `gtk=$1 icons=$2 index=$3 state=$5
            mkdir -p "$4" "$state" && cd "$4" || exit
            shift 5
            while IFS= read -r path && IFS= read -r text && [ -n "$path" ]; do
                theme=\${path#*/} theme=\${path%%/*}/\${theme%%/*}
                [ -f "$theme/index.theme" ] && continue
                mkdir -p "\${path%/*}"
                printf '%s\\n' "$text" > "$path"
            done
            printf '[Desktop Entry]\\nType=X-GNOME-Metatheme\\nName=MGEM\\n' > "themes/$gtk/index.theme"
            printf '%s' "$index" > "icons/$icons/index.theme"
            while [ $# -gt 0 ]; do
                if [ -n "$3" ]; then
                    if [ "$2" = document-font-name ]; then
                        # A session begun by an mgem-session that did not save this key: save it before it is set.
                        if [ -e "$state/interface.before" ] && [ ! -e "$state/$2.chosen" ] &&
                            ! grep -q "^$2 " "$state/interface.before"; then
                            echo "$2 $(gsettings get "org.gnome.desktop.$1" "$2")" >> "$state/interface.before"
                        fi
                        : > "$state/$2.chosen"
                    fi
                    gsettings set "org.gnome.desktop.$1" "$2" "$3" || echo "cannot set $2" >&2
                elif [ -e "$state/$2.chosen" ]; then
                    before=$(sed -n "s/^$2 //p" "$state/interface.before")
                    gsettings reset "org.gnome.desktop.$1" "$2"
                    [ -z "$before" ] || [ "$(gsettings get "org.gnome.desktop.$1" "$2")" = "$before" ] ||
                        gsettings set "org.gnome.desktop.$1" "$2" "$before"
                    rm "$state/$2.chosen"
                fi
                shift 3
            done
            hex='[0-9a-f][0-9a-f][0-9a-f][0-9a-f]'
            for old in themes/MGEM-$hex$hex icons/MGEM-$hex$hex; do
                case "$old" in "themes/$gtk" | "icons/$icons") ;; *) rm -rf "$old" ;; esac
            done`, "sh", look.gtkName, look.iconName, Icons.index(look.colours), look.data, look.state,
            ...look.choices]
        stdinEnabled: true
        // An empty path ends the list.
        onStarted: write(look.listed("themes/" + look.gtkName, look.gtk)
            + look.listed("icons/" + look.iconName, look.icons) + "\n\n")
        onExited: {
            if (again) {
                again = false;
                Qt.callLater(look.tell);
            }
        }
    }
}
