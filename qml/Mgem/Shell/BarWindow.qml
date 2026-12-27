// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Hyprland
import Mgem.Settings
import Mgem.Toolkit

/*! The menu bar on a screen, with its menus. MenuBars closes them for a click elsewhere. */
PanelWindow {
    id: win

    required property Settings settings
    required property Modes modes
    required property Status status
    required property Layouts layouts
    /*! The keys of the shortcuts, as Shortcuts has them \c spoken. */
    required property var keysOf
    /*! What the desktop is doing with files, or empty. */
    property string doing
    /*! Whether the computer is kept awake. */
    property bool awake: false

    /*! "About MGEM" was chosen. */
    signal aboutRequested
    /*! "Start a program" was chosen. */
    signal launcherRequested
    /*! "Lock screen" was chosen. */
    signal lockRequested
    /*! "Log out" was chosen. */
    signal logoutRequested
    /*! The text of \l doing was clicked. */
    signal doingClicked
    /*! The computer is to be kept awake, or no longer. */
    signal awakeRequested(on: bool)

    readonly property bool menuOpen: bar.open >= 0
    readonly property var popups: [deskMenu, fileMenu, viewMenu]
    readonly property string mode: modes.of(workspaces.active)
    readonly property string titleSetting: ModeRules.titleSetting(mode)
    readonly property PixelGrid pixels: PixelGrid { ratio: win.devicePixelRatio }

    function start(program: string) {
        Quickshell.execDetached([program]);
    }

    function openMenu(index: int, item: Item) {
        const again = popups[index].visible;
        closeMenus();
        if (!again)
            popups[index].openUnder(item);
    }

    function closeMenus() {
        for (const popup of popups)
            popup.close();
    }

    anchors { top: true; left: true; right: true }
    implicitHeight: bar.implicitHeight
    color: "transparent"
    WlrLayershell.namespace: "mgem-bar"
    WlrLayershell.keyboardFocus: menuOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Workspaces { id: workspaces; screen: win.screen }

    MenuBar {
        id: bar
        anchors.fill: parent
        focus: true
        Keys.forwardTo: open >= 0 ? [win.popups[open].keyTarget] : []
        pixels: win.pixels
        menus: [qsTr("Desk"), qsTr("File"), qsTr("View")]
        open: win.popups.findIndex(popup => popup.visible)
        workspaces: workspaces.list
        cells: [
            { id: "doing", text: win.doing },
            { id: "mode", text: win.modeName(win.mode)
                + (ModeRules.isClean(win.mode, win.settings.values) ? qsTr(", clean") : "") },
            { id: "awake", text: win.awake ? qsTr("Awake") : "" },
            { id: "layout", text: win.layouts.text },
            { id: "volume", text: win.status.volume },
            { id: "battery", text: win.status.battery },
            { id: "clock", text: win.status.clock }
        ]
        extras: Item {
            width: applets.width
            height: bar.implicitHeight

            Applets {
                id: applets
                barWindow: win
                colours: win.settings.colours
                barHeight: bar.implicitHeight
            }
            // Over the applets, and leaves the clicks to them.
            Item {
                anchors.fill: parent
                PointHandler { acceptedButtons: Qt.AllButtons; onActiveChanged: if (active) win.closeMenus() }
            }
        }
        onMenuRequested: (index, item) => win.openMenu(index, item)
        onWorkspaceRequested: name => workspaces.go(name)
        onCellClicked: id => {
            if (id === "volume")
                win.status.toggleMute();
            else if (id === "layout")
                win.layouts.next();
            else if (id === "awake")
                win.awakeRequested(false);
            else if (id === "doing")
                win.doingClicked();
        }
        onCellTurned: (id, steps) => { if (id === "volume") win.status.changeVolume(steps); }
    }

    function modeName(mode: string): string {
        return { desktop: qsTr("Desktop"), strip: qsTr("Strip"), grid: qsTr("Grid") }[mode];
    }

    component BarMenu: MenuPopup {
        id: menu
        required property int place
        grabs: false
        onSideRequested: by => {
            const next = (place + by + win.popups.length) % win.popups.length;
            win.openMenu(next, bar.titleAt(next));
        }
    }

    component ToolItem: MenuItem {
        required property string program
        present: win.status.tools.some(tool => tool.program === program)
        onTriggered: win.start(program)
    }

    BarMenu {
        id: deskMenu
        place: 0

        MenuItem { text: qsTr("About MGEM..."); onTriggered: win.aboutRequested() }
        MenuItem { line: true }
        MenuItem { text: qsTr("Control Panel..."); keys: win.keysOf.control; onTriggered: win.start("mgem-control") }
        ToolItem { text: qsTr("Network..."); program: "mgem-network" }
        ToolItem { text: qsTr("Bluetooth..."); program: "mgem-bluetooth" }
        ToolItem { text: qsTr("Drives..."); program: "mgem-drives" }
        ToolItem { text: qsTr("Remote desktop..."); program: "gliff" }
        ToolItem { text: qsTr("Firewall..."); program: "mgem-firewall" }
        ToolItem { text: qsTr("SSH..."); program: "mgem-ssh" }
        ToolItem { text: qsTr("Users..."); program: "mgem-users" }
        ToolItem { text: qsTr("Shortcuts..."); program: "mgem-shortcuts" }
        MenuItem { line: true }
        MenuItem { text: qsTr("Stay awake"); checked: win.awake; onTriggered: win.awakeRequested(!checked) }
        MenuItem { text: qsTr("Lock screen"); keys: win.keysOf.lock; onTriggered: win.lockRequested() }
        MenuItem { text: qsTr("Log out..."); onTriggered: win.logoutRequested() }
    }

    BarMenu {
        id: fileMenu
        place: 1

        MenuItem { text: qsTr("Start a program..."); keys: win.keysOf.launch; onTriggered: win.launcherRequested() }
        MenuItem { text: qsTr("Programs"); keys: win.keysOf.programs; onTriggered: win.start("mgem-programs") }
        MenuItem { line: true }
        MenuItem { text: qsTr("New file window"); keys: win.keysOf.files; onTriggered: win.start("mgem-files") }
        MenuItem { text: qsTr("New terminal"); keys: win.keysOf.terminal; onTriggered: win.start("kitty") }
        MenuItem { line: true }
        MenuItem {
            text: qsTr("Close window")
            keys: win.keysOf.close
            enabled: workspaces.hasWindow
            onTriggered: workspaces.closeWindow()
        }
    }

    BarMenu {
        id: viewMenu
        place: 2

        component ModeItem: MenuItem {
            required property string mode
            text: win.modeName(mode)
            checked: win.mode === mode
            onTriggered: win.modes.set(mode, workspaces.active)
        }

        component FileViewItem: MenuItem {
            required property string fileView
            checked: win.settings.values.fileView === fileView
            onTriggered: win.settings.save({ fileView: fileView })
        }

        MenuItem { heading: true; text: qsTr("Workspace mode") }
        ModeItem { mode: "desktop" }
        ModeItem { mode: "strip" }
        ModeItem { mode: "grid" }
        MenuItem { line: true }
        MenuItem {
            text: qsTr("Title bars")
            keys: win.keysOf.titles
            enabled: win.titleSetting !== ""
            checked: !ModeRules.isClean(win.mode, win.settings.values)
            onTriggered: win.settings.save({ [win.titleSetting]: !checked })
        }
        MenuItem { line: true }
        MenuItem { heading: true; text: qsTr("Show files as") }
        FileViewItem { text: qsTr("Icons"); fileView: "icons" }
        FileViewItem { text: qsTr("List"); fileView: "list" }
        FileViewItem { text: qsTr("Detailed list"); fileView: "details" }
        MenuItem { line: true }
        MenuItem {
            text: qsTr("Dark mode")
            checked: win.settings.values.dark
            onTriggered: win.settings.save({ dark: !checked })
        }
    }
}
