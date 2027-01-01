// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Background
import Mgem.Bluetooth
import Mgem.Drives
import Mgem.Files
import Mgem.Hyprland
import Mgem.Layout
import Mgem.Menus
import Mgem.Network
import Mgem.Notices
import Mgem.Power
import Mgem.Settings
import Mgem.Toolkit
import "BarRules.js" as BarRules

/*! The menu bar on a screen, with its menus. MenuBars closes them for a click elsewhere. */
PanelWindow {
    id: win

    required property Settings settings
    required property Modes modes
    /*! What puts the layouts of Strip to use. */
    required property LayoutUse layoutUse
    required property Status status
    required property Layouts layouts
    /*! The recording of the screen that is made, if there is one. */
    required property Recording recording
    /*! What programs see of the screen. */
    required property Sharing sharing
    /*! The menus of the programs. */
    required property MenuListener programs
    /*! The keys of the shortcuts, as Shortcuts has them \c spoken. */
    required property var keysOf
    /*! What can be done with the computer. */
    required property Computer computer
    /*! The programs that run in the background. */
    required property BackgroundPrograms background
    /*! What programs have to tell. */
    required property NoticeKeeper notices
    /*! The drives, as Drives has them. */
    property var drives: []
    /*! What the desktop is doing with files, or empty. */
    property string doing
    /*! Whether the computer is kept awake. */
    property bool awake: false
    /*! Whether something else needs the keyboard alone. No menu opens then, and one that is open closes. */
    property bool quiet: false

    /*! "About MGEM" was chosen. */
    signal aboutRequested
    /*! "Start a program" was chosen. */
    signal launcherRequested
    /*! The widths in the strip on a \a workspace are to be saved as a layout. */
    signal layoutSaveRequested(workspace: string)
    /*! "Window size..." was chosen. */
    signal sizeRequested
    /*! "Lock screen" was chosen. */
    signal lockRequested
    /*! "Log out" was chosen. */
    signal logoutRequested
    /*! "Suspend", "Restart" or "Shut down" was chosen: \a what is "suspend", "reboot" or "poweroff". */
    signal powerRequested(what: string)
    /*! The text of \l doing was clicked. */
    signal doingClicked
    /*! The computer is to be kept awake, or no longer. */
    signal awakeRequested(on: bool)
    /*! Drives, some of \l drives, are to be let go. */
    signal ejectRequested(drives: var)
    /*! The menus are to be closed, those of the other screens' bars too. */
    signal closeRequested

    // The signs of the bar from which something hangs: the cell, what hangs and how it is opened, by a click or,
    // with \c byRight, by a right click only. H and L of the menus go on to those that are \c stepped, in the order in
    // which they stand.
    readonly property var signMenus: [
        { id: "volume", popup: volumePopup, show: item => volumePopup.openUnder(item) },
        { id: "notices", popup: noticeMenu, show: item => noticeMenu.openMenu(item) },
        { id: "windows", popup: windowMenu, show: item => windowMenu.openMenu(item) },
        { id: "bluetooth", popup: bluetoothMenu, show: item => bluetoothMenu.openUnder(item), stepped: true },
        { id: "network", popup: networkMenu, show: item => networkMenu.openUnder(item), stepped: true },
        { id: "sharing", popup: sharingMenu, show: item => sharingMenu.openUnder(item), byRight: true }
    ]
    readonly property var shownPopup: everyPopup().find(popup => popup?.visible) ?? null
    readonly property bool menuOpen: !quiet && (switching || shownPopup !== null)
    // While one menu takes the place of another. The bar keeps the keyboard and the sheet stays: without them
    // Hyprland would give the keyboard to what lies under the pointer.
    property bool switching: false
    // Hyprland gives the keyboard to a menu that the pointer lies in, and to nothing when that menu goes. The bar then
    // gives it up for a moment and takes it anew. Keys that come in that moment reach no menu, so only then.
    readonly property Timer retake: Timer { interval: 30 }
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
        hang(popups[index].visible, () => popups[index].openUnder(item));
    }

    /*! Opens the first menu, as the key for the menus does: letters then go to the menus by their names. */
    function openByKey() {
        openMenu(0, bar.titleAt(0));
        popups[0].namesFirst = true;
    }

    // From one menu to another by a key, which keeps what letters are for.
    function moveTo(index: int, namesFirst: bool) {
        openMenu(index, bar.titleAt(index));
        popups[index].namesFirst = namesFirst;
    }

    // Beside the menu \a from, \a by -1 or 1: the named ones, and after them those of the signs that the bar shows.
    function step(from: var, by: int, namesFirst: bool) {
        const left = one => bar.cellAt(one.id).mapToItem(bar, 0, 0).x;
        const signs = signMenus.filter(one => one.stepped && bar.cellAt(one.id)).sort((a, b) => left(a) - left(b));
        const ring = popups.concat(signs.map(one => one.popup));
        const next = (ring.indexOf(from) + by + ring.length) % ring.length;
        if (next < popups.length) {
            moveTo(next, namesFirst);
        } else {
            const sign = signs[next - popups.length], cell = bar.cellAt(sign.id);
            hang(false, () => sign.show(cell));
            sign.popup.namesFirst = namesFirst;
        }
    }

    // A letter in the menu of a sign, which is none of the named ones.
    function named(letter: string) {
        const next = BarRules.named(bar.menus, -1, letter);
        if (next >= 0)
            moveTo(next, true);
    }

    // Every menu of the bar opens here, by \a show, or only closes when it was the one that was open.
    function hang(wasOpen: bool, show: var) {
        const inMenu = everyPopup().some(popup => popup.hovered === true);
        switching = !wasOpen && !quiet;
        closeRequested();
        if (switching) {
            show();
            if (inMenu)
                retake.restart();
        }
        switching = false;
    }

    onQuietChanged: if (quiet) closeMenus()

    function everyPopup(): var {
        return [deskMenu, fileMenu, viewMenu, backgroundMenu].concat(signMenus.map(one => one.popup), programPopups);
    }

    function closeMenus() {
        for (const popup of everyPopup())
            popup.close();
        // Nor does one open that a program was asked for.
        activatedAt = 0;
    }

    // From where a program in the background was activated last, its number, and when that was.
    property Item activatedFrom: null
    property int activated: 0
    property double activatedAt: 0

    function activate(program: var, item: Item) {
        activatedFrom = item;
        activated = program.number;
        activatedAt = Date.now();
        background.ask("activate", { number: program.number });
    }

    Connections {
        target: win.background
        function onMenuWanted(number: int) {
            const program = win.background.programs.find(one => one.number === number);
            const since = Date.now() - win.activatedAt;
            // Later the person does something else, and a menu would take what is typed.
            if (program && number === win.activated && win.activatedFrom && !win.menuOpen && since >= 0 && since < 500)
                win.openBackground(program, win.activatedFrom);
        }
    }

    // Opens the menu of a program in the background, or the list when there is no program.
    function openBackground(program: var, item: Item) {
        hang(bar.openBackground === (program?.number ?? 0),
            () => program ? backgroundMenu.openMenu(program, item) : backgroundMenu.openList(bar.backgroundRest, item));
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
    WlrLayershell.keyboardFocus: menuOpen && !retake.running ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Workspaces { id: workspaces; screen: win.screen }
    WindowList { id: windows }

    Applets {
        id: applets
        barWindow: win
        colours: win.settings.colours
        barHeight: bar.implicitHeight
        onPressed: win.closeMenus()
    }

    MenuBar {
        id: bar
        HoverHandler { id: pointer }
        anchors.fill: parent
        focus: true
        Keys.forwardTo: win.shownPopup ? [win.shownPopup.keyTarget] : []
        pixels: win.pixels
        menus: JSON.parse(win.titles)
        firstMenu: win.settings.values.firstMenu
        open: win.popups.findIndex(popup => popup.visible)
        openCell: win.signMenus.find(one => one.popup.visible)?.id ?? ""
        background: win.background.programs
        openBackground: backgroundMenu.visible ? backgroundMenu.from : null
        zones: Look.barLayout(win.settings.values, applets.found)
        workspaces: workspaces.list
        cells: [
            { id: "sharing", icon: win.sharing.list.length > 0 ? "mgem-screen-symbolic" : "",
                text: win.sharing.list.length > 0 ? qsTr("Stop sharing") : "" },
            { id: "recording", icon: win.recording.state ? "media-record-symbolic" : "", text: ({
                    recording: win.recording.length, paused: qsTr("%1 paused").arg(win.recording.length),
                    saving: qsTr("Saving...") })[win.recording.state] ?? "",
                spoken: win.recording.state === "saving" ? qsTr("Break off saving the recording")
                    : qsTr("Stop recording, %1").arg(win.recording.length) },
            { id: "doing", text: win.doing },
            { id: "notices", text: "", icon: !win.notices.serving ? ""
                    : win.notices.unread > 0 ? "mgem-bell-unread-symbolic" : "mgem-bell-symbolic",
                spoken: win.notices.unread > 0 ? qsTr("Notices, %1 unread").arg(win.notices.unread) : qsTr("Notices") },
            { id: "windows", text: windows.count,
                icon: windows.hidden > 0 ? "mgem-windows-hidden-symbolic" : "mgem-windows-symbolic",
                spoken: windows.hidden > 0 ? qsTr("Windows, %1 open, %2 hidden").arg(windows.count).arg(windows.hidden)
                    : qsTr("Windows, %1 open").arg(windows.count) },
            { id: "awake", text: win.awake ? qsTr("Awake") : "" },
            { id: "vpn", text: win.status.vpn },
            { id: "layout", text: win.layouts.text },
            { id: "bluetooth", text: "",
                icon: win.status.bluetooth.sign ? "mgem-bluetooth-" + win.status.bluetooth.sign + "-symbolic" : "",
                spoken: BluetoothMenuRules.spoken(win.status.bluetooth.sign) },
            { id: "network", text: "",
                icon: win.status.network.sign ? "mgem-network-" + win.status.network.sign + "-symbolic" : "",
                spoken: NetworkMenuRules.spoken(win.status.network.sign) },
            { id: "volume", icon: win.status.volumeIcon, text: win.status.volume,
                spoken: win.status.volume ? qsTr("Volume %1").arg(win.status.volume) : qsTr("Muted") },
            { id: "battery", text: win.status.battery },
            { id: "clock", text: win.status.clock }
        ]
        applet: applets.one
        onMenuRequested: (index, item) => win.openMenu(index, item)
        onWorkspaceRequested: name => {
            win.closeRequested();
            workspaces.go(name);
        }
        onCellClicked: (id, item) => {
            const sign = win.signMenus.find(one => one.id === id);
            if (sign && !sign.byRight) {
                win.hang(sign.popup.visible, () => sign.show(item));
                return;
            }
            win.closeRequested();
            if (id === "layout")
                win.layouts.next();
            else if (id === "vpn")
                win.start("mgem-vpn");
            else if (id === "awake")
                win.awakeRequested(false);
            else if (id === "doing")
                win.doingClicked();
            else if (id === "recording")
                win.recording.stop();
            else if (id === "sharing")
                win.sharing.stopAll();
        }
        onCellRightClicked: (id, item) => {
            if (id === "volume")
                win.status.toggleMute();
            else if (id === "sharing") {
                const sign = win.signMenus.find(one => one.id === id);
                win.hang(sign.popup.visible, () => sign.show(item));
            }
        }
        onBackgroundListRequested: item => win.openBackground(null, item)
        onBackgroundClicked: (program, button, item) => {
            if (!program)
                return;
            if (program.menu && (button === Qt.RightButton || (button === Qt.LeftButton && program.only))) {
                win.openBackground(program, item);
                return;
            }
            win.closeRequested();
            if (button === Qt.LeftButton)
                win.activate(program, item);
            else if (button === Qt.MiddleButton)
                win.background.ask("middle", { number: program.number });
        }
        onBackgroundTurned: (program, delta, sideways) => {
            if (program)
                win.background.ask("scroll", { number: program.number, delta: delta, sideways: sideways });
        }
        onCellTurned: (id, steps) => { if (id === "volume") win.status.changeVolume(steps); }
    }

    VolumePopup {
        id: volumePopup
        entry: win.status.output ?? null
        onAsked: changes => win.status.changeOutput(changes)
    }

    BackgroundMenu {
        id: backgroundMenu
        background: win.background
        onActivated: program => win.activate(program, anchor.item)
        most: Math.floor((win.screen.height - win.height - 40) / (Theme.barFontSize + 13))
    }

    BluetoothMenu {
        id: bluetoothMenu
        status: win.status.bluetooth
        minimumWidth: Theme.barFontSize * 20
        maximumWidth: Math.min(win.screen.width - 40, Theme.barFontSize * 34)
        onSideRequested: by => win.step(bluetoothMenu, by, namesFirst)
        onNameRequested: letter => win.named(letter)
    }

    NetworkMenu {
        id: networkMenu
        network: win.status.network
        minimumWidth: Theme.barFontSize * 20
        maximumWidth: Math.min(win.screen.width - 40, Theme.barFontSize * 34)
        onSideRequested: by => win.step(networkMenu, by, namesFirst)
        onNameRequested: letter => win.named(letter)
    }

    NoticeMenu {
        id: noticeMenu
        keeper: win.notices
        settings: win.settings
    }

    WindowMenu {
        id: windowMenu
        windows: windows
        keysOf: win.keysOf
        quiet: win.quiet
        maximumWidth: Math.min(win.screen.width - 40, Theme.barFontSize * 40)
    }

    SharingMenu {
        id: sharingMenu
        sharing: win.sharing
        maximumWidth: Math.min(win.screen.width - 40, Theme.barFontSize * 50)
    }

    component BarMenu: MenuPopup {
        id: menu
        onVisibleChanged: if (!visible) win.layoutsShown = false
        readonly property int place: win.popups.indexOf(menu)
        grabs: false
        fontFamily: Theme.barFontFamily
        fontSize: Theme.barFontSize
        onSideRequested: by => win.step(menu, by, namesFirst)
        onNameRequested: letter => {
            const next = BarRules.named(bar.menus, place, letter);
            // To open the one that is open would close it.
            if (next >= 0 && next !== place)
                win.moveTo(next, true);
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
        MenuItem { text: qsTr("Stay awake"); checked: win.awake; onTriggered: win.awakeRequested(!checked) },
        MenuItem {
            text: qsTr("Stop sharing")
            present: win.sharing.list.length > 0
            onTriggered: win.sharing.stopAll()
            // The lines below it move.
            onPresentChanged: deskMenu.close()
        },
        MenuItem { text: qsTr("Reload MGEM"); onTriggered: win.start("mgem-reload") },
        MenuItem { line: true }
    ]
    // The ways of leaving, which have the last section to themselves.
    readonly property list<MenuItem> sessionItems: [
        MenuItem { text: qsTr("Lock screen"); keys: win.keysOf.lock; onTriggered: win.lockRequested() },
        MenuItem {
            text: qsTr("Suspend")
            keys: win.keysOf.suspend
            present: win.computer.allows("suspend")
            onTriggered: win.powerRequested("suspend")
        },
        MenuItem { text: qsTr("Log out..."); onTriggered: win.logoutRequested() },
        MenuItem {
            text: qsTr("Restart...")
            keys: win.keysOf.restart
            present: win.computer.allows("reboot")
            onTriggered: win.powerRequested("reboot")
        },
        MenuItem {
            text: qsTr("Shut down...")
            keys: win.keysOf.shut_down
            present: win.computer.allows("poweroff")
            onTriggered: win.powerRequested("poweroff")
        }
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
        onVisibleChanged: if (visible) win.computer.look()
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
            text: win.layoutUsed ? qsTr("Widths of the layout") : qsTr("Same width")
            keys: win.keysOf.share
            enabled: win.mode === "strip"
            onTriggered: win.modes.share(workspaces.active)
        },
        MenuItem {
            text: qsTr("Layouts")
            more: true
            stays: true
            enabled: win.mode === "strip" || win.startable
            onTriggered: win.showLayouts(true)
            onMoreRequested: win.showLayouts(true)
        },
        MenuItem { line: true },
        MenuItem {
            text: qsTr("Float window")
            keys: win.keysOf.float
            enabled: win.mode !== "desktop" && workspaces.hasWindow
            checked: win.modes.floated
            onTriggered: win.modes.toggleFloat()
        },
        MenuItem {
            text: qsTr("Window size...")
            keys: win.keysOf.window_size
            enabled: workspaces.hasWindow
            onTriggered: win.sizeRequested()
        },
        MenuItem {
            text: qsTr("Full screen")
            keys: win.keysOf.whole_screen
            enabled: workspaces.hasWindow
            checked: win.modes.fullScreen === "whole"
            onTriggered: win.modes.toggleFullScreen("whole")
        },
        MenuItem {
            text: qsTr("Full screen in window")
            keys: win.keysOf.in_window
            enabled: workspaces.hasWindow
            checked: win.modes.fullScreen === "within"
            onTriggered: win.modes.toggleFullScreen("within")
        },
        MenuItem { line: true }
    ]

    // The layouts take the place of what is in the menu, with a line at the end that leads back.
    readonly property var layoutUsed: StripLayouts.usedOn(settings.values, workspaces.active)
    // Whether a layout can be chosen for its programs here, which makes a strip of the workspace.
    readonly property bool startable: workspaces.free && settings.values.stripLayouts.some(StripLayouts.starts)
    property bool layoutsShown: false
    property var layoutItems: []

    // Of more layouts than the screen has room for, the others are chosen in the window for them.
    readonly property int layoutRoom: Math.floor((screen.height - height - 40) / (Theme.barFontSize + 13)) - 7

    function showLayouts(on: bool) {
        layoutsShown = on;
        settling.restart();
        for (const popup of popups)
            if (popup.visible)
                popup.keyTarget.current = on ? 1 : popup.keyTarget.items.findIndex(item => item.more);
    }

    // A second click must not go to the line that has just come under the pointer.
    Timer { id: settling; interval: 250 }

    Instantiator {
        model: Math.min(win.settings.values.stripLayouts.length, win.layoutRoom)

        function collect() {
            win.layoutItems = Array.from({ length: count }, (_, place) => objectAt(place)).filter(item => item);
        }
        onObjectAdded: collect()
        onObjectRemoved: Qt.callLater(collect)

        delegate: MenuItem {
            required property int index
            readonly property var layout: win.settings.values.stripLayouts[index] ?? { name: "", widths: [] }
            readonly property string name: layout.name
            text: Listing.shown(name)
            enabled: win.mode === "strip" || win.startable && StripLayouts.starts(layout)
            sign: StripLayouts.starts(layout) && !checked ? starting : null
            keys: win.keysOf[StripLayouts.command(name)] ?? ""
            checked: win.layoutUsed?.name === name
            onTriggered: if (!settling.running) win.layoutUse.use(name, workspaces.active)
        }
    }
    // Stands before a layout that has programs, unless it is marked as the one in use.
    Component {
        id: starting
        Icon {
            property PixelGrid pixels: PixelGrid {}
            name: "application-x-executable"
            ratio: pixels.ratio
        }
    }
    readonly property MenuItem layoutHeading: MenuItem { heading: true; text: qsTr("Layouts") }
    readonly property list<MenuItem> layoutEnd: [
        MenuItem {
            text: qsTr("None")
            enabled: win.mode === "strip"
            checked: win.layoutUsed === null
            onTriggered: if (!settling.running) win.layoutUse.use("", workspaces.active)
        },
        MenuItem { line: true },
        MenuItem {
            text: qsTr("Save this layout...")
            enabled: workspaces.hasWindow
            onTriggered: win.layoutSaveRequested(workspaces.active)
        },
        MenuItem { text: qsTr("Edit layouts..."); onTriggered: win.start("mgem-layout") },
        MenuItem { line: true },
        MenuItem { text: qsTr("< Back"); back: true; stays: true; onTriggered: win.showLayouts(false) }
    ]
    readonly property var layoutMenu: [layoutHeading].concat(layoutItems, Array.from(layoutEnd))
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
        keys: win.keysOf.dark ?? ""
        checked: win.settings.values.dark
        onTriggered: win.settings.save({ dark: !checked })
    }

    BarMenu {
        id: viewMenu
        items: win.layoutsShown ? win.layoutMenu
            : [].concat(Array.from(win.workspaceItems), Array.from(win.fileItems), win.darkItem)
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
            items: told?.role !== "view" ? own : win.layoutsShown ? win.layoutMenu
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
