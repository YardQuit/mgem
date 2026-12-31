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
    program for each window. A change is saved at once, and the windows of the workspaces that use the layout follow.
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
    readonly property var layout: StripLayouts.named(values, chosen)
    /*! The widths while a border is dragged or a number typed, or null. */
    property var trying: null
    /*! What came of the last wish. */
    property string note: ""

    /*! The place whose program can be changed, from 0. */
    property int place: 0
    /*!
        What is known of the program of each place, null for none: its \c name, \c icon and \c picture, and whether it
        is \c missing here.
    */
    readonly property var programs: layout === null ? [] : StripLayouts.programsOf(layout).map(id => {
        if (id === "")
            return null;
        const known = installed.loaded ? installed.known(id) : null;
        return known ?? { name: Listing.shown(id), icon: "", picture: "", missing: installed.loaded };
    })

    readonly property bool full: layouts.length >= StripLayouts.most
    readonly property var keysOf: ShortcutRules.keysOf(shortcuts.saved, StripLayouts.command(chosen))
    readonly property var users: StripLayouts.workspacesOf(values, chosen)

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [layoutMenu]

    // It begins with the one that is in use where the window opens. Hyprland tells of that a moment later.
    property bool begun: false
    readonly property string here: modes.workspace
    // Asked once, as the window opens.
    property string lacking
    onHereChanged: begin()
    Component.onCompleted: {
        lacking = strips.lacking();
        choose(layouts[0]?.name ?? "");
        begin();
    }

    function begin() {
        const used = StripLayouts.usedOn(values, here);
        if (!begun && used)
            choose(used.name);
        begun = begun || here !== "";
    }

    // Another program can have taken the chosen one away. What `layout` says of it can still be from before.
    onLayoutsChanged: if (!StripLayouts.named(values, chosen)) choose(layouts[0]?.name ?? "")

    function choose(name: string) {
        numbers.undo();
        trying = null;
        note = "";
        place = 0;
        chosen = name;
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

    function setWidths(widths: var) {
        if (layout && String(widths) !== String(layout.widths))
            save(values => StripLayouts.edited(values, chosen, widths));
        trying = null;
    }

    function setProgram(id: string) {
        if (layout)
            save(values => StripLayouts.given(values, chosen, place, id));
    }

    // Moves the chosen place, with its width and its program, or takes it away with 0.
    function movePlace(by: int) {
        const order = layout.widths.map((_, at) => at).filter(at => at !== place);
        if (by !== 0)
            order.splice(place + by, 0, place);
        if (save(values => StripLayouts.arranged(values, chosen, order)))
            place = by !== 0 ? place + by : Math.min(place, order.length - 1);
    }

    // Makes a layout with a free name, as StripLayouts.freeName finds it.
    function add(base: string, from: int, widths: var, programs: var): bool {
        let name = "";
        const done = save(values => {
            name = StripLayouts.freeName(values, base, from);
            return StripLayouts.added(values, name, widths, programs);
        });
        if (done)
            show(name);
        return done;
    }

    function addNew() {
        add(qsTr("Layout"), 1, StripLayouts.equal(2));
    }

    function copy() {
        add(chosen, 2, layout.widths, layout.programs);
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
            finished();
        else if (!numbers.undo())
            trying = null;
    }

    // Whether the list stands above the chosen layout, for want of room beside it.
    readonly property bool narrow: page.width < Theme.fontSize * 48

    title: qsTr("Layouts")
    flickable: page
    implicitWidth: Math.min(Theme.fontSize * 64, room.width)
    implicitHeight: Math.min(Theme.fontSize * 41, room.height)
    least: Qt.size(Math.min(implicitWidth, Theme.fontSize * 56), Math.min(implicitHeight, Theme.fontSize * 36))
    onCloseRequested: finished()
    onClosed: finished()

    // Fewer places can be left by another program too.
    onLayoutChanged: if (layout) place = Math.min(place, layout.widths.length - 1)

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
            : on && !started && win.modes.of(workspace) !== "strip"
                ? qsTr("Workspace %1 is not in Strip. It has the layout once it is.").arg(workspace) : "")
    }

    ProgramChoice {
        id: programChoice
        parentWindow: win
        programs: installed.items
        current: win.layout ? StripLayouts.programsOf(win.layout)[win.place] ?? "" : ""
        onChosen: id => win.setProgram(id)
    }

    Connections {
        target: win.strips
        function onTold(workspace: string, widths: var) {
            if (!widths)
                win.note = qsTr("No windows stand in a strip on this workspace.");
            else if (win.add(qsTr("Layout"), 1, widths))
                win.note = win.strips.use(win.chosen, workspace);
        }
    }

    Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }
    Shortcut { sequences: [StandardKey.Cancel]; onActivated: win.back() }
    Shortcut { sequences: [StandardKey.New]; enabled: newItem.enabled; onActivated: win.addNew() }
    Shortcut { sequence: "Ctrl+D"; enabled: copyItem.enabled; onActivated: win.copy() }
    Shortcut { sequence: "F2"; enabled: renameItem.enabled; onActivated: renaming.ask(win.chosen) }
    Shortcut { sequence: "Ctrl+Delete"; enabled: deleteItem.enabled; onActivated: deleting.visible = true }

    AppMenu {
        id: layoutMenu
        title: qsTr("Layout")
        items: [newItem, openItem, copyItem, line, renameItem, deleteItem, another, close]
        readonly property MenuItem line: MenuItem { line: true }
        readonly property MenuItem another: MenuItem { line: true }
        readonly property MenuItem close: MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.finished() }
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
    readonly property MenuItem renameItem: MenuItem {
        id: renameItem
        text: qsTr("Rename...")
        keys: "F2"
        enabled: win.layout !== null
        onTriggered: renaming.ask(win.chosen)
    }
    readonly property MenuItem deleteItem: MenuItem {
        id: deleteItem
        text: qsTr("Delete...")
        keys: "^Delete"
        enabled: win.layout !== null
        onTriggered: deleting.visible = true
    }

    LayoutName {
        id: renaming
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
        id: deleting
        title: qsTr("Delete")
        text: [qsTr("Delete the layout \"%1\"?").arg(Listing.shown(win.chosen)),
            win.users.length === 0 ? "" : win.users.length === 1
                ? qsTr("Workspace %1 uses it, and its windows get equal widths.").arg(win.users[0])
                : qsTr("Workspaces %1 use it, and their windows get equal widths.").arg(win.users.join(", ")),
            win.keysOf.length === 0 ? "" : qsTr("Its key %1 goes too.").arg(ShortcutRules.spoken(win.keysOf[0]))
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
        least: (win.narrow ? listHeight : 0) + Theme.fontSize * 33.5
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
            desk: win.settings.colours.desk
            pixels: win.pixels
            onPicked: name => win.choose(name)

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
            height: 2 * open.height + 14 + 8 + 14
            Rectangle { width: parent.width; height: win.pixels.line; color: Theme.ink }
            PushFor { id: open; objectName: "open"; x: 14; y: 14; width: parent.width - 28; item: win.openItem }
            Row {
                x: 14
                y: open.y + open.height + 8
                spacing: 8
                readonly property real part: win.pixels.snap((parent.width - 28 - 2 * spacing) / 3)
                PushFor { objectName: "new"; width: parent.part; item: win.newItem }
                PushFor { objectName: "copy"; width: parent.part; item: win.copyItem }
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
                x: 20
                y: win.pixels.snap(rename.y + (rename.height - height) / 2)
                width: rename.x - x - 14
                text: Listing.shown(win.chosen)
                elide: Text.ElideMiddle
                font.bold: true
                font.pixelSize: Math.round(Theme.fontSize * 1.2)
            }
            PushFor {
                id: rename
                objectName: "rename"
                x: win.pixels.snap(parent.width - width - 18)
                y: 14
                item: win.renameItem
            }

            WidthsEditor {
                id: editor
                objectName: "editor"
                x: 20
                y: win.pixels.snap(rename.y + rename.height + 14)
                width: win.pixels.snap(parent.width - 40)
                height: win.pixels.snap(programRow.y - 10 - y)
                widths: win.trying ?? win.layout?.widths ?? []
                programs: win.programs
                chosen: win.place
                onPicked: place => win.place = place
                onAsked: programChoice.ask()
                desk: win.settings.colours.desk
                pixels: win.pixels
                onTried: widths => win.trying = widths
                onWanted: widths => win.setWidths(widths)
            }
            ProgramRow {
                id: programRow
                objectName: "programRow"
                x: 20
                y: win.pixels.snap(scroll.y - 10 - height)
                width: win.pixels.snap(parent.width - 40)
                height: implicitHeight
                place: win.place
                count: win.layout?.widths.length ?? 1
                program: win.programs[win.place] ?? null
                pixels: win.pixels
                onAsked: programChoice.ask()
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
                    words.y - 12 - (rename.y + rename.height + 14 + 80 + 10 + programRow.height + 10))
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
                    saved: win.layout?.widths ?? []
                    widths: win.trying ?? saved
                    pixels: win.pixels
                    onTried: widths => win.trying = widths
                    onWanted: widths => win.setWidths(widths)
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
                    ? qsTr("From %1 to %2. Return keeps it, Escape puts %3 back.").arg(StripLayouts.least)
                        .arg(StripLayouts.largest(numbers.saved)).arg(numbers.saved[numbers.typing] ?? "")
                    : win.lacking || qsTr("Fewer windows share the screen by these widths. More begin again with place 1, "
                        + "and the strip scrolls."))
                color: win.lacking !== "" && (win.note === win.lacking || !win.note && numbers.typing < 0) ? Theme.warning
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
    }
}
