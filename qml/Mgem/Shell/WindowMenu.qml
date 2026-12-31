// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Hyprland
import Mgem.Toolkit

/*! The list of the open windows by their workspaces, hanging from its sign in the menu bar. */
MenuPopup {
    id: popup

    /*! The windows, and what can be asked of them. */
    required property WindowList windows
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

    // The heading of a workspace. One of a person's own that is shown over the others has "special:" before its name.
    function titleOf(workspace: string): string {
        return /^\d+$/.test(workspace) ? qsTr("Workspace %1").arg(workspace) : workspace.replace(/^special:/, "");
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

    readonly property MenuItem none: MenuItem {
        text: qsTr("No window is open")
        enabled: false
    }

    readonly property Instantiator rows: Instantiator {
        model: popup.lines.length

        function collect() {
            const found = Array.from({ length: count }, (_, place) => objectAt(place)).filter(item => item);
            popup.items = found.length > 0 ? found : [popup.none];
        }
        Component.onCompleted: collect()
        onObjectAdded: collect()
        onObjectRemoved: Qt.callLater(collect)

        delegate: MenuItem {
            required property int index
            readonly property var told: popup.lines[index] ?? null
            text: told?.heading ?? (told?.name || qsTr("Window without a name"))
            heading: told?.heading !== undefined
            checked: told?.used ?? false
            enabled: heading || popup.windows.has(told?.address ?? "")
            onTriggered: popup.windows.go(told.address)
        }
    }
}
