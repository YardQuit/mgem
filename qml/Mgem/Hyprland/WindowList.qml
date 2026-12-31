// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "WindowRules.js" as Rules

/*!
    The windows that are open on all workspaces, going to one, and hiding. hyprland/switching.lua and hiding.lua do the
    last two.
*/
Scope {
    id: list

    // Hyprland counts the menus of X11 programs too, but tells of them only in its own way and not in Wayland's.
    readonly property var open: Hyprland.toplevels.values.filter(window => window.wayland !== null)
    /*! How many there are. */
    readonly property int count: open.length
    /*! How many of them are hidden. */
    readonly property int hidden: open.filter(window => window.workspace?.name === Rules.HIDDEN).length
    /*! Whether there is a window that \l hide would hide. */
    readonly property bool canHide: open.includes(Hyprland.activeToplevel)
        && Hyprland.activeToplevel.workspace?.name !== Rules.HIDDEN

    /*!
        The answer to \l look: the windows as they are now, the last used first. Each has an \c address, a \c name to
        show, which is empty where neither the window nor its program has one, the name of its \c workspace, and
        whether it is \c used now.
    */
    signal told(windows: var)

    /*!
        Someone steps through the \a windows, in the form that \l told has them, and is at the one with the position
        \a at. It comes again with each step, until \l stepped. Only a list that \l followsSteps says so.
    */
    signal steps(windows: var, at: int)
    /*! The key is let go, and Hyprland goes to the window. */
    signal stepped
    property bool followsSteps: false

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

    /*! Hides the window in use. It comes back with \l go. */
    function hide() {
        Hyprland.dispatch("function() mgem.hiding.hide() end");
    }

    /*! Has all hidden windows come back to where they were. */
    function showHidden() {
        Hyprland.dispatch("function() mgem.hiding.bring_back_all() end");
    }

    /*! Returns what to call a \a workspace, whose name Hyprland has given. */
    function nameOf(workspace: string): string {
        // One of a person's own that is shown over the others has "special:" before its name.
        return workspace === Rules.HIDDEN ? qsTr("Hidden") : workspace.replace(/^special:/, "");
    }

    // Returns all windows as they are now, by the order that Hyprland has told of.
    function described(order: string): var {
        return Rules.ordered(open.map(window => ({
            address: window.address,
            name: Rules.nameOf(window.title, window.wayland.appId),
            workspace: window.workspace?.name ?? "",
            used: window === Hyprland.activeToplevel
        })), order);
    }

    Connections {
        target: Hyprland
        enabled: list.asked || list.followsSteps
        function onRawEvent(event: HyprlandEvent) {
            // One that is read again has forgotten that someone steps.
            if (event.name === "configreloaded")
                list.stepped();
            if (event.name !== "custom")
                return;
            const [name, ...words] = event.data.split(" ");
            if (name === "mgem-order" && list.asked) {
                list.asked = false;
                list.told(list.described(words.join(" ")));
            } else if (name === "mgem-step" && list.followsSteps) {
                const at = words.shift(), windows = list.described(words.join(" "));
                list.steps(windows.filter(window => words.includes(window.address)),
                    windows.findIndex(window => window.address === at));
            } else if (name === "mgem-stepped") {
                list.stepped();
            }
        }
    }
}
