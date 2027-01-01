// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Menus
import Mgem.Settings
import Mgem.Toolkit

/*!
    The saved layouts of Strip: a list, and the chosen one drawn large, with borders to drag, numbers to type and a
    program for each window. Changes to it are tried in the picture until they are saved. Then the windows of the
    workspaces that use the layout follow.
*/
SmallWindow {
    id: win

    required property Settings settings
    required property StripWidths strips
    required property Modes modes

    /*! The window is done with. */
    signal finished

    readonly property var values: settings.values
    readonly property var layouts: values.stripLayouts
    /*! The name of the chosen layout. */
    property string chosen
    /*! The chosen layout with its changes, or null. */
    readonly property var layout: draft.layout
    /*! Whether something is not saved, a number that is being typed too. */
    readonly property bool unsaved: draft.changed || numbers.typing >= 0
    /*! The layout as it would be while a border is dragged or a number typed, or null. */
    property var trying: null
    /*! What came of the last wish. */
    property string note: ""

    /*! The place of the chosen window and its row there, both from 0. */
    property int place: 0
    property int row: 0
    /*! The number of the chosen window. */
    readonly property int window: layout === null ? 0 : StripLayouts.windowAt(layout, place, row)
    readonly property var windows: layout === null ? [] : StripLayouts.windowsOf(layout)
    /*!
        What is known of the program of each window, null for none: its \c name, \c icon and \c picture, and whether it
        is \c missing here.
    */
    readonly property var programs: windows.map(one => one.program === "" ? null : known(one.program))
    /*! The stack in each window, null for none, in the form that WidthsEditor.stacks has. */
    readonly property var stacks: windows.map(({ stack }) =>
        stack && { programs: stack.programs.map(known), front: stack.front })
    /*! That in the chosen window. */
    readonly property var stack: stacks[window] ?? null

    function known(id: string): var {
        const found = installed.loaded ? installed.known(id) : null;
        return found ?? { name: Listing.shown(id), icon: "", picture: "", missing: installed.loaded };
    }

    readonly property bool full: layouts.length >= StripLayouts.most
    readonly property var keysOf: ShortcutRules.keysOf(shortcuts.saved, StripLayouts.command(chosen))
    readonly property var users: StripLayouts.workspacesOf(values, chosen)

    paged: list

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [layoutMenu]

    // It begins with the one that is in use where the window opens. Hyprland tells of that a moment later.
    property bool begun: false
    readonly property string here: modes.workspace
    onHereChanged: begin()
    Component.onCompleted: {
        choose(layouts[0]?.name ?? "");
        begin();
    }

    // Why the windows cannot stand as in this layout, or an empty text.
    property string lacking

    function begin() {
        const used = StripLayouts.usedOn(values, here);
        if (!begun && used)
            choose(used.name);
        begun = begun || here !== "";
    }

    // Another program can have taken the chosen one away. What `draft` says of it can still be from before.
    onLayoutsChanged: if (!draft.changed && !StripLayouts.named(values, chosen)) choose(layouts[0]?.name ?? "")

    function choose(name: string) {
        numbers.undo();
        trying = null;
        draft.drop();
        note = "";
        pick(0, 0);
        chosen = name;
    }

    // Chooses a window.
    function pick(place: int, row: int) {
        win.place = place;
        win.row = row;
    }

    // Chooses one and goes to it in the list.
    function show(name: string) {
        choose(name);
        list.forceActiveFocus();
    }

    // Saves some settings, as Settings.save takes them. Returns whether they were.
    function save(changes: var): bool {
        note = settings.save(changes);
        return note === "";
    }

    // Saves the changes. Returns whether that is done.
    function keep(): bool {
        numbers.settle();
        if (!draft.changed)
            return true;
        if (draft.stored === null && full) {
            note = qsTr("There are %1 layouts, and no room for more. Delete one first.").arg(StripLayouts.most);
            return false;
        }
        const next = layout;
        return save(values => StripLayouts.stored(values, chosen, next));
    }

    function undo() {
        numbers.undo();
        trying = null;
        note = "";
        draft.drop();
        // Another program can have deleted it.
        if (!layout)
            choose(layouts[0]?.name ?? "");
    }

    // Does what the changes would be lost by, `next`, after asking what is to become of them.
    property var next
    function leave(next: var) {
        numbers.settle();
        if (!draft.changed) {
            next();
            return;
        }
        win.next = next;
        // It was perhaps closed from outside.
        visible = true;
        leaving.visible = true;
    }

    function change(next: var) {
        note = "";
        if (layout)
            draft.change(next);
        trying = null;
    }

    // Moves the place of the chosen window, with its width and its windows, or takes it away with 0.
    function movePlace(by: int) {
        const { place, row } = windows[window];
        change(StripLayouts.moved(layout, place, by));
        pick(Math.max(0, Math.min(place + by, layout.widths.length - 1)), row);
    }

    // Makes two windows of the chosen one, of which the upper one stays chosen.
    function split() {
        const { place, row } = windows[window];
        change(StripLayouts.split(layout, window));
        pick(place, row);
    }

    // Makes one window of the chosen one and that below it, or for the last one that above it.
    function join() {
        const { place, row } = windows[window];
        change(StripLayouts.joined(layout, window));
        pick(place, Math.min(row, StripLayouts.windowsOf(layout).filter(one => one.place === place).length - 1));
    }

    // Makes the chosen window a stack, or of a stack one window with the program that is in front.
    function toggleStack() {
        const { stack, program } = windows[window], known = win.stack;
        change(StripLayouts.given(layout, window, stack ? program
            : { programs: [program], front: 0 }));
        const others = known?.programs.filter((_, index) => index !== known.front).map(one => one.name) ?? [];
        const last = others.pop();
        if (last === undefined)
            return;
        note = (others.length === 0
            ? qsTr("Stack taken away. %1 stays here; %2 is taken out. \"Undo changes\" brings it back.")
            : qsTr("Stack taken away. %1 stays here; %2 are taken out. \"Undo changes\" brings them back."))
            .arg(known.programs[known.front].name)
            .arg(others.length === 0 ? last : qsTr("%1 and %2").arg(others.join(", ")).arg(last));
    }

    // What is in each window. A window that asks for programs knows its own by the number alone, so it goes when this
    // is no longer as it was, here or by another program.
    readonly property string filling: JSON.stringify([chosen, windows])
    onFillingChanged: {
        programChoice.visible = false;
        stackPrograms.visible = false;
    }

    // Asks for the program of the chosen window, or for those of its stack.
    function askPrograms() {
        const { name, program, stack } = windows[window];
        if (stack) {
            stackPrograms.called = name;
            stackPrograms.window = window;
            stackPrograms.ask(stack, StripLayouts.roomIn(layout) + Math.max(1, stack.programs.length));
        } else {
            programChoice.called = name;
            programChoice.window = window;
            programChoice.ask(program);
        }
    }

    // Makes a layout with a free name, as StripLayouts.freeName finds it.
    function add(base: string, from: int, layout: var): bool {
        let name = "";
        const done = save(values => {
            name = StripLayouts.freeName(values, base, from);
            return StripLayouts.added(values, name, layout);
        });
        if (done)
            show(name);
        return done;
    }

    function addNew() {
        leave(() => add(qsTr("Layout"), 1, { widths: StripLayouts.equal(2) }));
    }

    function copy() {
        const name = chosen;
        // Without its changes, one that was deleted elsewhere is gone.
        leave(() => { if (chosen === name) add(name, 2, layout); });
    }

    // Has the keys of a layout do so for its new name, or takes them away without one.
    function handKeys(name: string, next: string) {
        shortcuts.refresh();
        const wanted = ShortcutRules.recommanded(shortcuts.saved, StripLayouts.command(name),
            next === "" ? "" : StripLayouts.command(next));
        if (wanted)
            note = shortcuts.save(wanted);
    }

    function use(workspace: string) {
        const on = !users.includes(workspace);
        putting.on = on;
        putting.workspace = workspace;
        putting.use(on ? chosen : "", workspace);
    }

    function back() {
        if (trying === null && numbers.typing < 0)
            leave(() => finished());
        else if (!numbers.undo())
            trying = null;
    }

    // Whether the list stands above the chosen layout, for want of room beside it.
    readonly property bool narrow: page.width < Theme.fontSize * 48

    title: qsTr("Layouts")
    flickable: page
    implicitWidth: Math.min(Theme.fontSize * 64, room.width)
    implicitHeight: Math.min(Theme.fontSize * 46, room.height)
    least: Qt.size(Math.min(implicitWidth, Theme.fontSize * 59), Math.min(implicitHeight, Theme.fontSize * 41))
    onCloseRequested: leave(() => finished())
    // Closed from outside, such as by a key of the desktop. It comes back when it has to ask.
    onClosed: {
        visible = false;
        Qt.callLater(leave, () => finished());
    }

    onLayoutChanged: {
        lacking = layout === null ? "" : strips.lacking(layout);
        // Fewer places can be left by another program too.
        if (layout)
            place = Math.min(place, layout.widths.length - 1);
    }

    LayoutDraft {
        id: draft
        stored: StripLayouts.named(win.values, win.chosen)
        onElsewhereChanged: if (elsewhere !== "") win.note = ""
    }
    ShortcutList { id: shortcuts }
    ProgramList { id: installed }

    LayoutUse {
        id: putting
        property bool on
        property string workspace
        settings: win.settings
        strips: win.strips
        modes: win.modes
        programs: installed
        ahead: true
        onDone: (problem, started, missing) => win.note = problem || (missing.length > 0 ? missingWords(missing)
            : on && draft.changed ? qsTr("Workspace %1 has the layout as it was last saved.").arg(workspace)
            : on && !started && win.modes.of(workspace) !== "strip"
                ? qsTr("Workspace %1 is not in Strip. It has the layout once it is.").arg(workspace) : "")
    }

    ProgramChoice {
        id: programChoice
        // The number of the window that it was asked for, and what that is called.
        property int window
        property string called
        parentWindow: win
        title: qsTr("Program for window %1").arg(called)
        programs: installed.items
        onChosen: id => win.change(StripLayouts.given(win.layout, window, id))
    }
    StackPrograms {
        id: stackPrograms
        property int window
        parentWindow: win
        installed: installed.items
        known: win.known
        onChanged: stack => win.change(StripLayouts.given(win.layout, window, stack))
    }

    Connections {
        target: win.strips
        function onTold(workspace: string, layout: var) {
            if (!layout)
                win.note = qsTr("No windows stand in a strip on this workspace.");
            else
                win.leave(() => {
                    if (win.add(qsTr("Layout"), 1, layout))
                        win.note = win.strips.use(win.chosen, workspace);
                });
        }
    }

    Shortcut { sequences: [StandardKey.Close]; onActivated: win.leave(() => win.finished()) }
    Shortcut { sequences: [StandardKey.Save]; enabled: saveItem.enabled; onActivated: win.keep() }
    Shortcut { sequences: [StandardKey.Cancel]; onActivated: win.back() }
    Shortcut { sequences: [StandardKey.New]; enabled: newItem.enabled; onActivated: win.addNew() }
    Shortcut { sequence: "Ctrl+D"; enabled: copyItem.enabled; onActivated: win.copy() }
    Shortcut { sequence: "Ctrl+E"; enabled: splitItem.enabled; onActivated: win.split() }
    Shortcut { sequence: "Ctrl+J"; enabled: joinItem.enabled; onActivated: win.join() }
    Shortcut { sequence: "Ctrl+T"; enabled: stackItem.enabled; onActivated: win.toggleStack() }
    Shortcut { sequence: "F2"; enabled: renameItem.enabled; onActivated: renaming.ask(win.chosen) }
    Shortcut { sequence: "Ctrl+Delete"; enabled: deleteItem.enabled; onActivated: deleting.visible = true }

    AppMenu {
        id: layoutMenu
        title: qsTr("Layout")
        items: [newItem, openItem, copyItem, line, saveItem, undoItem, third, splitItem, joinItem, stackItem, other,
            renameItem, deleteItem, another, closeItem]
        readonly property MenuItem line: MenuItem { line: true }
        readonly property MenuItem other: MenuItem { line: true }
        readonly property MenuItem another: MenuItem { line: true }
        readonly property MenuItem third: MenuItem { line: true }
    }
    readonly property MenuItem closeItem: MenuItem {
        text: qsTr("Close")
        keys: "^W"
        onTriggered: win.leave(() => win.finished())
    }
    readonly property MenuItem saveItem: MenuItem {
        id: saveItem
        text: qsTr("Save")
        keys: "^S"
        enabled: win.unsaved
        onTriggered: win.keep()
    }
    readonly property MenuItem undoItem: MenuItem {
        id: undoItem
        text: qsTr("Undo changes")
        enabled: win.unsaved
        onTriggered: win.undo()
    }
    readonly property MenuItem newItem: MenuItem {
        id: newItem
        text: qsTr("New")
        keys: "^N"
        enabled: !win.full
        onTriggered: win.addNew()
    }
    readonly property MenuItem openItem: MenuItem {
        id: openItem
        text: qsTr("From the open windows")
        enabled: !win.full
        onTriggered: win.strips.read(win.here)
    }
    readonly property MenuItem copyItem: MenuItem {
        id: copyItem
        text: qsTr("Copy")
        keys: "^D"
        enabled: !win.full && win.layout !== null
        onTriggered: win.copy()
    }
    readonly property MenuItem splitItem: MenuItem {
        id: splitItem
        text: qsTr("Split")
        keys: "^E"
        enabled: win.layout !== null && StripLayouts.splits(win.layout, win.window)
        onTriggered: win.split()
    }
    readonly property MenuItem joinItem: MenuItem {
        id: joinItem
        text: qsTr("Join")
        keys: "^J"
        enabled: win.layout !== null && StripLayouts.joins(win.layout, win.window)
        onTriggered: win.join()
    }
    readonly property MenuItem stackItem: MenuItem {
        id: stackItem
        text: win.stack ? qsTr("Unstack") : qsTr("Stack")
        keys: "^T"
        enabled: win.layout !== null
        onTriggered: win.toggleStack()
    }
    readonly property MenuItem renameItem: MenuItem {
        id: renameItem
        text: qsTr("Rename...")
        keys: "F2"
        enabled: draft.stored !== null
        onTriggered: renaming.ask(win.chosen)
    }
    readonly property MenuItem deleteItem: MenuItem {
        id: deleteItem
        text: qsTr("Delete...")
        keys: "^Delete"
        enabled: draft.stored !== null
        onTriggered: deleting.visible = true
    }

    LayoutName {
        id: renaming
        parentWindow: win
        title: qsTr("Rename")
        // Its own name is no other's.
        layouts: ({ stripLayouts: win.layouts.filter(one => one.name !== win.chosen) })
        words: qsTr("Another name for \"%1\":").arg(Listing.shown(win.chosen))
        answer: qsTr("Rename")
        onNamed: name => {
            const before = win.chosen;
            if (name === before)
                return;
            // Chosen first, so that the list does not go to another one meanwhile.
            win.chosen = name;
            if (win.save(values => StripLayouts.renamed(values, before, name)))
                win.handKeys(before, name);
            else
                win.chosen = before;
        }
    }

    Question {
        id: leaving
        parentWindow: win
        title: qsTr("Not saved")
        text: qsTr("Save the changes to \"%1\"?").arg(Listing.shown(win.chosen))
        answer: qsTr("Save")
        other: qsTr("Don't save")
        onAnswered: if (win.keep()) win.next()
        onOthered: {
            win.undo();
            win.next();
        }
    }

    Question {
        id: deleting
        parentWindow: win
        title: qsTr("Delete")
        text: [qsTr("Delete the layout \"%1\"?").arg(Listing.shown(win.chosen)),
            win.users.length === 0 ? "" : win.users.length === 1
                ? qsTr("Workspace %1 uses it, and its windows get equal widths.").arg(win.users[0])
                : qsTr("Workspaces %1 use it, and their windows get equal widths.").arg(win.users.join(", ")),
            win.keysOf.length === 0 ? "" : qsTr("Its key %1 goes too.").arg(ShortcutRules.spoken(win.keysOf[0])),
            draft.changed ? qsTr("The changes that are not saved go too.") : ""
        ].filter(part => part !== "").join(" ")
        answer: qsTr("Delete")
        onAnswered: {
            const name = win.chosen, place = win.layouts.findIndex(one => one.name === name);
            const next = win.layouts[place + 1] ?? win.layouts[place - 1];
            if (win.save(values => StripLayouts.removed(values, name))) {
                win.show(next?.name ?? "");
                win.handKeys(name, "");
            }
        }
    }

    component PushFor: Button {
        required property MenuItem item
        text: item.text
        enabled: item.enabled
        pixels: win.pixels
        onClicked: item.triggered()
    }

    LeastHeight {
        id: page
        anchors.fill: parent
        least: (win.narrow ? listHeight : 0) + Theme.fontSize * 38.5
        // Of the list with its buttons, where it stands above.
        readonly property real listHeight: win.pixels.snap(Theme.fontSize * 18)

        LayoutList {
            id: list
            objectName: "list"
            width: win.narrow ? parent.width : win.pixels.snap(Theme.fontSize * 19.5)
            height: foot.y
            focus: true
            layouts: win.layouts
            chosen: win.chosen
            changed: win.unsaved
            desk: win.settings.colours.desk
            pixels: win.pixels
            onPicked: name => { if (name !== win.chosen) win.leave(() => win.choose(name)); }

            Label {
                x: 18
                y: 14
                visible: win.layouts.length === 0
                text: qsTr("No layouts yet.")
            }
        }
        ScrollBar {
            x: list.width - width - 5 - (win.narrow ? page.barRoom : 0)
            y: 5
            height: list.height - 10
            overlay: true
            flickable: list
            pixels: win.pixels
        }

        Item {
            id: foot
            y: win.pixels.snap((win.narrow ? page.listHeight : parent.height) - height)
            width: list.width
            height: 3 * open.height + 14 + 2 * 8 + 14
            Rectangle { width: parent.width; height: win.pixels.line; color: Theme.ink }
            PushFor { id: open; objectName: "open"; x: 14; y: 14; width: parent.width - 28; item: win.openItem }
            Grid {
                x: 14
                y: open.y + open.height + 8
                columns: 2
                spacing: 8
                readonly property real part: win.pixels.snap((parent.width - 28 - spacing) / 2)
                PushFor { objectName: "new"; width: parent.part; item: win.newItem }
                PushFor { objectName: "copy"; width: parent.part; item: win.copyItem }
                PushFor { objectName: "rename"; width: parent.part; item: win.renameItem }
                PushFor { objectName: "delete"; width: parent.part; text: qsTr("Delete"); item: win.deleteItem }
            }
        }
        Rectangle {
            id: divider
            x: win.narrow ? 0 : list.width
            y: win.narrow ? page.listHeight : 0
            width: win.narrow ? parent.width : win.pixels.line
            height: win.narrow ? win.pixels.line : parent.height
            color: Theme.ink
        }

        Item {
            id: side
            x: win.narrow ? 0 : divider.x + divider.width
            y: win.narrow ? divider.y + divider.height : 0
            width: parent.width - x
            height: parent.height - y
            visible: win.layout !== null

            Label {
                id: heading
                x: 20
                y: win.pixels.snap(saving.y + (saving.height - height) / 2)
                width: Math.min(implicitWidth, undoing.x - x - 14 - (mark.visible ? mark.width + 12 : 0))
                text: Listing.shown(win.chosen)
                elide: Text.ElideMiddle
                font.bold: true
                font.pixelSize: Math.round(Theme.fontSize * 1.2)
            }
            SelectionFill {
                id: mark
                objectName: "mark"
                visible: win.unsaved
                x: win.pixels.snap(heading.x + heading.width + 12)
                y: win.pixels.snap(saving.y + (saving.height - height) / 2)
                width: win.pixels.snap(marked.implicitWidth + 12)
                height: win.pixels.snap(Theme.fontSize + 8)
                radius: Theme.corner / 2
                pixels: win.pixels
                Label {
                    id: marked
                    anchors.centerIn: parent
                    text: qsTr("Not saved")
                    color: Theme.accentInk
                }
            }
            PushFor {
                id: undoing
                objectName: "undo"
                x: win.pixels.snap(saving.x - width - 14)
                y: saving.y
                item: win.undoItem
            }
            PushFor {
                id: saving
                objectName: "save"
                x: win.pixels.snap(closing.x - side.x - width - 14)
                y: 14
                primary: win.unsaved
                item: win.saveItem
            }

            WidthsEditor {
                id: editor
                objectName: "editor"
                x: 20
                y: win.pixels.snap(saving.y + saving.height + 14)
                width: win.pixels.snap(parent.width - 40)
                height: win.pixels.snap(programRow.y - 10 - y)
                layout: win.trying ?? win.layout ?? { widths: [] }
                programs: win.programs
                stacks: win.stacks
                chosen: win.window
                onPicked: window => win.pick(win.windows[window].place, win.windows[window].row)
                onAsked: win.askPrograms()
                onTurned: (window, front) => win.change(StripLayouts.given(win.layout, window,
                    { programs: win.windows[window].stack.programs, front: front }))
                desk: win.settings.colours.desk
                pixels: win.pixels
                onTried: layout => win.trying = layout
                onWanted: layout => win.change(layout)
            }
            ProgramRow {
                id: programRow
                objectName: "programRow"
                x: 20
                y: win.pixels.snap(scroll.y - 10 - height)
                width: win.pixels.snap(parent.width - 40)
                height: implicitHeight
                place: win.windows[win.window]?.place ?? 0
                called: win.windows[win.window]?.name ?? ""
                count: win.layout?.widths.length ?? 1
                splits: splitItem.enabled
                joins: joinItem.enabled
                program: win.programs[win.window] ?? null
                stack: win.stack
                pixels: win.pixels
                onAsked: win.askPrograms()
                onSplit: win.split()
                onJoined: win.join()
                onStacked: win.toggleStack()
                onMoved: by => win.movePlace(by)
                onDeleted: win.movePlace(0)
            }
            // Many places have more rows of numbers than a small window has room for under the picture.
            Flickable {
                id: scroll
                x: 20
                y: win.pixels.snap(words.y - 12 - height)
                width: parent.width - 40
                height: Math.min(numbers.height,
                    words.y - 12 - (saving.y + saving.height + 14 + 80 + 10 + programRow.height + 10))
                contentWidth: width
                contentHeight: numbers.height
                acceptedButtons: Qt.NoButton
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                onContentHeightChanged: returnToBounds()

                // What Tab goes to comes into view.
                readonly property Item focused: Window.activeFocusItem
                onFocusedChanged: Qt.callLater(follow)
                function follow() {
                    if (Places.within(focused, numbers))
                        contentY = Places.shownAt(focused, scroll, 6);
                }

                WidthsRow {
                    id: numbers
                    objectName: "numbers"
                    width: parent.width - 16 // for the scroll bar
                    layout: win.layout ?? { widths: [] }
                    shown: win.trying ?? layout
                    chosen: win.window
                    pixels: win.pixels
                    onTried: layout => win.trying = layout
                    onWanted: layout => win.change(layout)
                }
            }
            ScrollBar {
                x: scroll.x + scroll.width - width - (page.barRoom > 0 ? 4 : 0)
                y: scroll.y
                height: scroll.height
                overlay: true
                flickable: scroll
                pixels: win.pixels
            }
            Label {
                id: words
                objectName: "words"
                x: 20
                y: win.pixels.snap(keyLine.y - 8 - height)
                width: parent.width - 40
                height: Math.max(Theme.fontSize * 2.8, implicitHeight)
                verticalAlignment: Text.AlignVCenter
                wrapMode: Text.Wrap
                text: win.note || (numbers.typing >= 0
                    ? qsTr("From %1 to %2. Return keeps it, Escape puts %3 back.").arg(numbers.limits.least)
                        .arg(numbers.limits.most).arg(numbers.limits.was)
                    : draft.elsewhere || win.lacking
                    || (!win.stack ? qsTr("Windows fill the places from the left, and each place from the top. More "
                            + "begin again with place 1, and the strip scrolls.")
                        : win.stack.programs.length === 0 ? qsTr("The first window that comes here begins the stack. "
                            + "What you open while it is in use joins it.")
                        : qsTr("Use starts these programs as one stack. In the picture Alt+H and Alt+L bring the one "
                            + "before or after to the front.")))
                readonly property string warning: draft.elsewhere || win.lacking
                color: warning !== "" && (win.note === warning || !win.note && numbers.typing < 0) ? Theme.warning
                    : Theme.ink
            }
            Row {
                id: keyLine
                x: 20
                y: win.pixels.snap(edge.y - 14 - height)
                spacing: 10
                Label {
                    height: keys.height
                    verticalAlignment: Text.AlignVCenter
                    text: qsTr("Key")
                }
                Label {
                    objectName: "key"
                    height: keys.height
                    verticalAlignment: Text.AlignVCenter
                    font.bold: win.keysOf.length > 0
                    text: win.keysOf.map(one => ShortcutRules.spoken(one)).join("   ") || qsTr("None")
                }
                Button {
                    id: keys
                    objectName: "keys"
                    text: win.keysOf.length > 0 ? qsTr("Change the key...") : qsTr("Set a key...")
                    pixels: win.pixels
                    onClicked: Quickshell.execDetached(["mgem-shortcuts", "--layout", win.chosen])
                }
            }
            Rectangle {
                id: edge
                y: win.pixels.snap(parent.height - uses.height - 2 * 14)
                width: parent.width
                height: win.pixels.line
                color: Theme.ink
            }
            Flow {
                id: uses
                x: 20
                width: parent.width - 40
                y: win.pixels.snap(edge.y + 14)
                spacing: 6
                Label {
                    height: keys.height
                    verticalAlignment: Text.AlignVCenter
                    rightPadding: 4
                    text: qsTr("Use on workspace")
                }
                Repeater {
                    model: 9
                    Button {
                        required property int index
                        readonly property string workspace: String(index + 1)
                        objectName: "use" + workspace
                        text: workspace
                        checked: win.users.includes(workspace)
                        enabled: draft.stored !== null
                        pixels: win.pixels
                        Accessible.name: qsTr("Use on workspace %1").arg(workspace)
                        onClicked: win.use(workspace)
                    }
                }
            }
        }

        Column {
            visible: win.layout === null
            x: side.x + 40
            y: win.pixels.snap(side.y + side.height * 0.25)
            width: parent.width - x - 40
            spacing: 16
            Label {
                width: parent.width
                wrapMode: Text.Wrap
                font.bold: true
                text: qsTr("A layout is a name and the widths of windows in Strip.")
            }
            Label {
                objectName: "beginning"
                width: parent.width
                wrapMode: Text.Wrap
                text: win.note || qsTr("Give the windows of a strip the widths you like, then take them over from there. "
                    + "Or begin with a new one; no window has to be open.")
            }
            Row {
                spacing: 14
                PushFor { primary: true; item: win.openItem }
                PushFor { text: qsTr("New layout"); item: win.newItem }
            }
        }

        // It is there without a layout too: a window without a title bar has no cross.
        PushFor {
            id: closing
            objectName: "close"
            x: win.pixels.snap(side.x + side.width - width - 21)
            y: side.y + saving.y
            item: win.closeItem
        }
    }
}
