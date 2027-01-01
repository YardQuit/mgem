// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Settings
import "Config.js" as Config
import "StripRules.js" as Rules

/*! Puts the saved layouts to use on workspaces, and reads how windows stand in a strip. */
Scope {
    id: strip

    required property Settings settings
    required property Modes modes

    /*!
        What \l read was asked for: the \a layout that the windows on a \a workspace stand in, without a name and
        programs, or null for no windows, and the \a classes of the windows in it, with those of a stack in the form
        that StripLayouts has for its programs.
    */
    signal told(workspace: string, layout: var, classes: var)
    /*!
        What \l ready was asked for: "true" if the \a workspace is free, so that the programs are to be started, "false"
        if not, and anything else where Hyprland did not say.
    */
    signal readied(workspace: string, free: string)

    /*! Returns why windows cannot stand as in a \a layout, or an empty text. Without one it is about the widths. */
    function lacking(layout: var): string {
        return !modes.can("widths")
            ? qsTr("mgem-frame is missing or older than MGEM, so windows do not get the widths of a layout.")
            : layout && StripLayouts.heightsOf(layout).length > 0 && !modes.can("rows")
            ? qsTr("mgem-frame is still the old one until the next login, so no windows stand above each other.") : "";
    }

    /*!
        Has a workspace use the layout with this name, or none with an empty one. One that is in use already gives the
        windows its widths again. Returns why it cannot, or an empty text. Without mgem-frame the workspace has the
        layout all the same, and what is returned says that its windows do not get the widths.
    */
    function use(name: string, workspace: string): string {
        let problem = "";
        if ((StripLayouts.usedOn(settings.values, workspace)?.name ?? "") === name)
            modes.share(workspace);
        else
            problem = settings.save(values => StripLayouts.using(values, workspace, name));
        return problem || (name === "" ? "" : lacking(StripLayouts.named(settings.values, name)));
    }

    /*!
        Reads how the windows stand that are seen in the strip on a workspace, without that of this program. It is
        \l told.
    */
    function read(workspace: string) {
        reader.workspace = workspace;
        reader.running = true;
    }

    /*!
        Readies a workspace for the programs of a layout, if it has no windows: it becomes a strip that keeps the place
        of each for 60 seconds. \a programs has one entry for each window, null for none, with the \c key that the
        program is given as MGEM_PLACE and the \c classes that its windows can have. For a stack there are its
        \c programs, each such an entry, and the number of the one in \c front. The answer is \l readied.
    */
    function ready(workspace: string, layout: var, programs: var) {
        asking.workspace = workspace;
        asking.command = ["timeout", "3", "hyprctl", "repl", Config.filled(workspace, layout, programs)];
        asking.running = true;
    }

    Process {
        id: asking
        property string workspace
        stdout: StdioCollector { id: answer }
        onExited: strip.readied(workspace, answer.text.trim())
    }

    Process {
        id: reader
        property string workspace
        command: ["sh", "-c", "printf '['; hyprctl -j monitors; printf ','; hyprctl -j clients; printf ']'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const seen = strip.modes.of(reader.workspace) === "strip"
                    ? Rules.seen(text, reader.workspace, Quickshell.processId) : null;
                strip.told(reader.workspace, seen?.layout ?? null, seen?.classes ?? []);
            }
        }
    }
}
