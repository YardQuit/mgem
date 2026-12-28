// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Drives
import Mgem.Files
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Settings
import Mgem.Toolkit

/*! The desktop of one screen, below all windows: the wallpaper, and on the main screen the icons. */
PanelWindow {
    id: win

    required property Settings settings
    /*! Whether this is the main screen. */
    required property bool main

    /*!
        The desktop was clicked and has not lost the keyboard since. Without a click it takes
        the keyboard only where there is no window: Hyprland gives it to whatever wants it under
        the pointer, and so would take it from the window in use.
    */
    property bool clicked: false
    // "On demand" waits for the pointer to move, so a click asks for the keyboard outright.
    // Not with the right button: that would take it from the menu that opens. And only when
    // the button is let go, since Hyprland tells of no movement after the change.
    property bool asking: false

    /*! What the desktop is doing with files and takes more than a moment, or empty. */
    readonly property string doing: icons.item?.doing ?? ""
    /*! Whether that is copying, which \l stopCopying ends. */
    readonly property bool copying: icons.item?.copying ?? false

    /*! Whether something is being done with files or drives, which ends if the icons go. */
    readonly property bool working: icons.item?.working ?? false

    /*! Stops copying, and takes away what was copied in part. */
    function stopCopying() {
        icons.item?.stopCopying();
    }

    /*! The drives with an icon, as Drives has them. */
    readonly property var drives: icons.item?.drives ?? []

    /*! Lets drives go, some of \l drives, so that they can be taken out. */
    function eject(some: var) {
        icons.item?.eject(some);
    }

    /*! Something is to be said, under \a title. It takes the place of what was said \a about the same thing before. */
    signal told(title: string, text: string, about: string)

    function show(uri: string) {
        Quickshell.execDetached(["mgem-files", uri]);
    }

    anchors { top: true; bottom: true; left: true; right: true }
    // Beside the menu bar, not under it.
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "mgem-desktop"
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: !main ? WlrKeyboardFocus.None
        : asking ? WlrKeyboardFocus.Exclusive
        : clicked || !workspaces.hasWindow ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Workspaces {
        id: workspaces
        screen: win.screen
    }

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
            if (win.main && path !== known)
                win.told(qsTr("Wallpaper"), qsTr("This picture cannot be shown. It may be damaged or too large."),
                    "wallpaper");
        }
    }

    Loader {
        id: icons
        anchors.fill: parent
        active: win.main
        focus: true
        sourceComponent: FocusScope {
            id: contents

            readonly property alias drives: disks.items
            function eject(some: var) {
                disks.eject(some);
            }

            readonly property alias doing: files.doing
            readonly property alias copying: files.copying
            readonly property bool working: files.busy || disks.working
            function stopCopying() {
                files.stopCopying();
            }

            readonly property bool active: Window.active
            onActiveChanged: {
                workspaces.setDesktopUsed(active);
                win.asking = false;
                if (!active)
                    win.clicked = false;
            }

            // Over the icons, and leaves the clicks to them.
            Item {
                anchors.fill: parent
                z: 1

                PointHandler {
                    acceptedButtons: Qt.AllButtons
                    property bool left: false
                    onActiveChanged: {
                        if (active) {
                            win.clicked = true;
                            left = point.pressedButtons === Qt.LeftButton;
                        } else {
                            win.asking = left && !contents.active;
                        }
                    }
                }
            }

            Drives {
                id: disks
                onOpened: uri => win.show(uri)
                onTold: (title, text, about) => win.told(title, text, about)
            }

            OpenWith {
                id: openWith
                onRefused: reason => win.told(qsTr("Not opened"), reason, "file")
            }

            DesktopIcons {
                id: files
                anchors.fill: parent
                focus: true
                pixels: PixelGrid { ratio: win.devicePixelRatio }
                drives: disks.items
                oneClick: win.settings.values.oneClick
                ejectName: selected?.drive ? DriveRules.ejectName(selected.drive) : ""
                onFolderOpened: uri => win.show(uri)
                onProgramsOpened: Quickshell.execDetached(["mgem-programs"])
                onRefused: reason => win.told(qsTr("Not opened"), reason, "file")
                onProgramWanted: (uris, failed) => openWith.ask(uris, failed)
                onDriveOpened: item => disks.open(item)
                onDroppedOnDrive: (uris, item, copy) => disks.use(item, qsTr("Not copied"),
                    (folder, now, over) => files.bring(uris, folder, now, copy, over))
                onDriveEjected: item => disks.eject([item])
                onRefreshed: disks.refresh()
            }
        }
    }
}
