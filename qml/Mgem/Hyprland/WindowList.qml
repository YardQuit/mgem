// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "WindowRules.js" as Rules

/*! The windows that are open on all workspaces, and going to one. hyprland/switching.lua does the latter. */
Scope {
    id: list

    // Hyprland counts the menus of X11 programs too, but tells of them only in its own way and not in Wayland's.
    readonly property var open: Hyprland.toplevels.values.filter(window => window.wayland !== null)
    /*! How many there are. */
    readonly property int count: open.length

    /*!
        The answer to \l look: the windows as they are now, the last used first. Each has an \c address, a \c name to
        show, which is empty where neither the window nor its program has one, the name of its \c workspace, and
        whether it is \c used now.
    */
    signal told(windows: var)

    property bool asked: false

    /*! Asks which windows there are, for \l told. What changes later is not followed. */
    function look() {
        asked = true;
        Hyprland.dispatch("function() mgem.switching.tell() end");
    }

    /*! Whether the window with this \a address is still open. */
    function has(address: string): bool {
        return open.some(window => window.address === address);
    }

    /*! Shows a window, wherever it is, and gives it the keyboard. */
    function go(address: string) {
        if (Rules.isAddress(address))
            Hyprland.dispatch(`function() mgem.switching.go("0x${address}") end`);
    }

    function tell(order: string) {
        told(Rules.ordered(open.map(window => ({
            address: window.address,
            name: Rules.nameOf(window.title, window.wayland.appId),
            workspace: window.workspace?.name ?? "",
            used: window === Hyprland.activeToplevel
        })), order));
    }

    Connections {
        target: Hyprland
        enabled: list.asked
        function onRawEvent(event: HyprlandEvent) {
            const order = event.name === "custom" ? /^mgem-order (.*)$/.exec(event.data) : null;
            if (order) {
                list.asked = false;
                list.tell(order[1]);
            }
        }
    }
}
