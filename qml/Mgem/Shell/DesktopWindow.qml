// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Drives
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit

/*! The desktop of one screen, below all windows: the wallpaper, and on the first screen the icons. */
PanelWindow {
    id: win

    required property Settings settings
    readonly property bool first: screen === Quickshell.screens[0]

    /*! Something is to be said, under \a title. */
    signal told(title: string, text: string)

    function show(uri: string) {
        Quickshell.execDetached(["mgem-files", uri]);
    }

    anchors { top: true; bottom: true; left: true; right: true }
    // Beside the menu bar, not under it.
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "mgem-desktop"
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: first ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Wallpaper {
        // The picture that was there at login. If it is gone, that is no news each time.
        property string known
        anchors.fill: parent
        path: win.settings.values.wallpaper
        toned: win.settings.values.wallpaperToned
        colours: win.settings.colours
        ratio: win.devicePixelRatio
        Component.onCompleted: known = path
        onFailed: {
            console.warn("The wallpaper cannot be read: " + path);
            if (win.first && path !== known)
                win.told(qsTr("Wallpaper"), qsTr("This picture cannot be shown. It may be damaged or too large."));
        }
    }

    Loader {
        anchors.fill: parent
        active: win.first
        focus: true
        sourceComponent: FocusScope {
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
    }
}
