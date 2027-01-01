// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Mgem.Choosing
import Mgem.Files
import Mgem.Menus
import Mgem.Region
import Mgem.Toolkit
import "Drawing.js" as Drawing
import "Pages.js" as Pages
import "Redaction.js" as Redaction
import "Signatures.js" as Signatures

/*!
    A window that shows a PDF, its pages one below the other. Text can be selected, copied and found.
    Links in the document are followed. An address of the web is opened only after a question that shows
    it, and nothing else that a PDF could start is. Forms can be filled in, text can be highlighted and notes be
    written. That is saved as a new file or, after a question, in place of the old one. What is redacted is black in
    the new file, which has nothing left of what was there. The old one is never replaced by that.

    Its pages can also be shown small, to move them, turn them and take them out. What is shown at full size is
    always the file as it is, so that view is left only once the pages are saved or their changes given up.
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
    /*! The size: 1 for that on paper, 0 for the width of the window, or -1 for a whole page in it. */
    property real zoom: 0
    property PdfReader reader: null

    // At its size on paper a point is a 72nd of an inch, and there are 96 units of length to an inch.
    readonly property real paper: 96 / 72
    readonly property real scale: zoom > 0 ? zoom * paper
        : zoom < 0 ? Pages.fittingWhole(sizes, view.width, view.height) : Pages.fitting(sizes, view.width)
    readonly property var places: Pages.layout(sizes, scale, view.width)
    // The page that was gone to, as long as it stays where it is. Several short ones can be seen at once.
    property int aimed: -1
    readonly property int current: aimed >= first && aimed <= last ? aimed
        : sizes.length && view.contentY > 0 ? Pages.pageAt(places.boxes, view.contentY + view.height / 3) : 0
    readonly property int first: sizes.length ? Pages.pageAt(places.boxes, view.contentY) : 0
    readonly property int last: sizes.length ? Pages.pageAt(places.boxes, view.contentY + view.height) : -1
    // Points in the picture of a page. It is read as 4 bytes each.
    readonly property int most: 24000000

    // The links of the pages that were seen, by page, and the fields of the form.
    property var links: ({})
    property var fields: ({})
    // The notes and what is highlighted, by page, as read.py tells them. A change empties it until they are told anew,
    // since they are known by their place in the list.
    property var marks: ({})
    // The mark that the right button was pressed on, with its page and its place in the list, or null, and where that
    // was, for a new note.
    property var pointed: null
    property var spot: null
    // The field that is being filled in, with its page, or null. The words of a note are filled in in the same way,
    // and have a function \c finish that takes them.
    property var field: null
    // The one before it, from which Tab goes on.
    property var fieldBefore: null
    // What was changed, as in read.py, one after the other. The list as the reader took it last, as it was last
    // saved, and what was undone.
    property var changes: []
    property var taken: []
    property var stored: []
    property var undone: []
    readonly property bool altered: changes.length !== stored.length || changes.some((one, at) => one !== stored[at])
    // Whether something would be lost.
    readonly property bool changed: altered || arranging && grid.changed
    // The signatures in the file, checked, as read.py tells them.
    property var signatures: []
    // What is being put on a page: { page, drawing, lines, then }, or null. \c then takes the area that it is given.
    // Lines of text are those of a signature by a certificate.
    property var placing: null
    // Whether a certificate is being asked for, and what "save" of read.py is to sign with once it is known.
    property bool signing: false
    // Nothing is changed in the document while it is being saved, or what was told about it goes for signing it.
    readonly property bool held: saving || signing
    property var wish: null
    // From where links were followed, to go back.
    property var past: []

    // What is selected: { from, to, style }, or null, and what is known of it by page: { text, areas }.
    property var selection: null
    property var selected: ({})

    // Letters that were read for copying, and how many there may be.
    property int gathered: 0
    readonly property int mostCopied: 20000000

    property bool finding: false
    // Where the text was found: { page, places }, and which of the places is the present one.
    property var found: null
    property int present: 0
    property string soughtText: ""
    // Counts the searches, so that one that was given up is known.
    property int search: 0
    // The places that become black when the document is saved, as in Redaction.js, and the one that the right button
    // was pressed on, or null.
    readonly property var black: Redaction.places(changes)
    property var blackPointed: null
    // Whether the mouse draws boxes that become black, and the one that is being drawn, as such a place.
    property bool boxing: false
    property var box: null
    // Whether what is to become black is still being looked for.
    property bool gathering: false
    /*! Whether all pages are shown small, to be moved, turned and taken out. */
    property bool arranging: false
    // Whether the document is being saved, and whether the window closes after that.
    property bool saving: false
    property bool closing: false
    // Whether the file is read again when the changes are given up.
    property bool rereading: false
    // What the last question was about: the file to save as, and the page to go to when changes are given up.
    property string target: ""
    property int goal: -1
    // The password that opened the document. What is saved has the same.
    property string password: ""
    // How the file was when it was opened, as read.py tells it.
    property string fileState: ""

    // The layout that was shown last, and the height in it, to stay there when it changes.
    property var before: ({ boxes: [], scale: 1, y: 0 })

    readonly property var problems: ({
        broken: qsTr("This PDF cannot be read. It may be damaged."),
        slow: qsTr("This PDF takes too long to read."),
        missing: qsTr("The file cannot be opened."),
        sandbox: qsTr("PDFs are read in a sandbox only, and bubblewrap, which makes it, is not installed.")
    })
    readonly property var refusals: ({
        broken: qsTr("The document cannot be saved. It may be damaged, or qpdf is not installed."),
        slow: qsTr("Saving takes too long. Nothing was saved."),
        denied: qsTr("You have no permission to save there."),
        kind: qsTr("That is not a file."),
        full: qsTr("The drive is full. Nothing was saved."),
        altered: qsTr("Another program has changed the document, so this cannot be saved. F5 reads it again."),
        failed: qsTr("The document cannot be saved there."),
        large: qsTr("Too many pages become pictures for one file. Take some out, or redact them in parts."),
        own: qsTr("A redacted document is saved as another file, never in place of the old one."),
        gathering: qsTr("What is to be redacted is still being looked for. Save it after that.")
    })

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu, editMenu, pagesMenu, viewMenu]

    /*! Reads the file, or reads it again. The password \a again is tried first. */
    function read(again: var) {
        reader?.retire();
        problem = notice = "";
        links = {};
        fields = {};
        marks = {};
        pointed = blackPointed = spot = field = fieldBefore = placing = null;
        stopBoxing();
        gathering = false;
        changes = taken = stored = undone = [];
        rereading = signing = false;
        signer.close();
        wish = null;
        signatures = [];
        signers.visible = false;
        past = [];
        ++search;
        found = null;
        deselect();
        reader = path === "" ? null : maker.createObject(win, { path: path });
        unlock(again ?? "");
    }

    /*! Reads the file again, and asks first when something is not saved. */
    function readAgain() {
        settleField();
        if (held)
            return;
        if (changed) {
            rereading = true;
            unsaved.visible = true;
        } else {
            read();
        }
    }

    // Opens the document, and asks for the password when it needs another one.
    function unlock(word: string) {
        reader?.ask({ do: "open", password: word }, answer => {
            if (answer.problem === "password") {
                locked.text = word === "" ? qsTr("This PDF is locked. Its password:")
                    : qsTr("That is not the password. The password:");
                locked.askFor("", 0);
                return;
            }
            problem = answer.problem ? problems[answer.problem] ?? problems.broken : "";
            password = word;
            fileState = answer.state ?? "";
            sizes = answer.pages ?? [];
            // It can have fewer pages than before.
            moveTo(view.contentX, view.contentY);
            seen();
            if (!answer.problem)
                learnSignatures();
        });
    }

    // Has the signatures checked, after what is waited for.
    function learnSignatures() {
        reader.ask({ do: "signatures" }, answer => signatures = answer.signatures ?? [], true);
    }

    /*! Shows all pages small, to be moved, turned and taken out. */
    function arrange() {
        // After saving, the new file is not read at once.
        if (!sizes.length || arranging || signing || !reader.opened)
            return;
        settleField();
        notice = "";
        finding = false;
        stopBoxing();
        deselect();
        arranging = true;
        grid.begin(current);
    }

    /*!
        Shows the pages at full size again, the one with the number \a page first unless that is -1. Asks when
        changes would be lost.
    */
    function finishArranging(page: int) {
        if (saving)
            return;
        goal = page;
        if (grid.changed)
            unsaved.visible = true;
        else
            stopArranging();
    }

    /*! Gives up how the pages were arranged, without a question, and shows them at full size again. */
    function cancelArranging() {
        if (saving)
            return;
        goal = -1;
        stopArranging();
    }

    // Goes back to the pages at full size. What was asked about saving them is no longer a question.
    function stopArranging() {
        for (const window of [hiding, signature, final, over, outside])
            window.visible = false;
        if (picker.saving)
            picker.visible = false;
        arranging = closing = false;
        notice = "";
        view.forceActiveFocus();
        if (goal >= 0)
            goTo(goal, 0);
    }

    /*! Saves the document as it was changed and its pages arranged, after asking for a name. */
    function save() {
        settleField();
        if (held || !arranging && !changed)
            return;
        // Some of it would be left in the file.
        if (gathering) {
            tell(refusals.gathering);
            return;
        }
        if (!changed) {
            if (closing)
                finished();
            else
                notice = qsTr("The pages are as they are in the file.");
            return;
        }
        notice = "";
        saving = true;
        askReader({ do: "signed" }, answer => {
            saving = false;
            if (answer.problem) {
                tell(refusals[answer.problem] ?? refusals.broken);
            } else {
                warn(answer.signed);
            }
        });
    }

    // Says what is lost when the changes are saved, and goes on after that.
    function warn(signed: bool) {
        if (blackKept().length) {
            final.signed = signed;
            final.visible = true;
        } else if (signed && changed) {
            signature.visible = true;
        } else {
            goOn();
        }
    }

    // Asks for the name to save the document by, or first for the certificate to sign it with.
    function goOn() {
        if (signing)
            signer.begin();
        else
            askName();
    }

    /*! Signs the document as it is now with a certificate, and saves it as another file. */
    function signDocument() {
        settleField();
        if (held || arranging || !sizes.length)
            return;
        if (gathering) {
            tell(refusals.gathering);
            return;
        }
        notice = "";
        signing = true;
        askWorking({ do: "signable" }, answer => {
            hiding.kinds = answer.unseen ?? {};
            hiding.signed = answer.signed === true;
            if (answer.problem)
                tell(reasonFor(answer.problem));
            else if (Object.keys(hiding.kinds).length)
                hiding.visible = true;
            else
                warn(hiding.signed);
        });
    }

    // Asks the reader while the window says that it works, and nothing is changed.
    function askWorking(request: var, then: var) {
        saving = true;
        askReader(request, answer => {
            saving = false;
            then(answer);
            Qt.callLater(settle);
        });
    }

    // Says why something could not be saved, or signed.
    function reasonFor(problem: string): string {
        return signing && Signatures.refusal(problem) || refusals[problem] || refusals.failed;
    }

    // Goes on with the certificate \a chosen, whose signature is seen with these lines and with a drawing if \a drawn.
    function signWith(chosen: var, lines: var, drawn: bool) {
        wish = chosen;
        if (!lines.length)
            askName();
        else if (drawn)
            drawer.open();
        else
            placeSignature(null, lines);
    }

    // Has the box with the signature moved to its place.
    function placeSignature(drawing: var, lines: var) {
        place(drawing, lines, area => {
            const { ink, words } = Drawing.parts(area, drawing?.shape ?? 0);
            wish = Object.assign({}, wish, { seen: { page: placing.page, area: area, words: words, ink: ink
                ? { area: ink, strokes: drawing.strokes, line: Drawing.pen(ink) } : null } });
            askName();
        });
    }

    // Asks the reader, or a new one when it has stopped, so that the work on the pages is not lost with it.
    function askReader(request: var, then: var) {
        if (reader.ended || reader.refusal) {
            reader.retire();
            const next = reader = maker.createObject(win, { path: path });
            // In one request, so that nothing that is asked meanwhile comes between.
            next.ask({ do: "open", password: password, state: fileState,
                       changes: request.do === "fill" ? taken : changes }, answer => {
                next.refusal = answer.problem
                    ?? (JSON.stringify(answer.pages) !== JSON.stringify(sizes) ? "altered" : "");
            });
        }
        const asked = reader;
        asked.ask(request, answer => then(asked.refusal ? { problem: asked.refusal } : answer));
    }

    // Asks for the name to save the document by.
    function askName() {
        picker.save(folder, Listing.besideName(Listing.nameOf(Listing.uriOf(path)),
            wish ? ".signed" : blackKept().length ? ".redacted" : ".copy"));
    }

    // Returns the places that become black, without those on pages that are taken out.
    function blackKept(): var {
        const pages = arranging ? new Set(grid.order.map(entry => entry.page)) : null;
        return black.filter(place => !pages || pages.has(place.page));
    }

    // Saves it as a file. \a how is as in read.py.
    function keep(uri: string, how: string) {
        // Something can have been written while the name was asked for.
        settleField();
        const kept = changes;
        saving = true;
        target = uri;
        const signed = wish !== null;
        const pages = arranging && grid.changed ? grid.order.map(entry => [entry.page, entry.turn]) : undefined;
        askReader({ do: "save", pages: pages, uri: uri, how: how, sign: wish ?? undefined }, answer => {
            saving = false;
            if (answer.problem === "exists" && answer.own && (black.length || wish)) {
                tell(wish ? Signatures.refusal("signedown") : refusals.own);
            } else if (answer.problem === "exists") {
                over.own = answer.own;
                over.target = answer.target;
                visible = over.visible = true;
            } else if (answer.problem === "changed" || answer.problem === "missing" && how === "unchanged") {
                visible = outside.visible = true;
            } else if (answer.problem) {
                tell(reasonFor(answer.problem));
            } else if (closing) {
                finished();
            } else {
                arranging = false;
                stored = kept;
                view.forceActiveFocus();
                if (answer.path) {
                    path = answer.path;
                    read(password);
                }
                notice = signed ? qsTr("Signed and saved.") : qsTr("Saved.");
            }
            Qt.callLater(settle);
        });
    }

    // Says why something was not saved. The window is to be seen then, also when it was closed meanwhile.
    function tell(reason: string) {
        closing = false;
        visible = true;
        notice = reason;
    }

    // A question was answered or not. If nothing is being saved, the window is not being left any more.
    function settle() {
        if (saving || placing || signer.open || drawer.visible
            || [hiding, signature, final, picker, over, outside].some(window => window.visible))
            return;
        // Nothing is to know the password any longer.
        signing = false;
        wish = null;
        if (closing) {
            closing = false;
            // It may have been closed from outside meanwhile.
            visible = true;
        }
    }

    /*! Closes the window, and asks first when something is not saved. */
    function leave() {
        settleField();
        if (saving && !closing) {
            closing = true;
        } else if (changed || saving) {
            // Asked a second time while a save goes on, it may be one that never ends.
            visible = true;
            closing = true;
            unsaved.visible = true;
        } else {
            finished();
        }
    }

    /*! Goes to a page, by its number from 0, and a height on it in points. */
    function goTo(page: int, top: real) {
        const box = places.boxes[Math.max(0, Math.min(sizes.length - 1, page))];
        if (!box)
            return;
        moveTo(view.contentX, box.y + (top > 0 ? top * scale : 0) - Pages.gap);
        aimed = places.boxes.indexOf(box);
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

    // Moves the pages to a point of the layout, as far as it goes.
    function moveTo(x: real, y: real) {
        view.cancelFlick();
        view.contentX = Math.max(0, Math.min(places.width - view.width, x));
        view.contentY = Math.max(0, Math.min(places.height - view.height, y));
    }

    // Another width of the window or another size: the same line stays at the top.
    onPlacesChanged: {
        const { boxes, scale: was, y } = before;
        if (boxes.length && boxes.length === places.boxes.length && was !== scale) {
            const place = Pages.placeAt(boxes, was, 0, y);
            moveTo(view.contentX, places.boxes[place.page].y + place.y * scale + Math.min(0, y - boxes[place.page].y));
        }
        before = { boxes: places.boxes, scale: scale, y: view.contentY };
    }

    // Moves the pages up by so much.
    function scroll(by: real) {
        moveTo(view.contentX, view.contentY + by);
    }

    /*! Shows it at another size. What is at the point \a x, \a y of the view stays there. */
    function enlarge(to: real, x: real, y: real) {
        if (!sizes.length)
            return;
        const place = Pages.placeAt(places.boxes, scale, view.contentX + x, view.contentY + y);
        zoom = Math.max(0.1, Math.min(8, to));
        const box = places.boxes[place.page];
        moveTo(box.x + place.x * scale - x, box.y + place.y * scale - y);
    }

    /*! Makes the pages as wide as the window. */
    function fitWidth() {
        zoom = 0;
    }

    /*! Makes the pages small enough to be seen whole, and shows the present one so. */
    function fitWindow() {
        const page = current;
        zoom = -1;
        goTo(page, 0);
    }

    /*! Shows it at its size on paper, 100 %. */
    function resetSize() {
        enlarge(1, view.width / 2, 0);
    }

    // Shows it larger or smaller by a factor.
    function enlargeBy(by: real) {
        enlarge(scale / paper * by, view.width / 2, view.height / 3);
    }

    // Asks for the links, the fields and the marks of the pages that are seen now.
    function seen() {
        for (let page = first; page <= last; ++page) {
            if (!(page in fields))
                learnFields(page);
            if (!(page in marks))
                learnMarks(page);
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

    // Returns the link at a point of the layout, or null.
    function linkAt(x: real, y: real): var {
        const place = Pages.placeAt(places.boxes, scale, x, y);
        return (links[place.page] ?? []).find(link => Pages.within(link.area, place.x, place.y)) ?? null;
    }

    // Asks for the fields of a page. Those known before stay until the answer comes.
    function learnFields(page: int) {
        fields[page] = fields[page] ?? [];
        reader.ask({ do: "fields", page: page }, answer => {
            fields = Object.assign({}, fields, { [page]: answer.fields ?? [] });
        });
    }

    // Asks for the marks of a page.
    function learnMarks(page: int) {
        const asked = changes;
        marks[page] = [];
        reader.ask({ do: "marks", page: page }, answer => {
            // After another change they are asked for again.
            if (changes !== asked)
                return;
            // Those of pages far away are forgotten, as their words can be long.
            const known = { [page]: answer.marks ?? [] };
            for (let near = first - 3; near <= last + 3; ++near) {
                if (near in marks && near !== page)
                    known[near] = marks[near];
            }
            marks = known;
        });
    }

    // Returns the mark at a point of the layout, with its page and its place in the list, or null.
    function markAt(x: real, y: real): var {
        const place = Pages.placeAt(places.boxes, scale, x, y), known = marks[place.page] ?? [];
        const found = Pages.smallestAt(known, place.x, place.y);
        return found ? Object.assign({ page: place.page, place: known.indexOf(found) }, found) : null;
    }

    // Whether a click on a mark shows its words. Text that is only highlighted can be clicked as any other.
    function readable(entry: var): bool {
        return entry.kind === "note" || entry.text !== "";
    }

    // Returns the field at a point of the layout, with its page, or null.
    function fieldAt(x: real, y: real): var {
        const place = Pages.placeAt(places.boxes, scale, x, y);
        const found = (fields[place.page] ?? []).find(entry => Pages.within(entry.area, place.x, place.y));
        return found ? Object.assign({ page: place.page }, found) : null;
    }

    // Whether something can be put in a field.
    function fillable(entry: var): bool {
        return !entry.fixed && entry.kind !== "push";
    }

    // Begins to fill in a field, after a click also when that cannot be done, to say so.
    function enterField(entry: var) {
        settleField();
        // What is filled in while the document is saved would not be in it.
        if (held)
            return;
        if (entry.kind === "push") {
            notice = qsTr("This button would start something. It is not pressed.");
        } else if (entry.fixed) {
            notice = qsTr("This field cannot be changed.");
        } else {
            begin(entry);
        }
    }

    // Shows the editor for a field, or for a note.
    function begin(entry: var) {
        notice = "";
        deselect();
        field = entry;
        reveal(entry.page, entry.area);
    }

    // Shows the words of a note below an area of a page, to be written there. \a then takes them when they change.
    function write(page: int, area: var, text: string, fixed: bool, then: var) {
        settleField();
        if (held)
            return;
        begin({ page: page, area: [area[0], area[1], Math.max(area[2], noteWidth / scale),
                                   area[3] + (noteHeight + 12) / scale], under: area,
                kind: "lines", name: qsTr("Note"), value: text, size: 14, most: mostWritten,
                fixed: fixed, finish: then });
        if (fixed)
            notice = qsTr("This note cannot be changed.");
    }
    readonly property int noteWidth: 280
    readonly property int noteHeight: 120
    // Letters in a note, as in read.py.
    readonly property int mostWritten: 100000

    /*! Shows the words of a mark, to be changed. A note without any is taken away. */
    function openMark(entry: var) {
        write(entry.page, entry.area, entry.text, entry.fixed, text => {
            if (text.trim() === "" && entry.kind === "note")
                add({ mark: "remove", page: entry.page, place: entry.place });
            else
                add({ mark: "text", page: entry.page, place: entry.place, text: text });
        });
    }

    /*! Takes a mark away. */
    function removeMark(entry: var) {
        settleField();
        if (held)
            return;
        if (entry.fixed)
            notice = qsTr("This mark cannot be changed.");
        else
            add({ mark: "remove", page: entry.page, place: entry.place });
    }

    /*! Highlights what is selected, with some words to it or none. */
    function highlight(chosen: var, text: string) {
        settleField();
        if (held)
            return;
        deselect();
        add({ mark: "highlight", parts: Pages.parts(sizes, chosen.from, chosen.to), style: chosen.style, text: text },
            qsTr("There is no text in what is selected."));
    }

    /*! Begins a note: on what is selected, which it highlights, or where the right button was pressed. */
    function annotate() {
        const chosen = selection;
        if (chosen) {
            const from = Pages.parts(sizes, chosen.from, chosen.to)[0], areas = selected[from.page]?.areas ?? [];
            const last = areas[areas.length - 1] ?? [...from.start, 0, 0];
            write(from.page, last, "", false, text => highlight(chosen, text));
            return;
        }
        const at = spot ?? Pages.placeAt(places.boxes, scale, view.contentX + view.width / 2,
            view.contentY + view.height / 3);
        write(at.page, [at.x, at.y, 0, 0], "", false, text => {
            if (text.trim() !== "")
                add({ mark: "note", page: at.page, at: [at.x, at.y], text: text });
        });
    }

    // Says how many places there are, and on how many pages.
    function amount(places: var): string {
        const pages = new Set(places.map(place => place.page)).size;
        return qsTr("%1 on %2").arg(places.length === 1 ? qsTr("1 place") : qsTr("%1 places").arg(places.length))
            .arg(pages === 1 ? qsTr("1 page") : qsTr("%1 pages").arg(pages));
    }

    /*! Marks places of the document to become black when it is saved, or some of them to stay after all. */
    function redact(places: var, stay: bool) {
        settleField();
        const some = stay ? places : Redaction.fresh(black, places);
        if (!held && some.length)
            add({ mark: stay ? "spare" : "redact", places: some });
    }

    /*! Marks the selected text to become black. */
    function redactSelected() {
        settleField();
        if (!selection || held || gathering)
            return;
        gathering = true;
        learn(true, parts => {
            gathering = false;
            const unread = parts.filter(part => selected[part.page].failed);
            const places = parts.map(part => ({ page: part.page, areas: selected[part.page].areas
                .filter(area => area[2] > 0 && area[3] > 0) })).filter(place => place.areas.length);
            deselect();
            if (unread.length)
                notice = qsTr("Nothing was marked: page %1 cannot be read.").arg(unread[0].page + 1);
            else if (!places.length)
                notice = qsTr("There is no text in what is selected. A box can be drawn over a picture.");
            else
                redact(places, false);
            const empty = parts.filter(part => !places.some(place => place.page === part.page));
            if (!unread.length && places.length && empty.length)
                notice = qsTr("There is no text to mark on page %1.").arg(empty.map(part => part.page + 1).join(", "));
        });
    }

    /*! Marks every place with the text in the bar to become black, also in fields and stamps. */
    function redactAll() {
        const text = bar.text;
        if (text.trim() === "" || held || gathering)
            return;
        settleField();
        reader.forget("find");
        gathering = true;
        gather(0, text, [], [], ++search);
    }

    // Looks for the text on one page after the other. Nothing is marked if one of them cannot be read. On the pages in
    // \a unsure the words can stand in a way that is not found.
    function gather(page: int, text: string, places: var, unsure: var, asked: int) {
        if (page === sizes.length) {
            gathering = false;
            redact(places, false);
            notice = [places.length ? qsTr("Marked: %1.").arg(amount(places)) : qsTr("Nothing was marked."),
                unsure.length ? qsTr("Look yourself at page %1, where there can be more.")
                    .arg(unsure.slice(0, 5).map(one => one + 1).join(", ") + (unsure.length > 5 ? "..." : ""))
                    : qsTr("Pictures were not searched.")].join(" ");
            return;
        }
        notice = qsTr("Looking through page %1 of %2...").arg(page + 1).arg(sizes.length);
        const source = reader;
        source.ask({ do: "find", page: page, text: text, all: true }, answer => {
            if (asked !== search || source !== reader) {
                gathering = false;
                return;
            }
            if (answer.problem) {
                gathering = false;
                notice = qsTr("Nothing was marked: page %1 cannot be read.").arg(page + 1);
                return;
            }
            const found = answer.places.map(place => ({ page: page,
                areas: place.filter(area => area[2] > 0 && area[3] > 0) })).filter(place => place.areas.length);
            gather(page + 1, text, places.concat(found), answer.more ? unsure.concat(page) : unsure, asked);
        }, true);
    }

    /*! Has the mouse draw boxes that become black, until Escape or the same menu item. */
    function startBoxing() {
        settleField();
        deselect();
        boxing = true;
        notice = qsTr("Draw a box over what is to be redacted. Escape ends it.");
    }

    function stopBoxing() {
        boxing = false;
        box = null;
    }

    /*! Has a drawing moved to its place on a page, where the right button was pressed or on the page that is seen. */
    function placeDrawing(drawing: var) {
        place(drawing, [], area => add({ mark: "ink", page: placing.page, area: area, strokes: drawing.strokes,
                                     line: Drawing.pen(area) }));
    }

    // Shows a box with a drawing and lines of text on a page, to be moved and sized. \a then takes its area.
    function place(drawing: var, lines: var, then: var) {
        settleField();
        if (saving || signing && !lines.length)
            return;
        stopBoxing();
        deselect();
        finding = false;
        const at = spot ?? Pages.placeAt(places.boxes, scale, view.contentX + view.width / 2,
            view.contentY + view.height / 2);
        placing = { page: at.page, drawing: drawing, lines: lines, then: then };
        placer.begin(at);
        notice = qsTr("Drag it to its place, and its corner to size it. Escape gives it up.");
    }

    // Leaves what is being put on a page where it is.
    function settlePlacing() {
        placing.then(placer.area);
        leavePlacing();
    }

    // Gives up what is being put on a page.
    function leavePlacing() {
        placing = null;
        notice = "";
        view.forceActiveFocus();
        Qt.callLater(settle);
    }

    // Leaves the field with what was typed in it, or a drawing where it is. A signature by a certificate is not made
    // unasked.
    function settleField() {
        if (placing?.lines.length)
            leavePlacing();
        else if (placing)
            settlePlacing();
        const entry = field;
        if (!entry)
            return;
        const value = editor.value, typed = editor.changed;
        leaveField();
        if (!typed || entry.fixed)
            return;
        if (entry.finish)
            entry.finish(value);
        else
            add([entry.field, value]);
    }

    // Leaves the field as it was.
    function leaveField() {
        if (!field.finish)
            fieldBefore = field;
        field = null;
        view.forceActiveFocus();
    }

    // Presses the box to tick, or the round button, that is the present field.
    function pressField() {
        const now = fields[field.page].find(entry => entry.field === field.field);
        if (now?.kind !== "check" && (now?.kind !== "radio" || now.value))
            return;
        // Noted at once, for one that is pressed again before the reader has answered.
        now.value = !now.value;
        add([now.field, now.value]);
    }

    /*! Goes to the next field that can be filled in, or with -1 to the one before, also on other pages. */
    function step(by: int) {
        const from = field?.finish ? fieldBefore : field ?? fieldBefore, page = from?.page ?? current;
        const known = (fields[page] ?? []).filter(fillable);
        const at = from ? known.findIndex(entry => entry.field === from.field) + by : by > 0 ? 0 : known.length - 1;
        settleField();
        if (known[at])
            enterField(Object.assign({ page: page }, known[at]));
        else
            seekField(page + by, by, sizes.length, ++fieldSearch);
    }
    // Counts the searches for a field on other pages.
    property int fieldSearch: 0

    // Looks for a field on one page after the other, as many as are left.
    function seekField(page: int, by: int, left: int, asked: int) {
        if (left === 0) {
            notice = qsTr("There is nothing to fill in.");
            return;
        }
        const at = (page + sizes.length) % sizes.length;
        reader.ask({ do: "fields", page: at }, answer => {
            if (asked !== fieldSearch || field || arranging)
                return;
            const found = (answer.fields ?? []).filter(fillable);
            if (found.length)
                enterField(Object.assign({ page: at }, found[by > 0 ? 0 : found.length - 1]));
            else
                seekField(at + by, by, left - 1, asked);
        }, true);
    }

    // Makes one more change. \a refusal is said when it cannot be made.
    function add(one: var, refusal: var) {
        undone = [];
        change(changes.concat([one]), refusal);
    }

    // Has the reader change the document so, and shows the pages anew.
    function change(next: var, refusal: var) {
        const seenBefore = changes.filter(Redaction.isSeen), seenAfter = next.filter(Redaction.isSeen);
        const redrawn = seenBefore.length !== seenAfter.length || seenBefore.some((one, at) => one !== seenAfter[at]);
        changes = next;
        if (redrawn)
            marks = {};
        askReader({ do: "fill", changes: next }, answer => {
            if (answer.problem) {
                // What was changed after it is still to be done.
                reader.forget("fill");
                const wrong = next.filter(one => !taken.includes(one));
                const rest = wrong.length ? changes.filter(one => !wrong.includes(one)) : taken;
                undone = [];
                if (rest.some(one => !taken.includes(one)))
                    change(rest);
                else
                    changes = taken;
                notice = answer.problem === "altered" ? refusals.altered : refusal || qsTr("That cannot be changed.");
                if (changes !== taken)
                    return;
            } else {
                taken = next;
                // What becomes black is only marked by the window.
                if (!redrawn)
                    return;
            }
            ++reader.version;
            // One field can stand on several pages.
            const known = {};
            for (let page = first; page <= last; ++page)
                known[page] = fields[page] ?? [];
            fields = known;
            Object.keys(known).forEach(page => {
                learnFields(Number(page));
                learnMarks(Number(page));
            });
        });
    }

    /*! Takes back the last change. */
    function undo() {
        settleField();
        if (held || !changes.length)
            return;
        undone = undone.concat([changes[changes.length - 1]]);
        change(changes.slice(0, -1));
    }

    /*! Makes the change again that was taken back last. */
    function redo() {
        settleField();
        if (held || !undone.length)
            return;
        const again = undone[undone.length - 1];
        undone = undone.slice(0, -1);
        change(changes.concat([again]));
    }

    // Goes where a link leads, after a question when that is not in the document.
    function open(link: var) {
        if (link.page !== undefined) {
            follow(link.page, link.top);
        } else if (link.named) {
            const pages = { NextPage: current + 1, PrevPage: current - 1, FirstPage: 0, LastPage: sizes.length - 1 };
            follow(pages[link.named], 0);
        } else if (link.uri) {
            leaving.uri = link.uri;
            leaving.visible = true;
        } else {
            notice = qsTr("This link would start something or open another file. It is not followed.");
        }
    }

    /*! Selects nothing any more. */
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

    /*! Selects all pages. */
    function selectAll() {
        const end = sizes[sizes.length - 1];
        if (end)
            select({ page: 0, x: 0, y: 0 }, { page: sizes.length - 1, x: end[0], y: end[1] }, "letters");
    }

    // Asks what is selected on the pages that are seen, or on all of them.
    function learn(all: bool, then: var) {
        const chosen = selection, parts = Pages.parts(sizes, chosen.from, chosen.to);
        const known = {};
        gathered = 0;
        for (const part of parts) {
            const key = JSON.stringify([part.start, part.end, chosen.style]);
            // What was selected there before stays until the answer comes.
            known[part.page] = selected[part.page] ?? { key: "", text: "", areas: [] };
            if (known[part.page].key === key || !all && (part.page < first || part.page > last))
                continue;
            reader.ask(Object.assign({ do: "select", style: chosen.style }, part), answer => {
                if (selection !== chosen)
                    return;
                selected[part.page] = { key: key, text: answer.text ?? "", areas: answer.areas ?? [],
                                        failed: !!answer.problem };
                if (part.page >= first - 1 && part.page <= last + 1)
                    selected = Object.assign({}, selected);
                if (all && (gathered += selected[part.page].text.length) > mostCopied) {
                    reader.forget("select");
                    gathered = 0;
                    gathering = false;
                    deselect();
                    notice = qsTr("That is too much text at once.");
                }
            }, !!all);
        }
        selected = known;
        if (then)
            reader.ask({ do: "links", page: parts[0].page }, () => {
                if (selection === chosen)
                    then(parts);
                else
                    gathering = false;
            }, true);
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

    /*! Shows the bar to find something. */
    function find() {
        settleField();
        // One that is found later is not to take what is typed.
        ++fieldSearch;
        finding = sizes.length > 0;
        if (finding)
            bar.takeFocus();
    }

    /*! Goes to the next place with the text in the bar, or to the one before. */
    function seek(back: bool) {
        const text = bar.text, step = back ? -1 : 1;
        if (gathering)
            return;
        notice = "";
        ++search;
        reader.forget("find");
        if (found && soughtText === text && found.places[present + step]) {
            present += step;
            showFound();
            return;
        }
        // From the page after the present place, or from the one that is seen.
        const start = found && soughtText === text ? found.page + step : current;
        soughtText = text;
        look(start, step, text, sizes.length, search);
    }

    // Looks at one page after the other, as many as are left, and gives way to what is more urgent between them.
    function look(page: int, step: int, text: string, left: int, asked: int) {
        const at = (page + sizes.length) % sizes.length;
        if (left === 0) {
            found = null;
            notice = qsTr("Not found.");
            return;
        }
        reader.ask({ do: "find", page: at, text: text }, answer => {
            if (asked !== search || !finding)
                return;
            if (!answer.places?.length) {
                look(at + step, step, text, left - 1, asked);
                return;
            }
            found = { page: at, places: answer.places };
            present = step > 0 ? 0 : answer.places.length - 1;
            notice = "";
            showFound();
        }, true);
    }

    // Moves the pages so that the present place that was found is seen.
    function showFound() {
        reveal(found.page, found.places[present][0]);
    }

    // Moves the pages so that an area on one of them is seen.
    function reveal(page: int, area: var) {
        const box = places.boxes[page];
        const x = box.x + area[0] * scale, y = box.y + area[1] * scale;
        const inside = y > view.contentY + 20 && y + area[3] * scale < view.contentY + view.height - 20
            && x > view.contentX && x + area[2] * scale < view.contentX + view.width;
        if (!inside)
            moveTo(x - view.width / 2, y - view.height / 3);
    }

    // Shows a file that was chosen, in another window when this one has a file.
    function openFile(uri: string) {
        const chosen = Listing.pathOf(uri);
        if (path !== "" || chosen === "") {
            // mgem-pdf finds the path of one on another computer.
            anotherAsked(uri);
            return;
        }
        path = chosen;
        read();
    }

    Component.onCompleted: path === "" ? picker.open("") : read()

    title: path === "" ? qsTr("PDF") : Listing.shown(Listing.nameOf(Listing.uriOf(path)))
        + (changed ? " *" : "")
    info: notice || (saving && wish ? (reader?.done === 1 ? qsTr("Saving...")
            : (reader?.done >= 0 ? qsTr("Looking at the pages before signing: %1 %.").arg(Math.floor(reader.done * 100))
                : qsTr("Signing...")) + " " + qsTr("Escape gives it up."))
        : saving ? qsTr("Working...") : arranging ? qsTr("Pages: %1, chosen: %2").arg(grid.order.length)
        .arg(grid.chosen.length) : "") || mouse.hint || (sizes.length
        ? qsTr("Page %1 of %2").arg(current + 1).arg(sizes.length) + "  " + Math.round(scale / paper * 100) + " %"
            + (black.length ? "  " + qsTr("To be redacted: %1").arg(black.length) : "")
            + (signatures.length ? "  " + Signatures.brief(signatures) : "")
        : problem || path === "" ? "" : qsTr("Reading..."))
    implicitWidth: 820
    implicitHeight: 760
    flickable: arranging ? grid.view : view
    // While pages are arranged its button leads back to the document.
    onCloseRequested: arranging && !saving ? cancelArranging() : leave()
    // Closed from outside, such as by a key of the desktop. It comes back when it has to ask.
    onClosed: {
        visible = false;
        Qt.callLater(leave);
    }

    Component {
        id: maker
        PdfReader {
            folder: win.work
            onBroken: win.notice = win.changed ? qsTr("The reader has stopped. The changes can still be saved.")
                : qsTr("The reader has stopped. F5 reads the file again.")
            // Those that are seen, then the one after and the one before.
            wanted: {
                if (win.arranging)
                    return grid.wanted;
                const pages = [];
                for (let page = win.first; page <= win.last; ++page)
                    pages.push(page);
                return pages.concat(win.last + 1, win.first - 1).filter(page => win.sizes[page])
                    .map(page => win.wantFor(page));
            }
        }
    }

    // Returns what to ask the reader for to draw a page as it is shown.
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
        visible: !win.arranging
        onContentYChanged: {
            win.aimed = -1;
            win.spot = null;
            // While the layout changes it can be moved by the view itself.
            if (win.before.boxes === win.places.boxes)
                win.before.y = contentY;
        }

        MouseArea {
            id: mouse

            property var from: null
            property string style: "letters"
            property var link: null
            property var under: null
            property var mark: null
            property string hint: ""
            // How far it is from the view's edge, for text beyond it.
            property real beyond: 0
            property real lastPress: 0
            // Where the pointer is in the view, which moves under it.
            property point at

            function placeAt(x: real, y: real): var {
                return Pages.placeAt(win.places.boxes, win.scale, x, y);
            }

            width: view.contentWidth
            height: view.contentHeight
            enabled: win.sizes.length > 0
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            preventStealing: true
            cursorShape: win.boxing ? Qt.CrossCursor
                : link || mark || under && !["text", "lines", "secret"].includes(under.kind) ? Qt.PointingHandCursor
                : Qt.IBeamCursor

            onPressed: event => {
                if (win.placing?.lines.length)
                    return;
                win.settleField();
                win.fieldBefore = null;
                view.forceActiveFocus();
                win.notice = "";
                win.spot = win.pointed = win.blackPointed = null;
                if (event.button === Qt.RightButton) {
                    win.spot = placeAt(event.x, event.y);
                    win.blackPointed = Redaction.placeAt(win.black, win.spot.page, win.spot.x, win.spot.y);
                    win.pointed = win.markAt(event.x, event.y);
                    menu.openAt(view, event.x - view.contentX, event.y - view.contentY);
                    return;
                }
                const before = win.selection?.from ?? from, here = placeAt(event.x, event.y);
                from = here;
                if (win.boxing)
                    return;
                // A third click soon after a second takes the line.
                const third = style === "words" && Date.now() - lastPress < Qt.styleHints.mouseDoubleClickInterval;
                style = third ? "lines" : "letters";
                if (event.modifiers & Qt.ShiftModifier && before)
                    win.select(from = before, here, "letters");
                else if (third)
                    win.select(from, from, style);
                else
                    win.deselect();
            }
            onDoubleClicked: event => {
                if (event.button !== Qt.LeftButton || win.boxing)
                    return;
                style = "words";
                lastPress = Date.now();
                from = placeAt(event.x, event.y);
                win.select(from, from, style);
            }
            onPositionChanged: event => {
                if (pressedButtons & Qt.LeftButton && from && win.boxing) {
                    // It stays on the page that it began on.
                    const to = Pages.placeOn(win.places.boxes, win.scale, from.page, event.x, event.y);
                    win.box = { page: from.page, areas: [Redaction.areaOf(from, to)] };
                } else if (pressedButtons & Qt.LeftButton && from) {
                    at = Qt.point(event.x - view.contentX, event.y - view.contentY);
                    beyond = at.y < 0 ? at.y : at.y > view.height ? at.y - view.height : 0;
                    const to = placeAt(event.x, event.y);
                    // A hand that shakes does not select.
                    if (win.selection || Math.abs(to.x - from.x) + Math.abs(to.y - from.y) > 3 || to.page !== from.page)
                        win.select(from, to, style);
                } else {
                    link = win.linkAt(event.x, event.y);
                    under = win.fieldAt(event.x, event.y);
                    const found = win.markAt(event.x, event.y);
                    mark = !under && found && win.readable(found) ? found : null;
                    hint = link?.uri ?? Listing.shown(under?.name ?? mark?.text.slice(0, 200) ?? "");
                }
            }
            onReleased: event => {
                beyond = 0;
                if (win.placing)
                    return;
                if (win.boxing && event.button === Qt.LeftButton) {
                    const drawn = win.box;
                    win.box = null;
                    // A hand that shakes draws nothing.
                    if (drawn && drawn.areas[0][2] > 2 && drawn.areas[0][3] > 2)
                        win.redact([drawn], false);
                    return;
                }
                if (event.button !== Qt.LeftButton || win.selection)
                    return;
                const link = win.linkAt(event.x, event.y), entry = win.fieldAt(event.x, event.y);
                const mark = win.markAt(event.x, event.y);
                if (entry) {
                    win.enterField(entry);
                    if (win.field)
                        win.pressField();
                } else if (link) {
                    win.open(link);
                } else if (mark && win.readable(mark)) {
                    win.openMark(mark);
                }
            }
            onExited: { link = under = mark = null; hint = ""; }

            Timer {
                interval: 30
                repeat: true
                running: mouse.beyond !== 0 && mouse.pressed
                onTriggered: {
                    win.scroll(Math.max(-40, Math.min(40, mouse.beyond / 2)));
                    win.select(mouse.from, mouse.placeAt(view.contentX + mouse.at.x, view.contentY + mouse.at.y),
                        mouse.style);
                }
            }
        }

        // The pages that are seen, and one more on each side.
        Repeater {
            model: ScriptModel {
                values: Array.from({ length: win.last - win.first + 3 }, (_, by) => win.first - 1 + by)
                    .filter(page => win.sizes[page])
            }

            PdfPage {
                required property int modelData
                readonly property var box: win.places.boxes[modelData] ?? { x: 0, y: 0, width: 0, height: 0 }
                readonly property var drawn: win.sizes[modelData] && win.reader
                    ? win.reader.drawn[win.reader.keyOf(win.wantFor(modelData))] : undefined
                x: win.pixels.snap(box.x)
                y: win.pixels.snap(box.y)
                width: win.pixels.snap(box.width)
                height: win.pixels.snap(box.height)
                enlarged: win.scale
                pixels: win.pixels
                picture: drawn?.file ?? ""
                failed: drawn?.file === ""
                selected: win.selected[modelData]?.areas ?? []
                found: win.finding && win.found?.page === modelData ? [].concat(...win.found.places) : []
                present: win.found?.page === modelData ? win.found.places[win.present] ?? [] : []
                black: [].concat(...win.black.concat(win.box ?? []).filter(place => place.page === modelData)
                    .map(place => place.areas))
                fields: (win.fields[modelData] ?? []).filter(win.fillable).map(entry => entry.area)
            }
        }

        FieldEditor {
            id: editor
            readonly property var box: win.places.boxes[win.field?.page ?? 0] ?? { x: 0, y: 0 }
            // The words of a note stand below what they belong to, and are as large at every size of the page.
            readonly property var under: win.field?.under ?? null
            readonly property var area: win.field?.area ?? [0, 0, 0, 0]
            x: win.pixels.snap(under ? Math.max(8, Math.min(view.contentWidth - width - 8,
                box.x + under[0] * win.scale)) : box.x + area[0] * win.scale)
            y: win.pixels.snap(under ? Math.min(view.contentHeight - height - 8,
                box.y + (under[1] + under[3]) * win.scale + 6) : box.y + area[1] * win.scale)
            width: win.pixels.snap(under ? win.noteWidth : area[2] * win.scale)
            height: win.pixels.snap(under ? win.noteHeight : area[3] * win.scale)
            below: view.contentY + view.height - y
            enlarged: under ? 1 : win.scale
            pixels: win.pixels
            field: win.field
            onStepped: by => win.step(by)
            onAccepted: win.settleField()
            onPressed: win.pressField()
        }

        Placer {
            id: placer
            readonly property var box: win.places.boxes[win.placing?.page ?? 0] ?? { x: 0, y: 0, width: 0, height: 0 }
            x: win.pixels.snap(box.x)
            y: win.pixels.snap(box.y)
            width: box.width
            height: box.height
            visible: win.placing !== null
            size: win.sizes[win.placing?.page ?? 0] ?? [0, 0]
            enlarged: win.scale
            drawing: win.placing?.drawing ?? null
            lines: win.placing?.lines ?? []
            pixels: win.pixels
            onSettled: win.settlePlacing()
            onRefused: win.leavePlacing()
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
        color: Theme.error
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

        Button {
            objectName: "redactall"
            text: qsTr("Redact all")
            enabled: bar.text.trim() !== "" && !win.held && !win.gathering
            pixels: win.pixels
            onClicked: win.redactAll()
        }
    }

    PageGrid {
        id: grid
        anchors.fill: parent
        visible: win.arranging
        // It is not changed while it is being saved.
        enabled: !win.saving
        sizes: win.sizes
        drawnFor: want => win.reader?.drawn[win.reader.keyOf(want)]
        pixels: win.pixels
        onOpened: at => win.finishArranging(order[at].page)
        onMenuRequested: (x, y) => pagesPopup.openAt(grid, x, y)
        onRefused: reason => win.notice = reason
        onActed: win.notice = ""

        Button {
            objectName: "save"
            text: qsTr("Save as...")
            enabled: grid.changed
            pixels: win.pixels
            onClicked: win.save()
        }
        Button {
            objectName: "cancel"
            text: qsTr("Cancel")
            pixels: win.pixels
            onClicked: win.cancelArranging()
        }
        Button { objectName: "done"; text: qsTr("Done"); pixels: win.pixels; onClicked: win.finishArranging(-1) }
    }

    // Keys for reading. The box in the bar has the letters while something is typed there.
    component Key: Shortcut {
        enabled: !win.arranging && !(win.finding && bar.typing) && !menu.visible && !win.field && !win.placing
    }
    component ReadingKey: Shortcut { enabled: !win.arranging }
    component PagesKey: Shortcut { enabled: win.arranging && !win.saving && !pagesPopup.visible }

    Key { sequence: "Tab"; onActivated: win.step(1) }
    Key { sequence: "Shift+Tab"; onActivated: win.step(-1) }
    Key { sequences: [StandardKey.Undo]; onActivated: win.undo() }
    Key { sequences: ["Ctrl+Y", "Ctrl+Shift+Z"]; onActivated: win.redo() }
    ReadingKey { sequences: [StandardKey.Save, "Ctrl+Shift+S"]; onActivated: win.save() }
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
    Key { sequence: "0"; onActivated: win.fitWidth() }
    Key { sequence: "1"; onActivated: win.resetSize() }
    Key { sequence: "2"; onActivated: win.fitWindow() }
    ReadingKey { sequences: ["Ctrl++", "Ctrl+="]; onActivated: win.enlargeBy(1.25) }
    ReadingKey { sequence: "Ctrl+-"; onActivated: win.enlargeBy(0.8) }
    ReadingKey { sequence: "Ctrl+0"; onActivated: win.resetSize() }
    ReadingKey { sequence: "Alt+Left"; onActivated: win.back() }
    Key { sequence: "Ctrl+H"; onActivated: if (win.selection) win.highlight(win.selection, "") }
    Key { sequence: "Ctrl+E"; onActivated: win.redactSelected() }
    Key { sequence: "Ctrl+Shift+E"; onActivated: win.boxing ? win.stopBoxing() : win.startBoxing() }
    Key { sequence: "Ctrl+M"; onActivated: if (win.sizes.length) win.annotate() }
    Key { sequences: [StandardKey.Copy]; onActivated: win.copy() }
    Key { sequences: [StandardKey.SelectAll]; onActivated: win.selectAll() }
    Shortcut { sequences: [StandardKey.Open]; onActivated: picker.open(win.folder) }
    ReadingKey { sequences: [StandardKey.Find]; onActivated: win.find() }
    ReadingKey { sequence: "F3"; onActivated: win.finding ? bar.find(false) : win.find() }
    ReadingKey { sequence: "Shift+F3"; onActivated: win.finding ? bar.find(true) : win.find() }
    ReadingKey { sequence: "Ctrl+G"; onActivated: win.askPage() }
    ReadingKey { sequences: [StandardKey.Refresh]; onActivated: win.readAgain() }
    Shortcut { sequences: [StandardKey.Close]; onActivated: win.leave() }
    ReadingKey { sequence: "F4"; onActivated: win.arrange() }
    PagesKey { sequence: "F4"; onActivated: win.finishArranging(-1) }
    PagesKey {
        enabled: win.arranging && !win.saving && !pagesPopup.visible && !grid.dragging
        sequences: [StandardKey.Cancel]
        onActivated: win.finishArranging(-1)
    }
    PagesKey { sequences: [StandardKey.Save, "Ctrl+Shift+S"]; onActivated: win.save() }
    PagesKey { sequences: [StandardKey.SelectAll]; onActivated: grid.selectAll() }
    PagesKey { sequences: [StandardKey.Undo]; onActivated: grid.undo() }
    PagesKey { sequences: ["Ctrl+Y", "Ctrl+Shift+Z"]; onActivated: grid.redo() }
    ReadingKey {
        // With the menu open it closes only that.
        enabled: !win.arranging && !menu.visible
        sequences: [StandardKey.Cancel]
        onActivated: {
            if (win.saving && win.wish) {
                win.reader.giveUp();
            } else if (win.field) {
                win.leaveField();
            } else if (win.placing) {
                win.leavePlacing();
            } else if (win.boxing) {
                win.notice = "";
                win.stopBoxing();
            } else if (win.finding) {
                win.finding = false;
                view.forceActiveFocus();
            } else if (win.selection) {
                win.notice = "";
                win.deselect();
            } else {
                win.leave();
            }
        }
    }

    readonly property string folder: path === "" ? "" : Listing.parentOf(Listing.uriOf(path))

    // Asks for the number of a page to go to.
    function askPage() {
        if (sizes.length)
            going.askFor(String(current + 1), 20);
    }

    AppMenu {
        id: fileMenu
        title: qsTr("File")

        MenuItem { text: qsTr("Open..."); keys: "^O"; onTriggered: picker.open(win.folder) }
        MenuItem {
            text: qsTr("Read again")
            keys: "F5"
            enabled: win.path !== "" && !win.arranging && !win.held
            onTriggered: win.readAgain()
        }
        MenuItem {
            text: qsTr("Signatures...")
            enabled: win.signatures.length > 0
            onTriggered: signers.visible = true
        }
        MenuItem { line: true }
        MenuItem {
            text: qsTr("Save as...")
            keys: "^S"
            enabled: (win.changed || editor.changed) && !win.held
            onTriggered: win.save()
        }
        MenuItem {
            text: qsTr("Sign with certificate...")
            enabled: win.sizes.length > 0 && !win.arranging && !win.held
            onTriggered: win.signDocument()
        }
        MenuItem { line: true }
        MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.leave() }
    }

    component PdfItem: MenuItem { enabled: win.sizes.length > 0 && !win.arranging }
    component PagesItem: MenuItem { enabled: win.arranging && grid.chosen.length > 0 && !win.held }

    AppMenu {
        id: editMenu
        title: qsTr("Edit")

        MenuItem {
            text: qsTr("Undo")
            keys: "^Z"
            enabled: !win.arranging && !win.held && (win.changes.length > 0 || editor.changed)
            onTriggered: win.undo()
        }
        MenuItem {
            text: qsTr("Redo")
            keys: "^Y"
            enabled: !win.arranging && !win.held && win.undone.length > 0
            onTriggered: win.redo()
        }
        MenuItem { line: true }
        PdfItem { text: qsTr("Next field"); keys: "Tab"; onTriggered: win.step(1) }
        MenuItem {
            text: qsTr("Highlight")
            keys: "^H"
            enabled: win.selection !== null && !win.held
            onTriggered: win.highlight(win.selection, "")
        }
        MenuItem {
            text: qsTr("Add note...")
            keys: "^M"
            enabled: win.sizes.length > 0 && !win.arranging && !win.held
            onTriggered: win.annotate()
        }
        MenuItem {
            text: qsTr("Draw signature...")
            enabled: win.sizes.length > 0 && !win.arranging && !win.held
            onTriggered: drawer.open()
        }
        MenuItem {
            text: qsTr("Redact")
            keys: "^E"
            enabled: win.selection !== null && !win.held && !win.gathering
            onTriggered: win.redactSelected()
        }
        MenuItem {
            text: qsTr("Redact with boxes")
            keys: "Shift+^E"
            enabled: win.sizes.length > 0 && !win.arranging && !win.held
            checked: win.boxing
            onTriggered: win.boxing ? win.stopBoxing() : win.startBoxing()
        }
        MenuItem { line: true }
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
        MenuItem {
            text: qsTr("Back")
            keys: "Alt+Left"
            enabled: win.past.length > 0 && !win.arranging
            onTriggered: win.back()
        }
        MenuItem { line: true }
        PdfItem { text: qsTr("Zoom in"); keys: "+"; onTriggered: win.enlargeBy(1.25) }
        PdfItem { text: qsTr("Zoom out"); keys: "-"; onTriggered: win.enlargeBy(0.8) }
        PdfItem {
            text: qsTr("Fit to width")
            keys: "0"
            checked: win.zoom === 0
            onTriggered: win.fitWidth()
        }
        PdfItem {
            text: qsTr("Fit to window")
            keys: "2"
            checked: win.zoom < 0
            onTriggered: win.fitWindow()
        }
        PdfItem {
            text: qsTr("Reset size")
            keys: "^0"
            checked: win.zoom === 1
            onTriggered: win.resetSize()
        }
    }

    AppMenu {
        id: pagesMenu
        title: qsTr("Pages")

        MenuItem {
            text: qsTr("Arrange pages")
            keys: "F4"
            checked: win.arranging
            enabled: win.sizes.length > 0 && !win.saving
            onTriggered: win.arranging ? win.finishArranging(-1) : win.arrange()
        }
        MenuItem { line: true }
        PagesItem { text: qsTr("Turn right"); keys: "R"; onTriggered: grid.turn(90) }
        PagesItem { text: qsTr("Turn left"); keys: "Shift+R"; onTriggered: grid.turn(-90) }
        PagesItem { text: qsTr("Take out"); keys: "Del"; onTriggered: grid.takeOut() }
        PagesItem { text: qsTr("Move to the beginning"); onTriggered: grid.move(0) }
        PagesItem { text: qsTr("Move to the end"); onTriggered: grid.move(grid.order.length) }
        MenuItem { line: true }
        MenuItem {
            text: qsTr("Choose all")
            keys: "^A"
            enabled: win.arranging && !win.saving
            onTriggered: grid.selectAll()
        }
        MenuItem {
            text: qsTr("Undo")
            keys: "^Z"
            enabled: win.arranging && grid.canUndo && !win.saving
            onTriggered: grid.undo()
        }
        MenuItem {
            text: qsTr("Redo")
            keys: "^Y"
            enabled: win.arranging && grid.canRedo && !win.saving
            onTriggered: grid.redo()
        }
    }

    MenuPopup {
        id: pagesPopup
        items: Array.from(pagesMenu.items)
    }

    MenuPopup {
        id: menu
        readonly property MenuItem line: MenuItem { line: true }
        // For the mark that was pressed on.
        readonly property list<MenuItem> marking: [
            MenuItem {
                text: qsTr("Edit its note...")
                present: win.pointed !== null
                onTriggered: win.openMark(win.pointed)
            },
            MenuItem {
                text: qsTr("Remove mark")
                present: win.pointed !== null
                onTriggered: win.removeMark(win.pointed)
            },
            MenuItem {
                text: qsTr("Do not redact this")
                present: win.blackPointed !== null
                onTriggered: win.redact([win.blackPointed], true)
            },
            MenuItem { line: true; present: win.pointed !== null || win.blackPointed !== null }
        ]
        // On a mark without those of View: with them it is as high as a small screen, and would come up under the
        // pointer.
        items: [].concat(Array.from(marking), Array.from(editMenu.items),
            win.pointed || win.blackPointed ? [] : [line].concat(Array.from(viewMenu.items)))
    }

    DrawingWindow {
        id: drawer
        parentWindow: win
        onChosen: drawing => win.wish ? win.placeSignature(drawing, signer.lines) : win.placeDrawing(drawing)
        onVisibleChanged: Qt.callLater(win.settle)
    }

    Signer {
        id: signer
        parentWindow: win
        // The lines of text of the signature that is being made.
        property var lines: []
        ask: (request, then) => win.askWorking(request, then)
        onChosen: (wish, words, drawn) => {
            lines = words;
            win.signWith(wish, words, drawn);
        }
        onRefused: reason => win.tell(reason)
        onOpenChanged: Qt.callLater(win.settle)
    }

    FilePicker {
        id: picker
        parentWindow: win
        onChosen: uri => {
            if (picker.saving)
                win.keep(uri, "new");
            else
                win.openFile(uri);
        }
        onVisibleChanged: {
            if (!visible && win.path === "")
                Qt.callLater(() => { if (win.path === "") win.finished(); });
            Qt.callLater(win.settle);
        }
    }

    Question {
        id: unsaved
        parentWindow: win
        // Without an answer the window stays, and so does what is shown in it.
        property bool given: false
        title: qsTr("Not saved")
        text: qsTr("Save the changes to \"%1\"?").arg(Listing.shown(Listing.nameOf(Listing.uriOf(win.path))))
        answer: qsTr("Save as...")
        other: qsTr("Don't save")
        onAnswered: { given = true; win.save(); }
        onOthered: win.closing ? win.finished() : win.rereading ? win.read() : win.stopArranging()
        onVisibleChanged: {
            if (visible)
                given = false;
            else
                Qt.callLater(() => { win.rereading = false; if (!given) win.closing = false; });
        }
    }

    Question {
        id: hiding
        parentWindow: win
        // What the document holds that is not shown, as read.py tells it, and whether someone has signed it.
        property var kinds: ({})
        property bool signed: false
        title: qsTr("Not all is shown")
        text: Signatures.unseen(kinds)
        answer: qsTr("Go on")
        onAnswered: win.warn(signed)
        onVisibleChanged: Qt.callLater(win.settle)
    }

    Question {
        id: signature
        parentWindow: win
        title: qsTr("Signed document")
        text: (win.arranging && grid.changed
            ? qsTr("This document is signed. With its pages changed the signature is no longer valid.")
            : qsTr("This document is signed. What you added was not there then, and the signature may no longer "
                + "be taken for valid.")) + " "
            + qsTr("The file as it is now keeps its signature, unless you replace it.")
        answer: qsTr("Go on")
        onAnswered: win.goOn()
        onVisibleChanged: Qt.callLater(win.settle)
    }

    Question {
        id: signers
        parentWindow: win
        title: qsTr("Signatures")
        text: Signatures.report(win.signatures, date => Format.moment(date))
        cancellable: false
    }

    Question {
        id: final
        parentWindow: win
        property bool signed: false
        readonly property var places: win.blackKept()
        title: qsTr("Redact")
        text: qsTr("To become black: %1. In the new file nothing is left of what was there.").arg(win.amount(places))
            + "\n\n"
            + qsTr("These pages become pictures. Bookmarks, notes, attached files, addresses of links and the details "
                + "of the document are left out, and forms can no longer be filled in.")
            + (signed ? " " + qsTr("The signature is lost.") : "") + "\n\n"
            + qsTr("The document as it is now stays, with everything in it.")
        answer: qsTr("Go on")
        onAnswered: win.goOn()
        onVisibleChanged: Qt.callLater(win.settle)
    }

    Question {
        id: over
        parentWindow: win
        // Whether it is the document itself, and what it leads to when it is a link.
        property bool own: false
        property string target: ""
        title: qsTr("Save as")
        text: (!own ? qsTr("There is a file \"%1\" already. Is it to be replaced?")
            : win.arranging && grid.order.length < win.sizes.length
            ? qsTr("Replace \"%1\" itself? The pages that were taken out are then gone.")
            : qsTr("Replace \"%1\" itself?")).arg(Listing.shown(Listing.nameOf(win.target)))
            + (target ? "\n\n" + qsTr("It is a link. What is replaced is %1.").arg(Listing.shown(target)) : "")
        answer: qsTr("Replace")
        onAnswered: win.keep(win.target, "unchanged")
        onVisibleChanged: Qt.callLater(win.settle)
    }

    Question {
        id: outside
        parentWindow: win
        title: qsTr("Changed elsewhere")
        text: qsTr("Another program has changed \"%1\" or taken it away since it was opened. Save yours in its place?")
            .arg(Listing.shown(Listing.nameOf(win.target)))
        answer: qsTr("Save mine")
        onAnswered: win.keep(win.target, "any")
        onVisibleChanged: Qt.callLater(win.settle)
    }

    Question {
        id: locked
        parentWindow: win
        title: qsTr("Password")
        typing: true
        secret: true
        answer: qsTr("Open")
        property bool given: false
        // Says why nothing is shown when no password was given.
        function settle() {
            if (!given && !visible)
                win.problem = qsTr("This PDF is locked. F5 asks for its password again.");
        }
        onAnswered: {
            given = true;
            win.unlock(entry);
            entry = "";
        }
        onVisibleChanged: {
            if (visible)
                given = false;
            else
                Qt.callLater(settle);
        }
    }

    Question {
        id: leaving
        parentWindow: win
        property string uri
        // The start of a long one says where it goes, and the buttons stay on the screen.
        readonly property string brief: uri.length <= 300 ? uri
            : qsTr("%1... and %2 more letters").arg(uri.slice(0, 300)).arg(uri.length - 300)
        title: qsTr("Leave the document")
        text: (/^mailto:/i.test(uri) ? qsTr("Write a mail to %1? The link has:")
            : qsTr("Open a page of %1 in the browser? The address is:")).arg(Pages.hostOf(uri)) + "\n\n" + brief
        answer: qsTr("Open")
        onAnswered: Quickshell.execDetached(Listing.openCommand(uri))
    }

    Question {
        id: going
        parentWindow: win
        title: qsTr("Go to page")
        text: qsTr("The number of the page, 1 to %1.").arg(win.sizes.length)
        typing: true
        answer: qsTr("Go")
        onAnswered: if (/^\d{1,6}$/.test(entry.trim())) win.follow(Number(entry) - 1, 0)
    }
}
