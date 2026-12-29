// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Drives
import Mgem.Hyprland
import Mgem.Menus
import Mgem.Settings
import Mgem.Toolkit

/*! The menu bar on a screen, with its menus. MenuBars closes them for a click elsewhere. */
PanelWindow {
    id: win

    required property Settings settings
    required property Modes modes
    required property Status status
    required property Layouts layouts
    /*! The menus of the programs. */
    required property MenuListener programs
    /*! The keys of the shortcuts, as Shortcuts has them \c spoken. */
    required property var keysOf
    /*! The drives, as Drives has them. */
    property var drives: []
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
    /*! Drives, some of \l drives, are to be let go. */
    signal ejectRequested(drives: var)
    /*! The menus are to be closed, those of the other screens' bars too. */
    signal closeRequested

    readonly property bool menuOpen: bar.open >= 0 || volumePopup.visible
    /*! Whether the pointer is in the bar. */
    readonly property alias hovered: pointer.hovered
    readonly property var program: programs.program
    // One without menus leaves the desktop's File and View. One with a View only adds to the desktop's.
    readonly property bool programHasMenus: (program?.menus.length ?? 0) > 0
    readonly property bool programHasFile: program?.menus.some(menu => menu.role !== "view") ?? false
    readonly property bool programHasView: program?.menus.some(menu => menu.role === "view") ?? false
    readonly property var popups: [deskMenu].concat(programHasFile ? [] : [fileMenu],
        programHasMenus ? programPopups : [], programHasView ? [] : [viewMenu])
    property var programPopups: []
    // As a text, it changes only when the names do. The open menu hangs from one of them.
    readonly property string titles: JSON.stringify([qsTr("Desk")].concat(programHasFile ? [] : [qsTr("File")],
        programHasMenus ? program.menus.map(menu => menu.title) : [], programHasView ? [] : [qsTr("View")]))
    readonly property string mode: modes.of(workspaces.active)
    readonly property string titleSetting: ModeRules.titleSetting(mode)
    readonly property PixelGrid pixels: PixelGrid { ratio: win.devicePixelRatio }

    function start(program: string) {
        Quickshell.execDetached([program]);
    }

    function openMenu(index: int, item: Item) {
        const again = popups[index].visible;
        closeRequested();
        if (!again)
            popups[index].openUnder(item);
    }

    function closeMenus() {
        for (const popup of [deskMenu, fileMenu, viewMenu].concat(programPopups))
            popup.close();
        volumePopup.close();
    }

    // A menu that has left the bar must not stay on the screen.
    onPopupsChanged: {
        for (const popup of [fileMenu, viewMenu])
            if (popup && !popups.includes(popup))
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
        HoverHandler { id: pointer }
        anchors.fill: parent
        focus: true
        Keys.forwardTo: open >= 0 ? [win.popups[open].keyTarget]
            : volumePopup.visible ? [volumePopup.keyTarget] : []
        pixels: win.pixels
        menus: JSON.parse(win.titles)
        open: win.popups.findIndex(popup => popup.visible)
        openCell: volumePopup.visible ? "volume" : ""
        workspaces: Look.hides(win.settings.values, "workspaces") ? [] : workspaces.list
        cells: [
            { id: "doing", text: win.doing },
            { id: "awake", text: win.awake ? qsTr("Awake") : "" },
            { id: "vpn", text: win.status.vpn },
            { id: "layout", text: win.layouts.text },
            { id: "volume", icon: win.status.volumeIcon, text: win.status.volume,
                spoken: win.status.volume ? qsTr("Volume %1").arg(win.status.volume) : qsTr("Muted") },
            { id: "battery", text: win.status.battery },
            { id: "clock", text: win.status.clock }
        ].filter(cell => !Look.hides(win.settings.values, cell.id))
        extras: Item {
            width: applets.width
            height: bar.implicitHeight

            Applets {
                id: applets
                barWindow: win
                colours: win.settings.colours
                values: win.settings.values
                barHeight: bar.implicitHeight
            }
            // Over the applets, and leaves the clicks to them.
            Item {
                anchors.fill: parent
                PointHandler { acceptedButtons: Qt.AllButtons; onActiveChanged: if (active) win.closeMenus() }
            }
        }
        onMenuRequested: (index, item) => win.openMenu(index, item)
        onWorkspaceRequested: name => {
            win.closeRequested();
            workspaces.go(name);
        }
        onCellClicked: (id, item) => {
            const again = volumePopup.visible;
            win.closeRequested();
            if (id === "volume" && !again)
                volumePopup.openUnder(item);
            else if (id === "layout")
                win.layouts.next();
            else if (id === "vpn")
                win.start("mgem-vpn");
            else if (id === "awake")
                win.awakeRequested(false);
            else if (id === "doing")
                win.doingClicked();
        }
        onCellRightClicked: id => { if (id === "volume") win.status.toggleMute(); }
        onCellTurned: (id, steps) => { if (id === "volume") win.status.changeVolume(steps); }
    }

    VolumePopup {
        id: volumePopup
        entry: win.status.output ?? null
        onAsked: changes => win.status.changeOutput(changes)
    }

    component BarMenu: MenuPopup {
        id: menu
        readonly property int place: win.popups.indexOf(menu)
        grabs: false
        fontFamily: Theme.barFontFamily
        fontSize: Theme.barFontSize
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

    readonly property list<MenuItem> deskItems: [
        MenuItem {
            text: win.program ? qsTr("About %1...").arg(win.program.name) : qsTr("About MGEM...")
            onTriggered: win.program ? win.programs.about() : win.aboutRequested()
        },
        MenuItem { line: true },
        MenuItem { text: qsTr("Start a program..."); keys: win.keysOf.launch; onTriggered: win.launcherRequested() },
        MenuItem { text: qsTr("Programs"); keys: win.keysOf.programs; onTriggered: win.start("mgem-programs") },
        MenuItem { line: true },
        MenuItem { text: qsTr("Control Panel..."); keys: win.keysOf.control; onTriggered: win.start("mgem-control") },
        ToolItem { text: qsTr("Network..."); program: "mgem-network" },
        ToolItem { text: qsTr("Bluetooth..."); program: "mgem-bluetooth" },
        MenuItem { line: true }
    ]
    readonly property list<MenuItem> sessionItems: [
        MenuItem { text: qsTr("Stay awake"); checked: win.awake; onTriggered: win.awakeRequested(!checked) },
        MenuItem { text: qsTr("Lock screen"); keys: win.keysOf.lock; onTriggered: win.lockRequested() },
        MenuItem { text: qsTr("Reload MGEM"); onTriggered: win.start("mgem-reload") },
        MenuItem { text: qsTr("Log out..."); onTriggered: win.logoutRequested() }
    ]

    // What can be taken out now, and all of it at once when there are several.
    readonly property var ejectable: DriveRules.ejectable(drives)
    property var ejectItems: []
    // The lines move when a drive comes or goes, and another one would be under the pointer.
    readonly property string ejectPaths: ejectable.map(drive => drive.item.drive.path).join(" ")
    onEjectPathsChanged: deskMenu.close()

    Instantiator {
        model: win.ejectable.length

        function collect() {
            win.ejectItems = Array.from({ length: count }, (_, place) => objectAt(place)).filter(item => item);
        }
        onObjectAdded: collect()
        onObjectRemoved: Qt.callLater(collect)

        delegate: MenuItem {
            required property int index
            readonly property var drive: win.ejectable[index] ?? null
            text: qsTr("Eject %1").arg(drive?.name ?? "")
            onTriggered: if (drive) win.ejectRequested([drive.item])
        }
    }

    readonly property MenuItem ejectAll: MenuItem {
        text: qsTr("Eject all")
        present: win.ejectable.length > 1
        onTriggered: win.ejectRequested(win.ejectable.map(drive => drive.item))
    }
    readonly property MenuItem ejectLine: MenuItem { line: true; present: win.ejectable.length > 0 }

    BarMenu {
        id: deskMenu
        items: [].concat(Array.from(win.deskItems), win.ejectItems, win.ejectAll, win.ejectLine,
            Array.from(win.sessionItems))
    }

    BarMenu {
        id: fileMenu

        MenuItem { text: qsTr("New file window"); keys: win.keysOf.files; onTriggered: win.start("mgem-files") }
        MenuItem { text: qsTr("New terminal"); keys: win.keysOf.terminal; onTriggered: Quickshell.execDetached(["mgem", "terminal"]) }
        MenuItem { line: true }
        MenuItem {
            text: qsTr("Close window")
            keys: win.keysOf.close
            enabled: workspaces.hasWindow
            onTriggered: workspaces.closeWindow()
        }
    }

    component ModeItem: MenuItem {
        required property string mode
        text: ({ desktop: qsTr("Desktop"), strip: qsTr("Strip"), grid: qsTr("Grid") })[mode]
        checked: win.mode === mode
        onTriggered: win.modes.set(mode, workspaces.active)
    }

    component FileViewItem: MenuItem {
        required property string fileView
        checked: win.settings.values.fileView === fileView
        onTriggered: win.settings.save({ fileView: fileView })
    }

    component FileOrderItem: MenuItem {
        required property string order
        checked: win.settings.values.fileOrder === order
        onTriggered: win.settings.save({ fileOrder: order })
    }

    readonly property MenuItem line: MenuItem { line: true }
    readonly property list<MenuItem> workspaceItems: [
        MenuItem { heading: true; text: qsTr("Workspace mode") },
        ModeItem { mode: "desktop" },
        ModeItem { mode: "strip" },
        ModeItem { mode: "grid" },
        MenuItem { line: true },
        MenuItem {
            text: qsTr("Title bars")
            keys: win.keysOf.titles
            enabled: win.titleSetting !== ""
            checked: !ModeRules.isClean(win.mode, win.settings.values)
            onTriggered: win.settings.save({ [win.titleSetting]: !checked })
        },
        MenuItem {
            text: qsTr("Same width")
            keys: win.keysOf.share
            enabled: win.mode === "strip"
            onTriggered: win.modes.share()
        },
        MenuItem { line: true }
    ]
    readonly property list<MenuItem> fileItems: [
        MenuItem { heading: true; text: qsTr("Show files as") },
        FileViewItem { text: qsTr("Icons"); fileView: "icons" },
        FileViewItem { text: qsTr("List"); fileView: "list" },
        FileViewItem { text: qsTr("Detailed list"); fileView: "details" },
        MenuItem { line: true },
        MenuItem { heading: true; text: qsTr("Sort files by") },
        FileOrderItem { text: qsTr("Name"); order: "name" },
        FileOrderItem { text: qsTr("Date"); order: "date" },
        FileOrderItem { text: qsTr("Size"); order: "size" },
        FileOrderItem { text: qsTr("Type"); order: "type" },
        MenuItem { line: true }
    ]
    readonly property MenuItem darkItem: MenuItem {
        text: qsTr("Dark mode")
        checked: win.settings.values.dark
        onTriggered: win.settings.save({ dark: !checked })
    }

    BarMenu {
        id: viewMenu
        items: [].concat(Array.from(win.workspaceItems), Array.from(win.fileItems), win.darkItem)
    }

    // The menus of the program in use. They are made anew only when their number changes.
    Instantiator {
        id: made
        model: win.program?.menus.length ?? 0

        function collect() {
            win.programPopups = Array.from({ length: count }, (_, place) => objectAt(place)).filter(popup => popup);
        }
        onObjectAdded: collect()
        onObjectRemoved: Qt.callLater(collect)

        delegate: BarMenu {
            id: popup
            required property int index
            readonly property var told: win.program?.menus[index] ?? null
            property var own: []
            items: told?.role !== "view" ? own
                : own.concat(win.line, Array.from(win.workspaceItems), win.programHasFile ? [] : Array.from(win.fileItems),
                    win.darkItem)

            readonly property Instantiator rows: Instantiator {
                model: popup.told?.items.length ?? 0

                function collect() {
                    popup.own = Array.from({ length: count }, (_, place) => objectAt(place)).filter(item => item);
                }
                onObjectAdded: collect()
                onObjectRemoved: Qt.callLater(collect)

                delegate: MenuItem {
                    required property int index
                    readonly property var told: popup.told?.items[index] ?? null
                    text: told?.text ?? ""
                    keys: told?.keys ?? ""
                    checked: told?.checked ?? false
                    enabled: told?.enabled ?? false
                    present: told?.present ?? false
                    line: told?.line ?? false
                    heading: told?.heading ?? false
                    onTriggered: win.programs.choose(popup.index, index)
                }
            }
        }
    }
}
