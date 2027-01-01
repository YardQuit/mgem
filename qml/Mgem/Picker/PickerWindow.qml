// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Mgem.Choosing
import Mgem.Files
import Mgem.Menus
import Mgem.Settings
import Mgem.Text
import Mgem.Toolkit
import "ColourForms.js" as ColourForms
import "Palettes.js" as Palettes

/*!
    The colours that the person has kept, in palettes, and MGEM's own. The chosen one is written in all forms, and
    compared with another. New ones are taken from the screen with the magnifier, or pasted.
*/
SmallWindow {
    id: win

    required property Settings settings

    /*! The window is done with. */
    signal finished

    /*! The place of the palette that is shown among the kept ones, or -1 for MGEM's. */
    property int place: 0
    /*! The chosen colour, as "#rrggbb", or empty. */
    property string chosen
    /*! What it is compared with. */
    property string other: "#ffffff"
    property string note: ""

    readonly property var own: Palette.palette(settings.colours)
    readonly property var palette: place < 0
        ? { name: "", colours: Palette.keys().map(name => ({ colour: own[name], name: name })) }
        : kept.palettes[place] ?? kept.palettes[0]
    readonly property var entry: palette.colours.find(one => one.colour === chosen) ?? null
    readonly property string form: settings.values.pickerForm

    readonly property var formNames: ({ hex: qsTr("Hex"), rgb: qsTr("Decimal"), hsl: "HSL", hsv: "HSV", oklch: "OKLCH",
        unit: qsTr("0 to 1") })

    // Another program can have taken the shown one away.
    onPaletteChanged: if (!entry) chosen = palette.colours[0]?.colour ?? ""

    function titleOf(at: int): string {
        return at < 0 ? qsTr("MGEM's palette") : at === 0 ? qsTr("Picked")
            : kept.palettes[at]?.name || qsTr("Without a name");
    }

    function show(at: int) {
        note = "";
        place = at;
        chosen = palette.colours[0]?.colour ?? "";
    }

    function change(what: var): bool {
        note = kept.save(what);
        return note === "";
    }

    // Keeps a colour in the shown palette, or among those picked when MGEM's is shown, and chooses it.
    function keep(colour: string) {
        if (place < 0)
            place = 0;
        const at = place;
        if (change(palettes => Palettes.withColour(palettes, at, colour, "")))
            chosen = colour;
    }

    function copy(as: string) {
        const text = ColourForms.written(chosen, as);
        Quickshell.clipboardText = text;
        note = qsTr("Copied: %1").arg(text);
    }

    function paste() {
        const colour = ColourForms.read(Quickshell.clipboardText);
        if (colour)
            keep(colour);
        else
            note = qsTr("What is copied is no colour, such as #35a152 or rgb(53, 161, 82).");
    }

    /*! The menus of the program, a list of AppMenu. */
    readonly property var menus: [fileMenu, colourMenu]

    title: qsTr("Colours")
    info: note || (palette.colours.length === 1 ? qsTr("1 colour") : qsTr("%1 colours").arg(palette.colours.length))
    flickable: page
    implicitWidth: Math.min(Theme.fontSize * 62, room.width)
    implicitHeight: Math.min(Theme.fontSize * 42, room.height)
    least: Qt.size(Math.min(implicitWidth, Theme.fontSize * 50), Math.min(implicitHeight, Theme.fontSize * 30))
    onCloseRequested: finished()
    onClosed: finished()

    KeptColours { id: kept }

    ScreenPick { id: picking; onPicked: colour => win.keep(colour) }

    Shortcut { sequences: [StandardKey.Close, StandardKey.Cancel]; onActivated: win.finished() }
    Shortcut { sequence: "P"; onActivated: win.pickItem.triggered() }
    Shortcut { sequences: [StandardKey.Copy]; enabled: win.copyItem.enabled; onActivated: win.copyItem.triggered() }
    Shortcut { sequences: [StandardKey.Paste]; onActivated: win.paste() }
    Shortcut { sequences: [StandardKey.New]; enabled: win.newItem.enabled; onActivated: win.newItem.triggered() }
    Shortcut { sequence: "F2"; enabled: win.nameItem.enabled; onActivated: win.nameItem.triggered() }
    Shortcut {
        sequences: [StandardKey.Delete]
        enabled: win.deleteItem.enabled
        onActivated: win.deleteItem.triggered()
    }

    readonly property MenuItem pickItem: MenuItem {
        text: qsTr("Pick from the screen")
        keys: "P"
        enabled: !picking.running
        onTriggered: { win.note = ""; picking.start(); }
    }
    readonly property MenuItem copyItem: MenuItem {
        text: qsTr("Copy")
        keys: "^C"
        enabled: win.chosen !== ""
        onTriggered: win.copy(win.form)
    }
    readonly property MenuItem pasteItem: MenuItem { text: qsTr("Paste"); keys: "^V"; onTriggered: win.paste() }
    readonly property MenuItem nameItem: MenuItem {
        text: qsTr("Name...")
        keys: "F2"
        enabled: win.place >= 0 && win.entry !== null
        onTriggered: naming.about("colour", qsTr("A name for %1:").arg(win.chosen), win.entry.name)
    }
    readonly property MenuItem deleteItem: MenuItem {
        text: qsTr("Delete")
        keys: "Del"
        enabled: win.place >= 0 && win.entry !== null
        onTriggered: {
            const at = win.place, colour = win.chosen, colours = win.palette.colours;
            const index = colours.findIndex(one => one.colour === colour);
            const next = colours[index + 1] ?? colours[index - 1];
            if (win.change(palettes => Palettes.withoutColour(palettes, at, colour)))
                win.chosen = next?.colour ?? "";
        }
    }
    readonly property MenuItem compareItem: MenuItem {
        text: qsTr("Compare others with it")
        enabled: win.chosen !== ""
        onTriggered: win.other = win.chosen
    }
    readonly property MenuItem accentItem: MenuItem {
        text: qsTr("Use as accent colour")
        enabled: win.chosen !== ""
        onTriggered: win.note = win.settings.save({ accentColour: win.chosen })
            || qsTr("%1 is the accent colour.").arg(win.chosen)
    }
    readonly property MenuItem newItem: MenuItem {
        text: qsTr("New palette...")
        keys: "^N"
        enabled: kept.palettes.length < Palettes.mostPalettes
        onTriggered: naming.about("new", qsTr("The name of the new palette:"), "")
    }

    AppMenu {
        id: fileMenu
        title: qsTr("Palette")
        items: [win.newItem, rename, remove, line, text, gimp, another, close]
        readonly property MenuItem line: MenuItem { line: true }
        readonly property MenuItem another: MenuItem { line: true }
        readonly property MenuItem rename: MenuItem {
            text: qsTr("Rename...")
            enabled: win.place > 0
            onTriggered: naming.about("palette", qsTr("Another name for \"%1\":").arg(win.titleOf(win.place)),
                win.palette.name)
        }
        readonly property MenuItem remove: MenuItem {
            text: win.place === 0 ? qsTr("Empty...") : qsTr("Delete...")
            enabled: win.place > 0 || win.place === 0 && win.palette.colours.length > 0
            onTriggered: removing.visible = true
        }
        readonly property MenuItem text: MenuItem {
            text: qsTr("Save as text...")
            enabled: win.palette.colours.length > 0
            onTriggered: picker.ask(".txt")
        }
        readonly property MenuItem gimp: MenuItem {
            text: qsTr("Save as GIMP palette...")
            enabled: win.palette.colours.length > 0
            onTriggered: picker.ask(".gpl")
        }
        readonly property MenuItem close: MenuItem { text: qsTr("Close"); keys: "^W"; onTriggered: win.finished() }
    }
    AppMenu {
        id: colourMenu
        title: qsTr("Colour")
        items: [win.pickItem, line, win.copyItem, win.pasteItem, win.nameItem, win.deleteItem, another,
            win.compareItem, win.accentItem]
        readonly property MenuItem line: MenuItem { line: true }
        readonly property MenuItem another: MenuItem { line: true }
    }
    MenuPopup {
        id: popup
        readonly property MenuItem line: MenuItem { line: true }
        items: [win.copyItem, win.nameItem, win.deleteItem, line, win.compareItem, win.accentItem]
    }

    Question {
        id: naming
        parentWindow: win
        property string what
        function about(what: string, words: string, name: string) {
            naming.what = what;
            text = words;
            askFor(name, name.length);
        }
        title: what === "new" ? qsTr("New palette") : qsTr("Name")
        typing: true
        onAnswered: {
            const name = entry, at = win.place, colour = win.chosen;
            if (what === "colour")
                win.change(palettes => Palettes.withName(palettes, at, colour, name));
            else if (what === "palette")
                win.change(palettes => Palettes.renamed(palettes, at, name));
            else if (win.change(palettes => Palettes.withPalette(palettes, name, [])))
                win.show(kept.palettes.length - 1);
        }
    }

    Question {
        id: removing
        parentWindow: win
        title: win.place === 0 ? qsTr("Empty") : qsTr("Delete")
        text: win.place === 0 ? qsTr("Take away all colours that were picked?")
            : qsTr("Delete the palette \"%1\" with its colours?").arg(win.titleOf(win.place))
        answer: title
        onAnswered: {
            const at = win.place;
            if (win.change(palettes => Palettes.withoutPalette(palettes, at)))
                win.show(Math.max(0, at - 1));
        }
    }

    FilePicker {
        id: picker
        property string end
        property string text
        function ask(end: string) {
            const colours = win.palette.colours, name = win.titleOf(win.place);
            picker.end = end;
            text = end === ".gpl" ? Palettes.asGimp(name, colours)
                : Palettes.asText(colours, colour => ColourForms.written(colour, win.form));
            // No name of a palette leads to another folder or hides the file.
            save("", name.replace(/^\.|[/\\]/g, "-") + end);
        }
        parentWindow: win
        onChosen: uri => disk.saveAs(uri, text, false)
    }
    TextFile {
        id: disk
        onSaved: win.note = qsTr("Saved as %1").arg(Listing.shown(Listing.nameOf(uri)))
        onFailed: reason => win.note = reason
        onTaken: uri => { over.uri = uri; over.visible = true; }
    }
    Question {
        id: over
        parentWindow: win
        property string uri
        title: qsTr("Save as")
        text: qsTr("There is a file \"%1\" already. Is it to be replaced?").arg(Listing.shown(Listing.nameOf(uri)))
        answer: qsTr("Replace")
        onAnswered: disk.saveAs(uri, picker.text, true)
    }

    LeastHeight {
        id: page
        anchors.fill: parent
        // Room for two rows of colours and a few palettes.
        least: details.height + Theme.fontSize * 9

        PickList {
            id: list
            objectName: "palettes"
            width: win.pixels.snap(Theme.fontSize * 14)
            height: pick.y - 14
            items: kept.palettes.map((palette, at) => ({ name: Listing.shown(win.titleOf(at)), value: String(at),
                detail: String(palette.colours.length) })).concat([{ name: win.titleOf(-1), value: "-1" }])
            current: String(win.place)
            pixels: win.pixels
            clip: true
            onChosen: value => win.show(Number(value))
        }
        Button {
            id: pick
            objectName: "pick"
            x: 14
            y: win.pixels.snap(parent.height - height - 16)
            width: divider.x - 28
            text: qsTr("Pick")
            enabled: win.pickItem.enabled
            pixels: win.pixels
            onClicked: win.pickItem.triggered()
        }
        Rectangle { id: divider; x: list.width; width: win.pixels.line; height: parent.height; color: Theme.ink }

        ColourGrid {
            id: grid
            objectName: "colours"
            x: divider.x + 14
            y: 14
            width: win.pixels.snap(parent.width - x - 8)
            height: win.pixels.snap((details.visible ? details.y : corner.y) - y - 12)
            colours: win.palette.colours
            chosen: win.chosen
            focus: true
            pixels: win.pixels
            onPicked: colour => { win.note = ""; win.chosen = colour; }
            onMenuRequested: (x, y) => popup.openAt(grid, x, y)

            Label {
                width: parent.width - 12
                visible: win.palette.colours.length === 0
                wrapMode: Text.Wrap
                text: qsTr("No colours yet. Pick takes one from the screen, and Ctrl+V one that is copied.")
            }
        }

        Rectangle {
            x: divider.x
            y: win.pixels.snap(details.y - 12)
            width: parent.width - x
            height: win.pixels.line
            color: Theme.ink
        }
        ColourFacts {
            id: details
            objectName: "facts"
            x: divider.x + 16
            y: win.pixels.snap(parent.height - height - 16)
            width: win.pixels.snap(parent.width - x - 16)
            visible: win.chosen !== ""
            colour: win.chosen || "#000000"
            name: win.entry?.name ?? ""
            nearest: Palette.nearest(colour,
                Palette.names.reduce((all, name) => Object.assign(all, { [name]: win.own[name] }), {}))
            other: win.other
            form: win.form
            formNames: win.formNames
            pixels: win.pixels
            // "Close" stands beside the last buttons.
            spared: corner.width + 16
            onAsked: form => {
                if (form !== win.form)
                    win.settings.save({ pickerForm: form });
                win.copy(form);
            }
            onCompareAsked: win.compareItem.triggered()
            onAccentAsked: win.accentItem.triggered()
        }
        ButtonRow {
            id: corner
            closing: () => win.finished()
            pixels: win.pixels
        }
    }
}
