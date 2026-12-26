// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Settings
import "Kitty.js" as Kitty

/*!
    Passes the look on to other programs.

    Whether to be light or dark they ask from the desktop's colour scheme, through
    the portal or directly. GNOME keeps its own choice in the same place, so
    bin/mgem-session puts that back when the session ends.

    The terminal, kitty, is given a config folder of MGEM's for the session, by
    hyprland/mgem.lua. A person's own kitty.conf is read from there and not changed. Open terminals see by
    themselves that the file is new.
*/
Scope {
    id: look

    /*! The settings and the theme, from Settings. */
    required property var values
    required property var colours

    readonly property bool dark: values.dark

    onDarkChanged: Qt.callLater(tell)
    Component.onCompleted: tell()

    function tell() {
        // A running one is started again when it is done.
        if (setter.running)
            setter.again = true;
        else
            setter.running = true;
    }

    GeneratedFile {
        name: "kitty/kitty.conf"
        text: Kitty.config(look.values, look.colours,
            (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/kitty/kitty.conf")
    }

    Process {
        id: setter
        property bool again: false
        command: ["gsettings", "set", "org.gnome.desktop.interface", "color-scheme",
            look.dark ? "prefer-dark" : "prefer-light"]
        onExited: code => {
            if (code !== 0)
                console.warn("Programs cannot be told whether to be light or dark.");
            if (again) {
                again = false;
                Qt.callLater(look.tell);
            }
        }
    }
}
