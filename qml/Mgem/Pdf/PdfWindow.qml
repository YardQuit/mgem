// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Menus
import Mgem.Toolkit
import "Pages.js" as Pages

/*!
    A window that shows a PDF, its pages one below the other. Text can be selected, copied and found.
    Links in the document are followed. An address of the web is opened only after a question that shows
    it, and nothing else that a PDF could start is.
*/
FrameWindow {
    id: win

    /*! The path of the file, or empty to ask for one. */
    property string path
    /*! The path of a folder for the pictures of pages. */
    required property string work

    /*! The window is done with. */
    signal finished
    /*! Another window is to be opened, for the file \a uri. */
    signal anotherAsked(uri: string)

    /*! A message in the info line, until something else is done. */
    property string notice: ""
    /*! Why nothing can be shown, a sentence, or empty. */
    property string problem: ""
    /*! The sizes of the pages in points, [width, height]. */
    property var sizes: []
    /*! The size: 1 for that on paper, or 0 for the width of the window. */
    property real zoom: 0
    property PdfReader reader: null

    // At its size on paper a point is a 72nd of an inch, and there are 96 units of length to an inch.
    readonly property real paper: 96 / 72
    readonly property real scale: zoom ? zoom * paper : Pages.fitting(sizes, view.width)
    readonly property var places: Pages.layout(sizes, scale, view.width)
    readonly property int current: sizes.length ? Pages.pageAt(places.boxes, view.contentY + view.height / 3) : 0
    readonly property int first: sizes.length ? Pages.pageAt(places.boxes, view.contentY) : 0
    readonly property int last: sizes.length ? Pages.pageAt(places.boxes, view.contentY + view.height) : -1
    // Points in the picture of a page. It is read as 4 bytes each.
    readonly property int most: 24000000

    // The links of the pages that were seen, by page.
    property var links: ({})
    // From where links were followed, to go back.
    property var past: []

    // What is selected: { from, to, style }, or null, and what is known of it by page: { text, areas }.
    property var selection: null
    property var selected: ({})

    property bool finding: false
    // Where the text was found: { page, areas }, and which of the areas is the present one.
    property var found: null
    property int present: 0
    property string soughtText: ""

    readonly property var problems: ({
        broken: qsTr("This PDF cannot be read. It may be damaged."),
        slow: qsTr("This PDF takes too long to read."),
        missing: qsTr("The file cannot be opened."),
        sandbox: qsTr("PDFs are read in a sandbox only, and bubblewrap, which makes it, is not installed.")
    })

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu, editMenu, viewMenu]

    /*! Reads the file, or reads it again. */
    function read() {
        reader?.destroy();
        problem = notice = "";
        links = {};
        found = null;
        deselect();
        reader = path === "" ? null : maker.createObject(win, { path: path });
        unlock("");
    }

    function unlock(password: string) {
        reader?.ask({ do: "open", password: password }, answer => {
            if (answer.problem === "password") {
                locked.text = password === "" ? qsTr("This PDF is locked. Its password:")
                    : qsTr("That is not the password. The password:");
                locked.askFor("", 0);
                return;
            }
            problem = answer.problem ? problems[answer.problem] ?? problems.broken : "";
            sizes = answer.pages ?? [];
            seen();
        });
    }

    /*! Goes to a page, by its number from 0, and a height on it in points. */
    function goTo(page: int, top: real) {
        const box = places.boxes[Math.max(0, Math.min(sizes.length - 1, page))];
        if (box)
            moveTo(view.contentX, box.y + (top > 0 ? top * scale : 0) - Pages.gap);
    }

    /*! Goes to a page and remembers where it was. */
    function follow(page: int, top: real) {
        past = past.concat({ place: Pages.placeAt(places.boxes, scale, 0, view.contentY) });
        goTo(page, top);
    }

    /*! Goes back to where the last link was followed. */
    function back() {
        const before = past[past.length - 1];
        if (!before)
            return;
        past = past.slice(0, -1);
        moveTo(view.contentX, places.boxes[before.place.page].y + before.place.y * scale);
    }

    function moveTo(x: real, y: real) {
        view.cancelFlick();
        view.contentX = Math.max(0, Math.min(view.contentWidth - view.width, x));
        view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, y));
    }

    function scroll(by: real) {
        moveTo(view.contentX, view.contentY + by);
    }

    /*! Shows it at another size. What is at the point \a x, \a y of the view stays there. */
    function enlarge(to: real, x: real, y: real) {
        if (!sizes.length)
            return;
        const place = Pages.placeAt(places.boxes, scale, view.contentX + x, view.contentY + y);
        zoom = to === 0 ? 0 : Math.max(0.1, Math.min(8, to));
        const box = places.boxes[place.page];
        moveTo(box.x + place.x * scale - x, box.y + place.y * scale - y);
    }

    function enlargeBy(by: real) {
        enlarge(scale / paper * by, view.width / 2, view.height / 3);
    }

    // Asks for the links of the pages that are seen now.
    function seen() {
        for (let page = first; page <= last; ++page) {
            if (page in links)
                continue;
            const at = page;
            links[at] = [];
            reader.ask({ do: "links", page: at }, answer => links[at] = answer.links ?? []);
        }
        if (selection)
            learn();
    }
    onFirstChanged: Qt.callLater(seen)
    onLastChanged: Qt.callLater(seen)

    function linkAt(x: real, y: real): var {
        const place = Pages.placeAt(places.boxes, scale, x, y);
        return (links[place.page] ?? []).find(link => place.x >= link.area[0] && place.x <= link.area[0] + link.area[2]
            && place.y >= link.area[1] && place.y <= link.area[1] + link.area[3]) ?? null;
    }

    function open(link: var) {
        if (link.page !== undefined) {
            follow(link.page, link.top);
        } else if (link.named) {
            follow({ NextPage: current + 1, PrevPage: current - 1, FirstPage: 0, LastPage: sizes.length - 1 }[link.named], 0);
        } else if (link.uri) {
            leaving.uri = link.uri;
            leaving.visible = true;
        } else {
            notice = qsTr("This link would start something or open another file. It is not followed.");
        }
    }

    function deselect() {
        selection = null;
        selected = {};
    }

    /*! Selects from one place to another, by "letters", "words" or "lines". */
    function select(from: var, to: var, style: string) {
        selection = { from: from, to: to, style: style };
        reader.forget("select");
        learn();
    }

    function selectAll() {
        if (sizes.length)
            select({ page: 0, x: 0, y: 0 }, { page: sizes.length - 1, x: sizes[sizes.length - 1][0], y: sizes[sizes.length - 1][1] }, "letters");
    }

    // Asks what is selected on the pages that are seen, or on all of them.
    function learn(all: bool, then: var) {
        const chosen = selection, parts = Pages.parts(sizes, chosen.from, chosen.to);
        const known = {};
        for (const part of parts) {
            const key = JSON.stringify([part.start, part.end, chosen.style]);
            // What was selected there before stays until the answer comes.
            known[part.page] = selected[part.page] ?? { key: "", text: "", areas: [] };
            if (known[part.page].key === key || !all && (part.page < first || part.page > last))
                continue;
            reader.ask(Object.assign({ do: "select", style: chosen.style }, part), answer => {
                if (selection === chosen)
                    selected = Object.assign({}, selected, { [part.page]: { key: key, text: answer.text ?? "", areas: answer.areas ?? [] } });
            });
        }
        selected = known;
        if (then)
            reader.ask({ do: "links", page: parts[0].page }, () => { if (selection === chosen) then(parts); });
    }

    /*! Puts the selected text on the clipboard. */
    function copy() {
        if (!selection)
            return;
        learn(true, parts => {
            const text = parts.map(part => selected[part.page].text).filter(part => part !== "").join("\n");
            if (text === "") {
                notice = qsTr("There is no text in what is selected.");
            } else if (Qt.application.state !== Qt.ApplicationActive) {
                // Without the keyboard the window may not use the clipboard.
                notice = qsTr("Nothing was copied. Click the window first.");
            } else {
                Quickshell.clipboardText = text;
                notice = qsTr("Copied.");
            }
        });
    }

    function find() {
        finding = sizes.length > 0;
        if (finding)
            bar.takeFocus();
    }

    /*! Goes to the next place with the text in the bar, or to the one before. */
    function seek(back: bool) {
        const text = bar.text, step = back ? -1 : 1;
        notice = "";
        reader.forget("find");
        if (found && soughtText === text && found.areas[present + step]) {
            present += step;
            showFound();
            return;
        }
        // From the page after the present place, or from the one that is seen.
        const start = found && soughtText === text ? found.page + step : current;
        soughtText = text;
        look(start, step, text, sizes.length);
    }

    // Looks at one page after the other, and gives way to other questions between them.
    function look(page: int, step: int, text: string, left: int) {
        const at = (page + sizes.length) % sizes.length;
        if (left === 0) {
            found = null;
            notice = qsTr("Not found.");
            return;
        }
        reader.ask({ do: "find", page: at, text: text }, answer => {
            if (text !== soughtText || !finding)
                return;
            if (!answer.areas?.length) {
                look(at + step, step, text, left - 1);
                return;
            }
            found = { page: at, areas: answer.areas };
            present = step > 0 ? 0 : answer.areas.length - 1;
            notice = "";
            showFound();
        });
    }

    function showFound() {
        const area = found.areas[present], box = places.boxes[found.page];
        const x = box.x + area[0] * scale, y = box.y + area[1] * scale;
        const inside = y > view.contentY + 20 && y + area[3] * scale < view.contentY + view.height - 20
            && x > view.contentX && x + area[2] * scale < view.contentX + view.width;
        if (!inside)
            moveTo(x - view.width / 2, y - view.height / 3);
    }

    function openFile(uri: string) {
        if (path !== "") {
            anotherAsked(uri);
            return;
        }
        path = Listing.pathOf(uri);
        read();
    }

    Component.onCompleted: path === "" ? picker.open("") : read()

    title: path === "" ? qsTr("PDF") : Listing.shown(Listing.nameOf(Listing.uriOf(path)))
    info: notice || mouse.hint || (sizes.length ? qsTr("Page %1 of %2").arg(current + 1).arg(sizes.length) + "  "
        + Math.round(scale / paper * 100) + " %" : problem || path === "" ? "" : qsTr("Reading..."))
    implicitWidth: 820
    implicitHeight: 760
    flickable: view
    onCloseRequested: finished()
    onClosed: finished()

    Component {
        id: maker
        PdfReader {
            folder: win.work
            // Those that are seen, then the one after and the one before.
            wanted: {
                const pages = [];
                for (let page = win.first; page <= win.last; ++page)
                    pages.push(page);
                return pages.concat(win.last + 1, win.first - 1).filter(page => win.sizes[page]).map(page => win.wantFor(page));
            }
        }
    }

    function wantFor(page: int): var {
        const [width, height] = Pages.pixels(sizes[page], scale * devicePixelRatio, most);
        return { page: page, width: width, height: height };
    }

    Flickable {
        id: view
        width: parent.width
        height: parent.height - (bar.visible ? bar.height : 0)
        contentWidth: win.sizes.length ? win.places.width : width
        contentHeight: win.sizes.length ? win.places.height : height
        boundsBehavior: Flickable.StopAtBounds
        // Fingers move the pages, the mouse selects.
        acceptedButtons: Qt.NoButton
        clip: true
        focus: true

        MouseArea {
            id: mouse

            property var from: null
            property string style: "letters"
            property var link: null
            property string hint: ""
            // How far it is from the view's edge, for text beyond it.
            property real beyond: 0
            property real lastPress: 0

            function placeAt(x: real, y: real): var {
                return Pages.placeAt(win.places.boxes, win.scale, x, y);
            }

            width: view.contentWidth
            height: view.contentHeight
            enabled: win.sizes.length > 0
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            preventStealing: true
            cursorShape: link ? Qt.PointingHandCursor : Qt.IBeamCursor

            onPressed: event => {
                view.forceActiveFocus();
                win.notice = "";
                if (event.button === Qt.RightButton) {
                    menu.openAt(view, event.x - view.contentX, event.y - view.contentY);
                    return;
                }
                from = placeAt(event.x, event.y);
                // A third click soon after a second takes the line.
                const third = style === "words" && Date.now() - lastPress < Qt.styleHints.mouseDoubleClickInterval;
                style = third ? "lines" : "letters";
                if (event.modifiers & Qt.ShiftModifier && win.selection)
                    win.select(from = win.selection.from, placeAt(event.x, event.y), "letters");
                else if (third)
                    win.select(from, from, style);
                else
                    win.deselect();
            }
            onDoubleClicked: event => {
                if (event.button !== Qt.LeftButton)
                    return;
                style = "words";
                lastPress = Date.now();
                from = placeAt(event.x, event.y);
                win.select(from, from, style);
            }
            onPositionChanged: event => {
                if (pressedButtons & Qt.LeftButton && from) {
                    const y = event.y - view.contentY;
                    beyond = y < 0 ? y : y > view.height ? y - view.height : 0;
                    const to = placeAt(event.x, event.y);
                    // A hand that shakes does not select.
                    if (win.selection || Math.abs(to.x - from.x) + Math.abs(to.y - from.y) > 3 || to.page !== from.page)
                        win.select(from, to, style);
                } else {
                    link = win.linkAt(event.x, event.y);
                    hint = link?.uri ?? "";
                }
            }
            onReleased: event => {
                beyond = 0;
                const link = win.linkAt(event.x, event.y);
                if (event.button === Qt.LeftButton && link && !win.selection)
                    win.open(link);
            }
            onExited: { link = null; hint = ""; }

            Timer {
                interval: 30
                repeat: true
                running: mouse.beyond !== 0 && mouse.pressed
                onTriggered: {
                    win.scroll(Math.max(-40, Math.min(40, mouse.beyond / 2)));
                    win.select(mouse.from, mouse.placeAt(mouse.mouseX, mouse.mouseY), mouse.style);
                }
            }
        }

        // The pages that are seen, and one more on each side.
        Repeater {
            model: ScriptModel { values: win.sizes.map((_, page) => page).slice(Math.max(0, win.first - 1), win.last + 2) }

            PdfPage {
                required property int modelData
                readonly property var box: win.places.boxes[modelData] ?? { x: 0, y: 0, width: 0, height: 0 }
                readonly property var drawn: win.sizes[modelData] ? win.reader?.drawn[win.reader.keyOf(win.wantFor(modelData))] : undefined
                x: win.pixels.snap(box.x)
                y: win.pixels.snap(box.y)
                width: win.pixels.snap(box.width)
                height: win.pixels.snap(box.height)
                enlarged: win.scale
                pixels: win.pixels
                picture: drawn?.file ?? ""
                failed: drawn?.file === ""
                selected: win.selected[modelData]?.areas ?? []
                found: win.finding && win.found?.page === modelData ? win.found.areas : []
                present: win.present
            }
        }

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedModifiers: Qt.ControlModifier
            onWheel: event => win.enlarge(win.scale / win.paper * Math.pow(1.25, event.angleDelta.y / 120),
                event.x - view.contentX, event.y - view.contentY)
        }
    }

    Label {
        anchors.centerIn: parent
        width: Math.min(implicitWidth, parent.width - 36)
        text: win.problem
        wrapMode: Text.Wrap
    }

    FindBar {
        id: bar
        y: parent.height - height
        width: parent.width
        height: implicitHeight
        visible: win.finding
        pixels: win.pixels
        onSought: back => win.seek(back)
    }

    // The box in the bar has the letters while it is open.
    component Key: Shortcut { enabled: !win.finding && !menu.visible }

    Key { sequences: ["Down", "J"]; onActivated: win.scroll(60) }
    Key { sequences: ["Up", "K"]; onActivated: win.scroll(-60) }
    Key { sequences: ["Right", "L", "N"]; onActivated: win.goTo(win.current + 1, 0) }
    Key { sequences: ["Left", "H", "P"]; onActivated: win.goTo(win.current - 1, 0) }
    Key { sequences: ["Space"]; onActivated: win.scroll(view.height * 0.9) }
    Key { sequences: ["Shift+Space", "Backspace"]; onActivated: win.scroll(-view.height * 0.9) }
    Key { sequence: "Home"; onActivated: win.moveTo(view.contentX, 0) }
    Key { sequence: "End"; onActivated: win.moveTo(view.contentX, view.contentHeight) }
    Key { sequences: ["+", "="]; onActivated: win.enlargeBy(1.25) }
    Key { sequence: "-"; onActivated: win.enlargeBy(0.8) }
    Key { sequence: "0"; onActivated: win.enlarge(0, 0, 0) }
    Key { sequence: "1"; onActivated: win.enlarge(1, view.width / 2, 0) }
    Shortcut { sequence: "PgDown"; onActivated: win.scroll(view.height * 0.9) }
    Shortcut { sequence: "PgUp"; onActivated: win.scroll(-view.height * 0.9) }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; onActivated: win.enlargeBy(1.25) }
    Shortcut { sequence: "Ctrl+-"; onActivated: win.enlargeBy(0.8) }
    Shortcut { sequence: "Ctrl+0"; onActivated: win.enlarge(0, 0, 0) }
    Shortcut { sequence: "Alt+Left"; onActivated: win.back() }
    Key { sequences: [StandardKey.Copy]; onActivated: win.copy() }
    Key { sequences: [StandardKey.SelectAll]; onActivated: win.selectAll() }
    Shortcut { sequences: [StandardKey.Open]; onActivated: picker.open(win.folder) }
    Shortcut { sequences: [StandardKey.Find]; onActivated: win.find() }
    Shortcut { sequence: "F3"; onActivated: win.finding ? bar.find(false) : win.find() }
    Shortcut { sequence: "Shift+F3"; onActivated: win.finding ? bar.find(true) : win.find() }
    Shortcut { sequence: "Ctrl+G"; onActivated: win.askPage() }
    Shortcut { sequences: [StandardKey.Refresh]; onActivated: win.read() }
    Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }
    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: {
            if (win.finding) {
                win.finding = false;
                view.forceActiveFocus();
            } else if (win.selection) {
                win.notice = "";
                win.deselect();
            } else {
                win.finished();
            }
        }
    }

    readonly property string folder: path === "" ? "" : Listing.parentOf(Listing.uriOf(path))

    function askPage() {
        if (sizes.length)
            going.askFor(String(current + 1), 20);
    }

    AppMenu {
        id: fileMenu
        title: qsTr("File")

        MenuItem { text: qsTr("Open..."); keys: "^O"; onTriggered: picker.open(win.folder) }
        MenuItem { text: qsTr("Read again"); keys: "F5"; enabled: win.path !== ""; onTriggered: win.read() }
        MenuItem { line: true }
        MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.finished() }
    }

    component PdfItem: MenuItem { enabled: win.sizes.length > 0 }

    AppMenu {
        id: editMenu
        title: qsTr("Edit")

        MenuItem { text: qsTr("Copy"); keys: "^C"; enabled: win.selection !== null; onTriggered: win.copy() }
        PdfItem { text: qsTr("Select all"); keys: "^A"; onTriggered: win.selectAll() }
        MenuItem { line: true }
        PdfItem { text: qsTr("Find..."); keys: "^F"; onTriggered: win.find() }
        MenuItem { text: qsTr("Find next"); keys: "F3"; enabled: win.finding; onTriggered: bar.find(false) }
    }

    AppMenu {
        id: viewMenu
        title: qsTr("View")
        role: "view"

        PdfItem { text: qsTr("Next page"); keys: "Right"; onTriggered: win.goTo(win.current + 1, 0) }
        PdfItem { text: qsTr("Previous page"); keys: "Left"; onTriggered: win.goTo(win.current - 1, 0) }
        PdfItem { text: qsTr("Go to page..."); keys: "^G"; onTriggered: win.askPage() }
        MenuItem { text: qsTr("Back"); keys: "Alt+Left"; enabled: win.past.length > 0; onTriggered: win.back() }
        MenuItem { line: true }
        PdfItem { text: qsTr("Zoom in"); keys: "+"; onTriggered: win.enlargeBy(1.25) }
        PdfItem { text: qsTr("Zoom out"); keys: "-"; onTriggered: win.enlargeBy(0.8) }
        PdfItem {
            text: qsTr("Fit the width")
            keys: "0"
            checked: win.zoom === 0
            onTriggered: win.enlarge(0, 0, 0)
        }
        PdfItem {
            text: qsTr("Size on paper")
            keys: "1"
            checked: win.zoom === 1
            onTriggered: win.enlarge(1, view.width / 2, 0)
        }
    }

    MenuPopup {
        id: menu
        readonly property MenuItem line: MenuItem { line: true }
        items: [].concat(Array.from(editMenu.items), line, Array.from(viewMenu.items))
    }

    FilePicker {
        id: picker
        onChosen: uri => win.openFile(uri)
        onVisibleChanged: if (!visible && win.path === "") Qt.callLater(() => { if (win.path === "") win.finished(); })
    }

    Question {
        id: locked
        title: qsTr("Password")
        typing: true
        secret: true
        answer: qsTr("Open")
        property bool given: false
        onAnswered: {
            given = true;
            win.unlock(entry);
            entry = "";
        }
        onVisibleChanged: {
            if (visible)
                given = false;
            else
                Qt.callLater(() => { if (!locked.given && !locked.visible) win.problem = qsTr("This PDF is locked. F5 asks for its password again."); });
        }
    }

    Question {
        id: leaving
        property string uri
        title: qsTr("Leave the document")
        text: (uri.startsWith("mailto:") ? qsTr("Write a mail to %1? The link has:") : qsTr("Open a page of %1 in the browser? The address is:"))
            .arg(Pages.hostOf(uri)) + "\n\n" + uri
        answer: qsTr("Open")
        onAnswered: Quickshell.execDetached(Listing.openCommand(uri))
    }

    Question {
        id: going
        title: qsTr("Go to page")
        text: qsTr("The number of the page, 1 to %1.").arg(win.sizes.length)
        typing: true
        answer: qsTr("Go")
        onAnswered: if (/^\d{1,6}$/.test(entry.trim())) win.follow(Number(entry) - 1, 0)
    }
}
