// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Settings
import "StripRules.js" as Rules

/*! Puts the saved layouts to use on workspaces, and reads the widths that windows have in a strip. */
Scope {
    id: strip

    required property Settings settings
    required property Modes modes

    /*! What \l read was asked for: the \a widths on a \a workspace as a layout has them, or null for no windows. */
    signal told(workspace: string, widths: var)

    /*!
        Has a workspace use the layout with this name, or none with an empty one. One that is in use already gives the
        windows its widths again. Returns why it cannot, or an empty text.
    */
    function use(name: string, workspace: string): string {
        if ((StripLayouts.usedOn(settings.values, workspace)?.name ?? "") === name) {
            modes.share(workspace);
            return "";
        }
        return settings.save(values => StripLayouts.using(values, workspace, name));
    }

    /*! Reads the widths of the windows that are seen in the strip on a workspace. They are \l told. */
    function read(workspace: string) {
        reader.workspace = workspace;
        reader.running = true;
    }

    Process {
        id: reader
        property string workspace
        command: ["sh", "-c", "printf '['; hyprctl -j monitors; printf ','; hyprctl -j clients; printf ']'"]
        stdout: StdioCollector {
            onStreamFinished: strip.told(reader.workspace, strip.modes.of(reader.workspace) === "strip"
                ? Rules.onScreen(text, reader.workspace) : null)
        }
    }
}
