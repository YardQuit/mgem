// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Capture
import Mgem.Files
import Mgem.Toolkit
import "FileTypes.js" as FileTypes
import "Words.js" as Words

/*!
    A window to choose files or a folder in, to open them or to save something there.

    Where another program asks, \l asker, the window comes up by itself, while the person may type or click at something
    else. Then it takes nothing but Escape and the right button, which leave it, until the hands have been still for a
    second while it has the keyboard, and no click before the pointer has moved in it. Both begin anew when another
    window has had the keyboard. As long as nothing in it was clicked, Return only goes to the button that answers, and
    Space presses that after a second without a key. Return is what one presses again where a command does not answer.
*/
FrameWindow {
    id: win

    // It can be made larger, and without a window that it belongs to it would be laid out as a program's own.
    required parentWindow

    /*! The folder that is shown, as a URI. */
    property string folder: places.known.home
    /*! What is chosen: a file to "open", a "folder", the name of a file to "save", or a folder to put files "into". */
    property string way: "open"
    /*! Whether a name can be typed, for a file that need not be there. */
    readonly property bool saving: way === "save"
    /*! Whether several files or folders can be chosen. */
    property bool several: false

    /*! Whether what is saved takes the place of no file: the name that is proposed is then one that the shown folder
        does not have. A name that was typed or chosen stays. */
    property bool keeps: false
    // The name that was asked for, and the one that was last put in the box for it.
    property string asked
    property string offered

    /*! What the program is called that asks, or empty for one of MGEM's own. Before a file is replaced the person is
        asked here for others; MGEM's own programs do that themselves, when they write. */
    property string asker
    /*! Whether the person has chosen that the keyboard goes to the window under the pointer, as Guard wants to know. */
    property bool keyboardFollows: false
    /*! What that program calls what is asked, or empty. It is said as its words, apart from the window's own. */
    property string calling
    /*! The names of the files that go "into" a folder. */
    property var names: []
    /*! The types of files that can be shown, as FileTypes has them, each with a \c name, and the place of the one in
        use. The last can be the window's \c own and none that was asked for. */
    property var types: []
    property int type: 0
    /*! What more there is to choose, each with a \c label and its \c options, or none for a yes or no. */
    property var choices: []
    /*! For each choice the place of its option, with 1 for yes. */
    property var options: []

    /*! What was chosen, as URIs. Of files that go "into" a folder it is the folder. */
    property var uris: []
    /*! For another program where each of \l uris led when that was answered, as FileFacts has it in \c real. */
    property var reals: []
    /*! Something was chosen, \a uri or, with \l several, all of \l uris. */
    signal chosen(uri: string)

    /*! Asks for a file to open, first in \a where, a folder, or in the home folder when that is empty. */
    function open(where: string) {
        way = "open";
        start(where);
        begin();
    }

    /*! Asks for a folder, or for one to put the files with the \l names into. */
    function openFolder(where: string) {
        way = names.length > 0 ? "into" : "folder";
        start(where);
        begin();
    }

    /*! Asks where to save something. The name is \a name at first. */
    function save(where: string, name: string) {
        way = "save";
        foot.box.text = asked = offered = name;
        start(where);
        begin();
    }

    function start(where: string) {
        problem = "";
        pathing = false;
        go(where || places.known.home);
        visible = true;
        // It can be open already, under another window. Before it was ever shown there is none.
        grid.Window.window?.requestActivate();
        hands.anew();
    }

    function enterName() {
        foot.box.takeFocus();
        foot.box.select(Listing.stemLength({ name: foot.box.text, folder: false }));
    }

    // Gives the keyboard to what is used first.
    function begin() {
        if (!awake)
            guard.forceActiveFocus();
        else if (pathing)
            foot.box.takeFocus();
        else if (saving)
            enterName();
        else
            grid.forceActiveFocus();
    }

    function go(uri: string) {
        // A folder that is shown already is not read again.
        if (uri === "" || visible && uri === folder)
            return;
        problem = "";
        pathing = false;
        facts.drop();
        // Nothing of the folder before may be chosen in this one.
        sifter.stop();
        grid.show([], []);
        folder = uri;
    }

    // A place was chosen, after which one goes on among the files.
    function visit(uri: string) {
        go(uri);
        if (!saving || foot.button.activeFocus)
            begin();
    }

    // Gives these addresses, of which facts has just told the list found.
    function give(given: var, found: var) {
        visible = false;
        uris = given;
        reals = found.map(one => one.real);
        chosen(given[0]);
    }

    // Gives files or folders that were chosen, for another program after one more look: a link can have been turned.
    function hand(given: var) {
        if (asker === "") {
            give(given, []);
            return;
        }
        facts.ask(given, found => {
            const wrong = found.find(one => way === "open" ? !["file", "link"].includes(one.found)
                : one.found !== "folder");
            if (wrong)
                refuse(wrong.found);
            else if (stays(given, found))
                give(given, found);
        });
    }

    // Whether these still lead where the window said. If not, it says where one of them leads now, and waits for a
    // new answer.
    function stays(given: var, found: var): bool {
        const turned = asker === "" ? [] : found.filter((one, place) => trail.turned(given[place], one));
        if (turned.length === 0)
            return true;
        const one = outermost(turned);
        trail.keep(given, found);
        // The place first: a long name could push it out of the line.
        problem = trail.again = Listing.fill(qsTr("%1 is where \"%2\" leads. Answer again if that is right."),
            led(one, 0.5), Words.quoted(Listing.shown(Listing.nameOf(given[found.indexOf(one)]))));
        // Not with the second click of two.
        hands.anew();
        return false;
    }

    /*! Shows another type of files. */
    function showType(place: int) {
        type = place;
        sifter.begin();
    }

    // An address as it is shown.
    function place(uri: string): string {
        return Listing.titleOf(uri, places.known.home).replace(/\/$/, "");
    }

    // Where something leads of which facts has told, as it is shown at the bottom in this part of a line.
    function led(found: var, part: real): string {
        return Words.shortened(place(found.place), text => foot.fits(text, part));
    }

    // The one of several to name: one that leads out of the folder that is shown, or else the first.
    function outermost(found: var): var {
        const around = trail.known[folder]?.real ?? folder;
        return found.find(one => !Listing.within(one.real, around)) ?? found[0];
    }

    // What is said where no file can be seen.
    function emptiness(): string {
        if (reader.error !== "")
            return Listing.fill(qsTr("Cannot be read: %1."), reader.error);
        if (!grid.ready)
            return slow.running ? "" : qsTr("Reading...");
        return grid.count > 0 ? "" : reader.items.length > 0 ? qsTr("There is nothing of this type here.")
            : qsTr("There is nothing here.");
    }

    // What is said beside the buttons: where a link leads before all else, as that can change the answer.
    function note(): string {
        const other = problem || advice(), said = problem !== "" && problem === trail.again;
        const link = said ? "" : linked(other ? 0.5 : 0.9);
        return link && other ? link + ". " + other : link || other || choice();
    }

    // Says it when what would be given, or the folder that is shown, is reached through a link, for a program. Where it
    // leads takes this part of a line.
    function linked(part: real): string {
        const all = trail.meant;
        const away = all.map(uri => trail.known[uri]).filter(one => one?.away);
        if (away.length === 0)
            return "";
        return all.length === 1 ? Listing.fill(qsTr("A link to %1"), led(away[0], part))
            : Listing.fill(qsTr("%1 chosen, %2 of them by links, one to %3"), all.length, away.length,
                led(outermost(away), part));
    }

    // What the person has to do or to know.
    function advice(): string {
        if (facts.busy && !slowFacts.running)
            return qsTr("Looking...");
        if (!awake && guard.disturbed)
            return qsTr("Keep your hands still for a second first.");
        if (guard.refused)
            return qsTr("Move the pointer first, or tap somewhere else.");
        if (armed)
            return qsTr("Wait a second and press Space.");
        if (saving && asker !== "" && foot.box.text.trim().replace(/^.*\//, "").startsWith("."))
            return qsTr("The name begins with a dot, so the file will be hidden.");
        return "";
    }

    // What is chosen.
    function choice(): string {
        const among = way === "open" ? files : folders;
        if (several && among.length > (way === "open" ? 0 : 1))
            return Listing.fill(qsTr("%1 chosen"), among.length);
        return way === "folder" || way === "into" ? Listing.titleOf(target, places.known.home) : "";
    }

    // Whether there is something to answer with.
    function answerable(): bool {
        if (facts.busy)
            return false;
        if (saving || pathing)
            return foot.box.text.trim() !== "";
        return way === "open" ? grid.chosen.length > 0 : !reader.loading && reader.error === "";
    }

    // What was wrong with the last answer.
    property string problem
    // One goes on where it can be put right, and not on the button.
    onProblemChanged: {
        if (problem !== "" && foot.button.activeFocus)
            begin();
    }

    // A file was opened by a click or Return.
    function pick(item: var) {
        if (item.folder)
            go(item.uri);
        else if (way === "open" || way === "save")
            answer();
    }

    // What the button at the right does.
    function finish() {
        // Also when a program for people who cannot see the screen presses the button.
        if (asker !== "" && !guard.open)
            return;
        problem = "";
        armed = false;
        const typed = foot.label !== "" ? foot.box.text.trim() : "";
        if (pathing && typed !== "")
            look(Listing.resolved(folder, typed, places.known.home), "");
        else if (saving && grid.selected && foot.box.text === grid.selected.name)
            // The very one that was chosen, however its name is spelled.
            grid.selected.folder ? visit(grid.selected.uri) : look(grid.selected.uri, "");
        else if (saving && typed !== "")
            look(Listing.resolved(folder, typed, places.known.home), "");
        else if (way === "open" && grid.selected?.folder)
            visit(grid.selected.uri);
        else if (way === "open" && files.length > 0) {
            problem = files.map(Listing.unreadable).find(why => why !== "") ?? "";
            if (problem === "")
                hand(files.map(item => item.uri));
        } else if (way === "folder")
            hand(folders.length > 0 ? folders.map(item => item.uri) : [folder]);
        else if (way === "into") {
            const into = target;
            // Whether something can be written in it is asked with a name that no file has.
            facts.ask([into, into + "/%0A"], ([found, inside]) => {
                if (inside.found !== "free")
                    refuse(inside.found);
                else if (stays([into], [found]))
                    give([into], [found]);
            });
        }
    }

    // Goes on with a file or folder whose name was typed. A file that leads to agreed may be replaced.
    function look(uri: string, agreed: string) {
        // Not always the one that is shown: the name can be a path.
        const around = Listing.parentOf(uri);
        facts.ask([uri, around], ([found, above]) => {
            const there = ["file", "link"].includes(found.found);
            if (found.found === "folder") {
                pathing = false;
                go(uri);
                begin();
            } else if (!(there && (saving || way === "open")) && !(saving && found.found === "free"))
                refuse(found.found);
            else if (!(saving ? stays([around], [above]) : stays([uri], [found])))
                return;
            else if (saving && there && asker !== "" && found.real !== agreed)
                replace(uri, found);
            else
                give([uri], [found]);
        });
    }

    function refuse(found: string) {
        const words = { closed: qsTr("You cannot write in this folder."), other: qsTr("That is no file."),
            nowhere: qsTr("There is no such folder."),
            free: way === "open" ? qsTr("There is no such file.") : qsTr("There is no such folder.") };
        problem = words[found] ?? qsTr("That is no folder.");
    }

    // Asks before a file is replaced, of which facts has told found.
    function replace(uri: string, found: var) {
        over.uri = uri;
        over.found = found;
        over.visible = true;
    }

    // Whether the window takes keys, and whether something in it was clicked since it does.
    readonly property bool awake: asker === "" || hands.over
    property bool heeded: false
    onAwakeChanged: {
        heeded = armed = false;
        if (visible)
            begin();
    }
    // Whether the keys alone are not enough to answer at once.
    readonly property bool wary: asker !== "" && !heeded
    // Whether Space answers, once it has rested.
    property bool armed: false

    // The button was used, or Return where it means the same.
    function answer() {
        if (wary)
            arm();
        else
            finish();
    }

    function arm() {
        armed = true;
        foot.button.forceActiveFocus();
        rest.restart();
    }

    Timer { id: rest; interval: hands.interval }

    StillHands { id: hands; objectName: "hands" }

    // Whether a question of the window's own is open. Qt calls the window behind it active too, so the second does not
    // begin anew by the keyboard when it closes.
    readonly property bool questioned: changes.asking || over.visible
    onQuestionedChanged: if (!questioned) hands.anew()

    readonly property var files: grid.chosen.filter(item => !item.folder)
    readonly property var folders: grid.chosen.filter(item => item.folder)
    // The folder that is given: the one that is selected, or else the one that is shown.
    readonly property string target: grid.selected?.folder ? grid.selected.uri : folder

    // Whether a path is typed to open.
    property bool pathing: false
    // Whether the places are at the side.
    readonly property bool wide: width >= Theme.fontSize * 43

    /*! Whether the window has the keyboard. */
    readonly property bool active: grid.Window.active
    /*! What the window is called and how large it is when nobody wants it otherwise. */
    readonly property string usualTitle: saving ? qsTr("Save as") : way === "into" ? qsTr("Save") : way === "folder"
        ? qsTr("Choose a folder") : qsTr("Open")
    readonly property size usualSize: Qt.size(740, 520 + foot.further)

    title: usualTitle
    form: Frame.Accessory
    resizable: true
    visible: false
    implicitWidth: usualSize.width
    implicitHeight: Math.min(room.height, usualSize.height)
    minimumSize: Qt.size(420, 420)
    onCloseRequested: visible = false
    // Closed from outside, such as by a key of the desktop.
    onClosed: visible = false
    onVisibleChanged: {
        if (!visible) {
            over.visible = false;
            facts.drop();
        }
    }

    paged: grid

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: win.visible = false }
    Shortcut { sequence: "Alt+Up"; enabled: win.awake; onActivated: win.go(Listing.parentOf(win.folder)) }
    Shortcut { sequence: "Backspace"; enabled: grid.activeFocus; onActivated: win.go(Listing.parentOf(win.folder)) }
    Shortcut { sequence: "Ctrl+H"; enabled: win.awake; onActivated: reader.hidden = !reader.hidden }
    Shortcut {
        sequence: "Ctrl+Shift+N"
        enabled: win.awake && making.wanted
        onActivated: changes.newFolder(win.folder)
    }
    Shortcut {
        sequence: "Ctrl+L"
        enabled: win.awake
        onActivated: {
            if (!win.saving) {
                foot.box.text = Listing.pathOf(win.folder).replace(/\/?$/, "/");
                win.pathing = true;
            }
            foot.box.takeFocus();
            foot.box.select(foot.box.text.length);
        }
    }

    PlaceList {
        id: places
        folder: win.folder
        active: win.visible
        onOpened: uri => win.visit(uri)
        onTold: text => win.problem = text
    }

    FileFacts { id: facts }

    // Follows what would be given and the folder that is shown, for a program: by a link it can lead to something that
    // nobody would give away, or to where nobody would save.
    FileFacts {
        id: trail
        // What would be given, or the folder that it would be in.
        readonly property var meant: {
            const marked = win.way === "open" ? win.files : win.way === "folder" ? win.folders : [];
            return marked.length > 0 ? marked.map(item => item.uri) : [win.way === "into" ? win.target : win.folder];
        }
        readonly property var uris: win.asker === "" || !win.visible ? [] : [win.folder, ...meant]
        // The same ones are not looked at again when the folder is read anew.
        readonly property string all: uris.join("\n")
        // What was told of each, by its address, and since when.
        property var known: ({})
        // What was said last when something had turned, which tells where it leads.
        property string again

        function keep(given: var, found: var) {
            const all = Object.assign({}, known);
            given.forEach((uri, place) => all[uri] = Object.assign({ since: Date.now() }, found[place]));
            known = all;
        }

        // Whether the person could read where a link leads.
        function read(one: var): bool {
            return !!one && Date.now() - one.since >= hands.interval;
        }

        // Whether an address leads elsewhere than was told, or by a link that there was no time to read of. Of what
        // lies in a folder it is enough when that was told of the folder.
        function turned(uri: string, now: var): bool {
            const one = known[uri], above = known[Listing.parentOf(uri)];
            if (!now.away)
                return !!one && one.real !== now.real;
            return !(read(one) && one.real === now.real)
                && !(read(above) && now.real === above.real.replace(/\/$/, "") + uri.slice(uri.lastIndexOf("/")));
        }

        onAllChanged: {
            const wanted = new Set(uris), still = {};
            for (const uri in known)
                if (wanted.has(uri))
                    still[uri] = known[uri];
            known = still;
            const asked = [...wanted].filter(uri => !still[uri]);
            if (asked.length === 0)
                drop();
            else
                ask(asked, found => keep(asked, found));
        }
    }

    Changes {
        id: changes
        parentWindow: win
        onTold: reason => win.problem = reason
        onMade: uris => win.visit(uris[0])
    }

    FolderReader {
        id: reader
        // Nothing is read while the window is not shown.
        folder: win.visible ? win.folder : ""
        places: places.known.icons
        onLoaded: {
            if (win.saving && win.keeps && foot.box.text === win.offered) {
                win.offered = Listing.freeName(items.map(item => item.name), win.asked);
                if (foot.box.text !== win.offered) {
                    foot.box.text = win.offered;
                    foot.box.select(Listing.stemLength({ name: win.offered, folder: false }));
                }
            }
            sifter.begin();
        }
    }

    // Leaves out what is not of the type in use. It takes short turns, as there can be many files and odd patterns.
    Timer {
        id: sifter
        property var fits: null
        property var waiting: []
        property var found: []
        property int next: 0

        function begin() {
            const kind = win.types[win.type];
            fits = kind ? FileTypes.test(kind) : () => true;
            waiting = Listing.sorted(reader.items, "name");
            found = [];
            next = 0;
            turn();
        }

        function turn() {
            const end = Date.now() + 10;
            while (next < waiting.length && Date.now() < end) {
                if (fits(waiting[next]))
                    found.push(waiting[next]);
                next++;
            }
            if (next < waiting.length) {
                restart();
                return;
            }
            stop();
            grid.show(found, []);
            if (win.asker === "" && win.way === "open" && grid.currentIndex < 0 && found.length > 0)
                grid.select(found[0].uri);
        }

        interval: 1
        onTriggered: turn()
    }

    Label {
        id: asking
        objectName: "asking"
        x: 14
        y: 10
        width: parent.width - 28
        height: visible ? implicitHeight : 0
        visible: win.asker !== ""
        wrapMode: Text.Wrap
        text: win.asker === "" ? "" : Words.request(win.way, win.several, win.asker, win.names, win.calling)
    }

    Row {
        id: ways
        x: 14
        y: win.pixels.snap(asking.visible ? asking.y + asking.height + 10 : 12)
        spacing: 10
        Button {
            objectName: "up"
            text: qsTr("Up")
            enabled: Listing.parentOf(win.folder) !== ""
            pixels: win.pixels
            onClicked: win.go(Listing.parentOf(win.folder))
        }
        Repeater {
            model: win.wide ? [] : places.items.slice(0, 2)
            Button {
                required property var modelData
                text: modelData.name
                checked: modelData.here
                pixels: win.pixels
                onClicked: places.choose(modelData.value)
            }
        }
        Button {
            id: others
            objectName: "places"
            visible: !win.wide
            text: qsTr("Places")
            checked: placeMenu.visible
            pixels: win.pixels
            onClicked: placeMenu.openAt(others, 0, others.height + 2)
        }
    }

    LineMenu {
        id: placeMenu
        lines: [...places.items.map(one => ({ text: one.name, checked: one.here,
                run: () => places.choose(one.value) })),
            ...(making.wanted ? [{ line: true }, { text: making.text, run: () => changes.newFolder(win.folder) }] : [])]
    }

    Label {
        objectName: "where"
        x: ways.x + ways.width + 14
        y: win.pixels.snap(ways.y + (ways.height - height) / 2)
        width: (making.visible ? making.x - 12 : parent.width - 14) - x
        horizontalAlignment: win.wide ? Text.AlignLeft : Text.AlignRight
        elide: Text.ElideLeft
        text: Listing.titleOf(win.folder, places.known.home)
    }

    Button {
        id: making
        objectName: "newFolder"
        readonly property bool wanted: win.way !== "open"
        x: win.pixels.snap(parent.width - width - 14)
        y: ways.y
        visible: wanted && win.wide
        text: qsTr("New folder")
        pixels: win.pixels
        onClicked: changes.newFolder(win.folder)
    }

    Rectangle { y: content.y - height; width: parent.width; height: win.pixels.line; color: Theme.ink }

    Item {
        id: content
        y: win.pixels.snap(ways.y + ways.height + 12)
        width: parent.width
        height: foot.y - y

        PickList {
            id: side
            objectName: "side"
            width: win.wide ? win.pixels.snap(Theme.fontSize * 12 + 2) : 0
            height: parent.height
            visible: win.wide
            clip: true
            activeFocusOnTab: true
            vi: true
            pixels: win.pixels
            // The place that is shown is in bold letters, and the mark would lie over the icon.
            items: places.items.map(one => Object.assign({ marked: false, bold: one.here }, one))
            onChosen: value => places.choose(value)
            onActiveFocusChanged: {
                if (!activeFocus)
                    currentIndex = -1;
                else if (currentIndex < 0)
                    currentIndex = Math.max(0, items.findIndex(one => one.here));
            }
        }

        ScrollBar {
            x: side.width - width - 3
            y: 5
            height: parent.height - 10
            visible: win.wide && side.contentHeight > side.height
            overlay: true
            flickable: side
            pixels: win.pixels
        }

        Rectangle {
            id: border
            x: side.width
            visible: win.wide
            width: visible ? win.pixels.line : 0
            height: parent.height
            color: Theme.ink
        }

        FileGrid {
            id: grid
            objectName: "grid"
            x: border.x + border.width
            width: parent.width - x
            height: parent.height
            clip: true
            activeFocusOnTab: true
            fileView: win.wide ? "details" : "list"
            pixels: win.pixels
            ready: !reader.loading && !sifter.running
            movable: () => false
            takes: () => false
            choosing: win.several ? "several" : "one"
            opensSeveral: win.several
            onOpened: item => win.pick(item)
            onSeveralOpened: win.answer()
            // Goes by the address: when the folder is read again, the item is another object, but no other file was
            // chosen.
            readonly property string file: selected && !selected.folder ? selected.uri : ""
            onFileChanged: if (win.saving && file !== "") foot.box.text = selected.name
            onMarksChanged: {
                win.problem = "";
                // What is chosen here is meant then, and no longer the path.
                if (chosen.length > 0)
                    win.pathing = false;
            }
        }

        Label {
            objectName: "state"
            x: grid.x + 24
            y: 20
            width: grid.width - 48
            visible: text !== ""
            wrapMode: Text.Wrap
            color: reader.error ? Theme.error : Theme.ink
            text: win.emptiness()
        }

        // Most folders are read before anybody could read a word about it.
        Timer { id: slow; interval: 400; running: !grid.ready }

        ScrollBar {
            x: parent.width - width - 5
            y: 5
            height: parent.height - 10
            overlay: true
            flickable: grid
            pixels: win.pixels
        }
    }

    PickerFoot {
        id: foot
        objectName: "foot"
        y: win.pixels.snap(parent.height - height)
        width: parent.width
        height: implicitHeight
        pixels: win.pixels
        // The files keep the room for some lines.
        most: win.height * 0.45
        words: win.way === "into" ? Words.listed(win.names) : ""
        label: win.saving ? qsTr("Name") : win.pathing ? qsTr("Path") : ""
        types: win.types.map(one => one.name)
        type: win.type
        apart: win.types[win.types.length - 1]?.own ?? false
        choices: win.choices
        chosen: win.options
        accept: win.saving ? qsTr("Save") : win.way === "into" ? qsTr("Save here")
            : win.way === "folder" ? qsTr("Choose") : qsTr("Open")
        ready: win.answerable()
        urgent: win.problem !== ""
        note: win.note()
        watcher: watcher
        onEntered: if (ready) win.answer()
        onAccepted: win.answer()
        onCancelled: win.visible = false
        onTypeRequested: place => win.showType(place)
        onChoiceRequested: (choice, option) => {
            win.options = win.options.map((one, place) => place === choice ? option : one);
        }

        Timer { id: slowFacts; interval: 400; running: facts.busy }
    }

    // Has the keys of the button that answers first.
    Item {
        id: watcher
        Keys.onPressed: event => {
            const space = event.key === Qt.Key_Space;
            event.accepted = win.wary && (space || [Qt.Key_Return, Qt.Key_Enter].includes(event.key));
            if (!event.accepted)
                win.armed = false;
            else if (space && win.armed && !rest.running && !event.isAutoRepeat)
                win.finish();
            else
                win.arm();
        }
    }
    Connections {
        target: foot.button
        function onActiveFocusChanged() {
            if (!foot.button.activeFocus)
                win.armed = false;
        }
    }

    // Sees each button that is pressed, and lets it through.
    MouseArea {
        anchors.fill: parent
        enabled: win.asker !== "" && win.awake
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => {
            win.heeded = true;
            mouse.accepted = false;
        }
    }

    Guard {
        id: guard
        // Whether something was used in the first second.
        property bool disturbed: false
        visible: win.visible && win.asker !== ""
        hands: hands
        open: hands.over && Window.active
        keyboardFollows: win.keyboardFollows
        // Not for a question of its own: that is a window, and when it closes all begins anew.
        busy: foot.open || placeMenu.visible
        onAbandoned: win.visible = false
        onOpenChanged: disturbed = false
        Connections {
            target: hands
            function onHeldChanged() { guard.disturbed = true; }
        }
    }

    Question {
        id: over
        parentWindow: win
        property string uri
        property var found: null
        // In the title, as no button moves by it.
        title: overGuard.refused ? qsTr("Move the pointer first") : qsTr("Replace the file?")
        text: Listing.fill(qsTr("%1 has a file \"%2\" already. %3 would write over it."),
            Listing.shown(Listing.nameOf(Listing.parentOf(uri))) || qsTr("The folder"),
            Words.quoted(Listing.shown(Listing.nameOf(uri))), win.asker)
            + (found?.away ? " " + Listing.fill(found.link ? qsTr("It is a link, so what is written goes to %1.")
                : qsTr("Its folder is reached by a link, so what is written goes to %1."), win.place(found.place)) : "")
        answer: qsTr("Replace")
        careful: true
        takes: () => overGuard.open
        onAnswered: win.look(uri, found.real)

        // It can lie under another window too, or come up under a pointer that is used for something else.
        Guard {
            id: overGuard
            visible: over.visible
            hands: StillHands {}
            open: hands.over && Window.active
            keyboardFollows: win.keyboardFollows
            onAbandoned: over.visible = false
        }
    }
}
