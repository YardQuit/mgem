// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Hyprland
import Mgem.Toolkit

/*! Hiding windows, and the list of the open ones by their workspaces, hanging from its sign in the menu bar. */
MenuPopup {
    id: popup

    /*! The windows, and what can be asked of them. */
    required property WindowList windows
    /*! The keys of each shortcut by its name, to be shown. */
    required property var keysOf
    /*! Whether something else needs the keyboard alone. It does not open then. */
    property bool quiet: false

    // What it hangs from once the windows are known, or null.
    property Item under: null
    // The lines, as the windows were when it was opened: another one must not come under the pointer.
    property var lines: []

    /*! Opens it under \a item, as soon as Hyprland has told which windows there are. */
    function openMenu(item: Item) {
        under = item;
        windows.look();
    }

    function titleOf(workspace: string): string {
        return /^\d+$/.test(workspace) ? qsTr("Workspace %1").arg(workspace) : windows.nameOf(workspace);
    }

    readonly property Connections answers: Connections {
        target: popup.windows
        function onTold(windows) {
            const item = popup.under;
            popup.under = null;
            if (!item || popup.quiet)
                return;
            popup.lines = [].concat(...WindowRules.byWorkspace(windows)
                .map(group => [{ heading: popup.titleOf(group.workspace) }].concat(group.windows)));
            popup.openUnder(item);
        }
    }

    grabs: false
    fontFamily: Theme.barFontFamily
    fontSize: Theme.barFontSize

    readonly property list<MenuItem> first: [
        MenuItem {
            text: qsTr("Hide this window")
            keys: popup.keysOf.window_hide
            enabled: popup.windows.canHide
            onTriggered: popup.windows.hide()
        },
        MenuItem {
            text: qsTr("Show all hidden")
            keys: popup.keysOf.window_show_hidden
            enabled: popup.windows.hidden > 0
            onTriggered: popup.windows.showHidden()
        },
        MenuItem { line: true }
    ]
    readonly property MenuItem none: MenuItem {
        text: qsTr("No window is open")
        enabled: false
    }

    readonly property WindowLines rows: WindowLines {
        windows: popup.windows
        lines: popup.lines
    }
    items: [...first, ...(rows.items.length > 0 ? rows.items : [none])]
}
