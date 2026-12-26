// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Files
import Mgem.Toolkit

/*! The desktop below all windows, with its icons. It is on the first screen. */
PanelWindow {
    id: win

    /*! Something was not opened. \a reason is a sentence. */
    signal refused(reason: string)

    screen: Quickshell.screens[0] ?? null
    anchors { top: true; bottom: true; left: true; right: true }
    // Beside the menu bar, not under it.
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "mgem-desktop"
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    DesktopIcons {
        anchors.fill: parent
        focus: true
        pixels: PixelGrid { ratio: win.devicePixelRatio }
        onFolderOpened: uri => Quickshell.execDetached(["mgem-files", uri])
        onRefused: reason => win.refused(reason)
    }
}
