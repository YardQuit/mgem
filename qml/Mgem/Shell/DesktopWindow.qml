// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Drives
import Mgem.Files
import Mgem.Toolkit

/*! The desktop below all windows, with its icons. It is on the first screen. */
PanelWindow {
    id: win

    /*! Something is to be said, under \a title. */
    signal told(title: string, text: string)

    function show(uri: string) {
        Quickshell.execDetached(["mgem-files", uri]);
    }

    screen: Quickshell.screens[0] ?? null
    anchors { top: true; bottom: true; left: true; right: true }
    // Beside the menu bar, not under it.
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "mgem-desktop"
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    Drives {
        id: disks
        onOpened: uri => win.show(uri)
        onTold: (title, text) => win.told(title, text)
    }

    DesktopIcons {
        anchors.fill: parent
        focus: true
        pixels: PixelGrid { ratio: win.devicePixelRatio }
        drives: disks.items
        releaseName: selected?.drive ? DriveRules.releaseName(selected.drive) : ""
        onFolderOpened: uri => win.show(uri)
        onRefused: reason => win.told(qsTr("Not opened"), reason)
        onDriveOpened: item => disks.open(item)
        onDriveReleased: item => disks.release(item)
        onRefreshed: disks.refresh()
    }
}
