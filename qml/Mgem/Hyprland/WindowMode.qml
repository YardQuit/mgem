// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Mgem.Toolkit
import "Modes.js" as Rules

/*!
    How the window of this program is to look in the mode of the workspace it is on.
    For a program with one window, besides its dialogs.
*/
Scope {
    id: windowMode

    /*! The settings, as Look.settings returns them. */
    required property var values
    /*! The size that the window has by itself. It gets it on a desktop when it was opened where windows are laid out. */
    property size usual

    /*! "desktop", "strip" or "grid". */
    readonly property string mode: modes.of(own?.workspace?.name ?? modes.workspace)
    /*! Whether the window is in a stack. mgem-frame draws the title and the frame that its windows share. */
    readonly property bool stacked: (own?.lastIpcObject?.grouped ?? []).length > 0
    /*! Whether it floats where others are laid out. It then has the frame of a desktop. */
    readonly property bool floated: Rules.isFloated(own?.lastIpcObject)
    /*! How much of the frame is shown, a value of Frame.Form. */
    readonly property int form: stacked || !floated && Rules.isClean(mode, values) ? Frame.Clean
        : floated ? Frame.Full : ({ desktop: Frame.Full, strip: Frame.Slim, grid: Frame.Thin })[mode]
    /*! Radius of the corners. */
    readonly property real corner: Rules.corner(mode, values)

    // Until the window is open, it is taken to open on the workspace in use.
    readonly property var own: {
        if (!modes.running)
            return null;
        const ours = Hyprland.toplevels.values.filter(window => window.lastIpcObject?.pid === Quickshell.processId);
        // hyprland/modes.lua gives the tag to dialogs. A rule of a person's own can give it to any window.
        return ours.find(window => !(window.lastIpcObject.tags ?? []).some(tag => /^mgem-small\*?$/.test(tag))) ?? ours[0] ?? null;
    }

    readonly property string kept: own && usual.width > 0
        ? `"address:0x${own.address}", ${Math.round(usual.width)}, ${Math.round(usual.height)}` : ""
    onKeptChanged: if (kept !== "") Hyprland.dispatch(`function() mgem.keep_size(${kept}) end`)

    Modes { id: modes }

    Connections {
        target: modes.running ? Hyprland : null
        function onRawEvent(event) {
            // A window's process is told only when asked for, and so is its stack. hyprland/stacks.lua tells
            // when to ask, and the others are Hyprland's own, for keys of a person's own.
            if (event.name === "openwindow" && !windowMode.own)
                again.left = 10;
            if (event.name === "openwindow" && !windowMode.own || event.name === "custom" && event.data === "mgem-stacks"
                    || ["togglegroup", "moveintogroup", "moveoutofgroup"].includes(event.name))
                Hyprland.refreshToplevels();
        }
    }

    // Quickshell does not ask while an answer is on its way, which can be from before the window opened.
    Timer {
        id: again
        property int left: 0
        interval: 100
        repeat: true
        running: left > 0 && !windowMode.own
        onTriggered: {
            left--;
            Hyprland.refreshToplevels();
        }
    }
}
