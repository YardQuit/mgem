//@ pragma AppId mgem-shell
// SPDX-License-Identifier: GPL-3.0-or-later
// The part of MGEM that runs as long as the session. bin/mgem-shell starts it, and
// bin/mgem asks it for things.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.About
import Mgem.Drives
import Mgem.Hyprland
import Mgem.Keys
import Mgem.Launcher
import Mgem.Layout
import Mgem.Notices
import Mgem.Power
import Mgem.Programs
import Mgem.Settings
import Mgem.Shell
import Mgem.Toolkit

ShellRoot {
    id: root

    Settings { id: config }

    HyprlandLook {
        values: config.values
        colours: config.colours
    }

    // For mgem-session, which passes it on to all programs at the next login.
    GeneratedFile { name: "region"; text: config.values.region + "\n" }

    Shortcuts {
        id: shortcuts
        onDarkPressed: look.toggleDark()
        onMenusPressed: screen => {
            const over = launcher.shown;
            launcher.show(false);
            // Once it is gone: Hyprland gives the keyboard to a window when it goes, also from a menu that has it.
            if (over)
                Qt.callLater(menuBars.toggleMenus, screen);
            else
                menuBars.toggleMenus(screen);
        }
    }

    ProgramsLook { settings: config }
    LoginLook { settings: config }

    Mistakes {
        id: mistakes
        onToldChanged: if (told) root.told(told.title, told.text)
    }
    Modes { id: workspaceModes }
    KeptStacks { id: keptStacks }
    StripWidths { id: stripWidths; settings: config; modes: workspaceModes }
    LayoutUse {
        id: layoutUse
        settings: config
        strips: stripWidths
        modes: workspaceModes
        programs: programs
        onDone: (problem, started, missing) => {
            layouts.outcome = problem || "ok";
            if (missing.length > 0)
                missed.tell(missingWords(missing));
        }
    }

    // As a notice, which leaves the keyboard with the programs that are there.
    Process {
        id: missed
        function tell(text: string) {
            exec(["busctl", "--user", "call", "--", "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
                "org.freedesktop.Notifications", "Notify", "susssasa{sv}i", "MGEM", "0", "preferences-system-windows",
                qsTr("Layouts"), text, "0", "0", "-1"]);
        }
        // The number of the notice.
        stdout: StdioCollector {}
    }

    SaveLayout {
        id: saveLayout
        settings: config
        strips: stripWidths
        programs: programs
        onFailed: problem => message.say(qsTr("Layouts"), problem, "layout")
    }
    Screens {
        id: screenSetup
        needed: mainScreen.held ? mainScreen.name : ""
        unplugged: power.unplugged
    }

    // The icons go to another screen, unless something is still being done from them: that would break it off.
    QtObject {
        id: mainScreen
        // The screen that has them.
        property string name
        // The one that is to have them.
        readonly property string wanted: screenSetup.main
        // Whether they have to stay for now.
        readonly property bool held: menuBars.desktop?.working ?? false

        // Brings them where they are wanted.
        function follow() {
            if (!held || !Quickshell.screens.some(screen => screen.name === name))
                name = wanted;
        }
        onWantedChanged: follow()
        onHeldChanged: Qt.callLater(follow)
        Component.onCompleted: follow()
    }

    KeyReminder { on: config.values.keyReminder }

    Power { id: power }

    Computer {
        id: computer
        onClear: (what, own) => ending.ask(what, own)
        onPlanned: workspaceModes.logOut()
        onRefused: (what, why) => message.say(ComputerRules.title(what), why, what)
        onSuspendable: may => idle.suspend(may)
        onWaitingChanged: slow.visible = waiting
    }

    // Suspends at once. Restarting and shutting down are asked about first, when nothing stands in the way.
    function choose(what: string) {
        if (quiet)
            return;
        // An earlier choice gives way to this one.
        ending.visible = false;
        if (what === "suspend")
            computer.suspend();
        else
            computer.check(what);
    }

    // What the person is told is in the journal too.
    function told(title: string, text: string) {
        console.info("Told: " + title + ": " + text.replace(/\n+/g, " | "));
    }

    Idle {
        id: idle
        values: config.values
        unplugged: power.unplugged
        onScreensAsked: on => screenSetup.light(on)
        onSleepRefused: why => message.say(qsTr("Suspend"),
            qsTr("The computer could not be suspended.") + (why ? "\n\n" + why : ""), "sleep")
        onLockFailed: {
            message.say(qsTr("Not locked"),
                qsTr("The screen could not be locked. The journal says more: journalctl -t mgem-lock"), "lock");
        }
    }

    Variants {
        model: idle.dimmed ? Quickshell.screens : []

        DimWindow {
            required property ShellScreen modelData
            screen: modelData
            black: idle.black
            hides: idle.hiding
            text: idle.stuck ? qsTr("The screen could not be locked, so it stays black. MGEM keeps trying. "
                + "To get in, press Ctrl+Alt+F3 and log in there: journalctl -t mgem-lock says why, "
                + "and pkill -f apps/shell.qml shows the session again.") : ""
        }
    }

    // Whether something else needs the keyboard alone: a password or the lock. Nothing opens over the windows then.
    readonly property bool quiet: passwords.asking || idle.locking
    onQuietChanged: if (quiet) launcher.show(false)

    NoticeKeeper { id: noticeKeeper; values: config.values }

    NoticePopups {
        place: Look.zoneOf(config.values, "notices")
        id: popups
        // Set from outside mgem-shell too, as a key can lock the screen without it.
        property bool lockSeen: lockFile.text() !== ""
        keeper: noticeKeeper
        locked: lockSeen || idle.locking
        hidden: passwords.asking || idle.black
        onOpened: notice => Quickshell.execDetached(["mgem-notices", String(notice.id)])
        onAsked: comingForward.allow()
        own: mistakes.told
        onOwnChosen: mistakes.open()
    }

    // The lock screen writes it, and mgem-shell may start while that is there.
    FileView {
        id: lockFile
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-locked"
        blockAllReads: true
        printErrors: false
    }

    ComingForward { id: comingForward }

    FullScreenHint { key: shortcuts.spoken.whole_screen; quiet: root.quiet }

    MenuBars {
        id: menuBars
        notices: noticeKeeper
        settings: config
        modes: workspaceModes
        layoutUse: layoutUse
        onLayoutSaveRequested: workspace => saveLayout.ask(workspace)
        keysOf: shortcuts.spoken
        onAboutRequested: about.visible = true
        onLauncherRequested: launcher.show(true)
        onSizeRequested: sizeWindow.ask()
        onLockRequested: idle.lock()
        onLogoutRequested: {
            computer.drop();
            ending.ask("logout", []);
        }
        computer: computer
        onPowerRequested: what => root.choose(what)
        doing: desktop?.doing ?? ""
        onDoingClicked: stopping.visible = desktop?.copying ?? false
        awake: idle.awake
        quiet: root.quiet
        hidden: idle.hiding || passwords.asking
        onAwakeRequested: on => idle.awake = on
        drives: desktop?.drives ?? []
        onEjectRequested: drives => desktop?.eject(drives)

        // The one with the icons, which changes files.
        readonly property DesktopWindow desktop: desktops.instances.find(window => window.main) ?? null
    }

    Variants {
        id: desktops
        model: Quickshell.screens

        DesktopWindow {
            required property ShellScreen modelData
            screen: modelData
            main: modelData.name === mainScreen.name
            settings: config
            modes: workspaceModes
            stacks: keptStacks
            stackKey: shortcuts.spoken.stack
            menusOpen: menuBars.menuOpen
            onTold: (title, text, about) => message.say(title, text, about)
        }
    }

    PasswordPrompt {
        id: passwords
        dark: idle.black
        hidden: idle.hiding
        onUnable: message.say(qsTr("Passwords"),
            qsTr("MGEM cannot ask for passwords, so what needs an administrator is refused. See that the package mgem-helpers is installed, "
                + "then reload MGEM. sudo in a terminal still works."), "polkit")
    }

    ProgramList { id: programs }

    Launcher {
        id: launcher
        programs: programs.items
        function show(on: bool) {
            shown = on && !root.quiet;
        }
        onStarted: id => programs.start(id)
    }

    SizeWindow { id: sizeWindow; settings: config; quiet: root.quiet }

    WindowStepper { id: stepper; quiet: root.quiet || idle.hiding }

    Question {
        id: message
        cancellable: false

        // What it says, each with what it is about. A second message does not hide one that was not read yet.
        property var said: []
        function say(title: string, text: string, about: string) {
            root.told(title, text);
            const others = visible ? said.filter(one => one.about !== about) : [];
            said = others.concat({ title: title, text: text, about: about });
            visible = true;
        }
        title: said.every(one => one.title === said[0].title) ? said[0]?.title ?? "" : "MGEM"
        text: said.map(one => one.text).join("\n\n")
    }

    Question {
        id: screenQuestion
        title: qsTr("Screens")
        text: qsTr("Keep the screens like this? Without an answer they go back in %1 seconds.").arg(screenSetup.seconds)
        answer: qsTr("Keep")
        onAnswered: screenSetup.keep()
        // Closing it is an answer too. When it was "Keep", that is told right after this.
        onVisibleChanged: if (!visible) Qt.callLater(() => { if (screenSetup.trial) screenSetup.undo(); })
    }

    Connections {
        target: screenSetup

        function onTrialChanged() {
            if (screenSetup.trial)
                screensSettled.start();
            else
                screenQuestion.visible = false;
        }
    }

    // Hyprland moves windows about while the screens change.
    Timer { id: screensSettled; interval: 800; onTriggered: screenQuestion.visible = screenSetup.trial }

    AboutWindow { id: about }

    // Before the session ends: to log out, and to restart or shut down the computer.
    Question {
        id: ending
        // "logout", "reboot" or "poweroff".
        property string what: "logout"
        property bool copying: false
        // The person's other sessions, which a restart or a shutdown ends too.
        property var own: []
        // Shows the question, which first looks whether files are being copied.
        function ask(wanted: string, sessions: var) {
            copies.wanted = wanted;
            copies.sessions = sessions;
            copies.running = true;
        }

        title: ComputerRules.title(what)
        text: ComputerRules.question(what, copying, hidden, own)
        readonly property int hidden: stepper.list.hidden
        answer: ComputerRules.title(what)
        other: hidden > 0 ? qsTr("Show hidden") : ""
        onOthered: stepper.list.showHidden()
        onVisibleChanged: if (visible) root.told(title, text)
        onAnswered: what === "logout" ? workspaceModes.logOut() : computer.plan(what)
    }

    // While logind is slow to answer. Closing it lets go of the choice, unless logind has been told to do it.
    Question {
        id: slow
        cancellable: false
        answer: computer.committed ? qsTr("OK") : qsTr("Cancel")
        title: ComputerRules.title(computer.wanted) ?? ""
        text: ComputerRules.asking(computer.wanted, computer.committed)
        onVisibleChanged: {
            if (visible)
                root.told(title, text);
            else if (computer.waiting)
                computer.drop();
        }
    }

    // Copies of the desktop and of all file windows hold this lock.
    Process {
        id: copies
        property string wanted
        property var sessions: []
        command: ["flock", "--nonblock", "--conflict-exit-code", "9", Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-copying", "true"]
        onExited: code => {
            // One that is open already waits anew before a Return counts.
            ending.visible = false;
            ending.what = wanted;
            ending.copying = code === 9;
            ending.own = sessions;
            ending.visible = true;
        }
    }

    Question {
        id: stopping
        title: qsTr("Stop copying")
        text: qsTr("Stop copying? What was copied in part is taken away again; whole files stay.")
        answer: qsTr("Stop")
        readonly property bool copying: menuBars.desktop?.copying ?? false
        onCopyingChanged: if (!copying) visible = false
        onAnswered: menuBars.desktop?.stopCopying()
    }

    // Each function returns "ok", or why it cannot be done.
    IpcHandler {
        target: "mode"

        function get(): string {
            return workspaceModes.current;
        }

        function set(name: string): string {
            if (!ModeRules.isMode(name))
                return `There is no mode "${name}".`;
            workspaceModes.set(name, workspaceModes.workspace);
            return "ok";
        }

        function toggleTitles(): string {
            const setting = ModeRules.titleSetting(workspaceModes.current);
            if (setting === "")
                return "Windows on a desktop always have title bars.";
            return config.save({ [setting]: !config.values[setting] }) || "ok";
        }
    }

    IpcHandler {
        id: layouts
        target: "layout"
        // What came of the last wish, empty until it is known: "ok" or why it was not done.
        property string outcome

        function get(): string {
            return StripLayouts.usedOn(config.values, workspaceModes.workspace)?.name ?? "";
        }

        function use(name: string): string {
            if (!StripLayouts.named(config.values, name))
                return `There is no layout "${name}".`;
            return change(name);
        }

        function clear(): string {
            return change("");
        }

        function change(name: string): string {
            // The answer to another who asks is still to come.
            if (layoutUse.busy)
                return "A layout is being put to use already.";
            outcome = "";
            layoutUse.use(name, workspaceModes.workspace);
            return got();
        }

        // Asked for while the answer to another function is "waiting".
        function got(): string {
            return outcome || "waiting";
        }
    }

    IpcHandler {
        id: sizing
        target: "size"
        // What came of the last size, empty until it is known: the size, with what is to be said of it, or why it is another.
        property string outcome

        readonly property ExactSize exact: ExactSize {
            onTold: (found, said, done) => sizing.outcome = !found ? "There is no window in use that can be given a size."
                : done ? `${found.width}x${found.height} ${beyond(found)}` : said
        }

        function ask(): string {
            sizeWindow.ask();
            return "ok";
        }

        // Gives the window in use a size such as "1920x1080". What came of it is asked for with "got".
        function set(size: string, framed: bool): string {
            const wanted = WindowSizes.parsed(size);
            if (!wanted)
                return `A size is two whole numbers from ${WindowSizes.least} to ${WindowSizes.largest}, such as 1920x1080.`;
            if (exact.busy)
                return "A window is being given a size already.";
            outcome = "";
            exact.give("", wanted, framed);
            return "ok";
        }

        function got(): string {
            return outcome || "waiting";
        }
    }

    // For bin/mgem-reload.
    IpcHandler {
        target: "shell"

        // Ends mgem-shell, unless that would cut something off. bin/mgem-shell starts it again.
        function leave(): string {
            if (passwords.asking)
                return "A password is being asked for. Answer that, then reload MGEM.";
            if (screenSetup.trial)
                return "The last change of the screens has not been answered yet.";
            if (idle.locking)
                return "The screen is being locked. Unlock it, then reload MGEM.";
            if (mainScreen.held)
                return "Something is still being done from the desktop. Reload MGEM when that is done.";
            leaves.setText("reload\n");
            leaving.start();
            return "ok";
        }

        // Whether the computer is kept from sleeping without a lock.
        function watches(): string {
            return idle.watching ? "yes" : "no";
        }

        function say(text: string): string {
            message.say(qsTr("Reload MGEM"), text, "reload");
            return "ok";
        }
    }

    // Tells bin/mgem-shell that this is no crash. An applet that ends the shell leaves no such file.
    FileView {
        id: leaves
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/mgem-shell-leaves"
        blockWrites: true
        printErrors: false
    }

    // The answer goes out first. Without the file, any code but 0 starts it again all the same.
    Timer { id: leaving; interval: 20; onTriggered: Qt.exit(12) }

    IpcHandler {
        target: "launcher"

        function toggle(): string {
            launcher.show(!launcher.shown);
            return "ok";
        }

        function start(id: string): string {
            return programs.start(id) ? "ok" : `There is no program "${id}".`;
        }
    }

    IpcHandler {
        target: "power"

        function key(): string {
            idle.powerKey();
            return "ok";
        }

        // Nothing that is open may have the keyboard when the lock screen goes. A key can lock without mgem-shell.
        function locks(): string {
            launcher.show(false);
            menuBars.closeMenus();
            popups.lockSeen = true;
            return "ok";
        }

        // For the keys: \a what is "suspend", "reboot" or "poweroff".
        function choose(what: string): string {
            if (!["suspend", "reboot", "poweroff"].includes(what))
                return `There is nothing called "${what}".`;
            root.choose(what);
            return "ok";
        }

        // The screen could not be locked after that.
        function failed(): string {
            popups.lockSeen = false;
            return "ok";
        }

        function unlocked(): string {
            locks();
            popups.lockSeen = false;
            idle.unlocked();
            return "ok";
        }
    }

    // For the Notices window.
    IpcHandler {
        target: "notices"

        function serving(): string {
            return noticeKeeper.serving ? "yes" : "no";
        }

        function ask(text: string): string {
            const wish = NoticeRules.wish(text);
            if (!wish)
                return "That cannot be asked for.";
            if (wish.do === "act")
                comingForward.allow();
            noticeKeeper.ask(wish.do, wish, wish.action);
            return "ok";
        }
    }

    IpcHandler {
        target: "drives"

        // What is left to say comes as a message, since it can take a while.
        function eject(folder: string): string {
            const drive = DriveRules.holding(menuBars.drives, folder);
            if (!drive)
                return "This is on no drive that can be taken out.";
            menuBars.desktop.eject([drive]);
            return "ok";
        }
    }

    IpcHandler {
        target: "screens"

        function attempt(text: string): string {
            return screenSetup.attempt(text) || "ok";
        }
    }

    IpcHandler {
        id: look
        target: "settings"

        function setTheme(id: string): string {
            return Look.isThemeId(id) ? config.save({ theme: id }) || "ok" : "That is no name of a theme.";
        }

        function setDark(dark: bool): string {
            return config.save({ dark: dark }) || "ok";
        }

        function toggleDark(): string {
            return config.save(values => ({ dark: !values.dark })) || "ok";
        }

        // An empty path stands for no wallpaper.
        function setWallpaper(path: string): string {
            return config.save({ wallpaper: path }) || "ok";
        }

        function setWallpaperToned(toned: bool): string {
            return config.save({ wallpaperToned: toned }) || "ok";
        }
    }
}
