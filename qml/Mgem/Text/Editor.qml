// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit

/*! A text to edit, with the numbers of its lines beside it. */
Item {
    id: editor

    /*! Whether the text can only be looked at. */
    property bool readOnly: false
    /*! Whether it has been changed since \l load or \l keep. Undo can take that back. */
    readonly property bool modified: edit.textDocument.modified
    /*! Whether long lines go on in the next row. */
    property bool wrap: true
    /*! Whether the numbers of the lines are shown. */
    property bool numbers: true
    /*! The name of the file, which tells the colours for code. */
    property string name
    /*! Whether code has colours. That needs KDE's syntax-highlighting to be installed. */
    property bool coloured: false
    property PixelGrid pixels: PixelGrid {}
    /*! What the scroll bars of the window scroll. */
    readonly property alias view: view

    /*! Where each line begins. */
    property var starts: [0]
    readonly property int line: lineOf(edit.cursorPosition)
    readonly property int column: edit.cursorPosition - starts[line] + 1
    readonly property bool selecting: edit.selectionStart !== edit.selectionEnd
    readonly property alias canUndo: edit.canUndo
    readonly property alias canRedo: edit.canRedo
    readonly property alias canPaste: edit.canPaste
    readonly property alias cursorPosition: edit.cursorPosition

    /*! The right button was pressed at \a x, \a y. */
    signal menuRequested(x: real, y: real)

    /*! Shows another text, without anything to undo. */
    function load(text: string) {
        edit.text = text;
        edit.cursorPosition = 0;
        view.contentX = view.contentY = 0;
    }

    /*! Counts the changes, to tell whether there was one since. */
    property int changes: 0

    /*! Says that the text has been saved as it was when \l changes was \a at. */
    function keep(at: int) {
        // In both cases, or undo could come back to the text as it was opened and take it for saved.
        edit.textDocument.modified = false;
        edit.textDocument.modified = at !== changes;
    }

    // TextEdit goes to the end when it may be written in again.
    onReadOnlyChanged: {
        const at = edit.cursorPosition;
        edit.readOnly = readOnly;
        edit.cursorPosition = at;
    }

    /*!
        Returns the text. TextEdit's own property has spaces for those at which a line may not be
        broken, and so would lose them, but what is selected is told as it is.
    */
    function content(): string {
        const from = edit.selectionStart, to = edit.selectionEnd, cursor = edit.cursorPosition;
        still = true;
        edit.selectAll();
        const text = edit.cursorSelection.text.replace(/\u2029/g, "\n");
        // The cursor is at one end of what is selected, and stays at that one.
        if (from === to)
            edit.cursorPosition = cursor;
        else if (cursor === from)
            edit.select(to, from);
        else
            edit.select(from, to);
        still = false;
        return text;
    }

    // While the text is read out, the view does not follow the cursor.
    property bool still: false

    function lineOf(position: int): int {
        let low = 0, high = starts.length - 1;
        while (low < high) {
            const middle = Math.ceil((low + high) / 2);
            if (starts[middle] <= position)
                low = middle;
            else
                high = middle - 1;
        }
        return low;
    }

    function takeFocus() { edit.forceActiveFocus(); }
    function undo() { edit.undo(); }
    function redo() { edit.redo(); }
    function cut() { edit.cut(); }
    function copy() { edit.copy(); }
    function paste() { edit.paste(); }
    function selectAll() { edit.selectAll(); }

    /*! Goes to a line, counted from 1. */
    function goTo(line: int) {
        edit.cursorPosition = starts[Math.max(0, Math.min(starts.length - 1, line - 1))];
        takeFocus();
    }

    // Capital letters count only when some are asked for.
    function pattern(wanted: string): var {
        return new RegExp(wanted.replace(/[.*+?^${}()|[\]\\\/]/g, "\\$&"), wanted === wanted.toLowerCase() ? "gi" : "g");
    }

    // Returns where \a wanted is, each place with its \c start and \c end.
    function placesOf(wanted: string): var {
        const found = [], text = edit.text, search = pattern(wanted);
        for (let place = search.exec(text); place && wanted !== ""; place = search.exec(text))
            found.push({ start: place.index, end: place.index + place[0].length });
        return found;
    }

    /*! Selects the next place with \a wanted, or the one before, and goes round at the end. Returns whether there is one. */
    function find(wanted: string, back: bool): bool {
        const places = placesOf(wanted);
        if (places.length === 0)
            return false;
        const found = back ? places.filter(place => place.start < edit.selectionStart).pop() ?? places[places.length - 1]
            : places.find(place => place.start >= edit.selectionEnd) ?? places[0];
        edit.select(found.start, found.end);
        return true;
    }

    /*! Puts \a other in the place of \a wanted if that is selected, and goes on to the next. */
    function replace(wanted: string, other: string): bool {
        if (!readOnly && placesOf(wanted).some(place => place.start === edit.selectionStart && place.end === edit.selectionEnd)) {
            const from = edit.selectionStart;
            edit.cursorSelection.text = other;
            edit.cursorPosition = from + other.length;
        }
        return find(wanted, false);
    }

    /*! Puts \a other in the place of each \a wanted, as one change. Returns how many there were. */
    function replaceAll(wanted: string, other: string): int {
        const places = readOnly ? [] : placesOf(wanted);
        if (places.length === 0)
            return 0;
        // The text around them is taken as it really is.
        const text = content(), first = places[0].start, parts = [];
        let at = first;
        for (const place of places) {
            parts.push(text.slice(at, place.start), other);
            at = place.end;
        }
        edit.select(first, at);
        edit.cursorSelection.text = parts.join("");
        edit.cursorPosition = first;
        return places.length;
    }

    function countLines() {
        const text = edit.text, found = [0];
        for (let at = text.indexOf("\n"); at >= 0; at = text.indexOf("\n", at + 1))
            found.push(at + 1);
        starts = found;
    }

    Item {
        id: margin
        visible: editor.numbers
        width: visible ? editor.pixels.snap(Math.max(3, String(editor.starts.length).length) * measure.advanceWidth + 20) : 0
        height: parent.height
        clip: true

        TextMetrics { id: measure; text: "0"; font.family: Theme.fontFamily; font.pixelSize: Theme.fontSize }

        // Only the lines in view have a number, each with its \c line and \c y.
        property var shown: []

        // Called later, once for all that has changed: the text is laid out in many small steps.
        function place() {
            const found = [], top = view.contentY - edit.y, starts = editor.starts;
            for (let line = editor.lineOf(edit.positionAt(0, top)); visible && line < starts.length; line++) {
                const y = edit.positionToRectangle(starts[line]).y;
                if (y > top + view.height)
                    break;
                found.push({ line: line, y: y - top });
            }
            shown = found;
        }
        onVisibleChanged: Qt.callLater(place)

        Connections {
            target: view
            function onContentYChanged() { Qt.callLater(margin.place); }
            function onHeightChanged() { Qt.callLater(margin.place); }
        }
        Connections {
            target: edit
            function onTextChanged() { Qt.callLater(margin.place); }
            function onContentSizeChanged() { Qt.callLater(margin.place); }
            function onWidthChanged() { Qt.callLater(margin.place); }
            function onFontChanged() { Qt.callLater(margin.place); }
        }

        Repeater {
            model: margin.shown.length
            Label {
                required property int index
                readonly property var item: margin.shown[index] ?? { line: 0, y: 0 }
                objectName: "number" + index
                y: item.y
                width: margin.width - 10
                horizontalAlignment: Text.AlignRight
                text: item.line + 1
                color: item.line === editor.line ? Theme.ink : Theme.dim
            }
        }
        Rectangle {
            x: parent.width - width
            width: editor.pixels.line
            height: parent.height
            color: Theme.dim
        }
    }

    Flickable {
        id: view
        objectName: "view"
        x: margin.width
        width: parent.width - x
        height: parent.height
        contentWidth: edit.width
        contentHeight: edit.y + edit.height
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        function follow() {
            if (editor.still)
                return;
            const at = edit.cursorRectangle, y = at.y + edit.y;
            contentY = Math.max(0, Math.min(y - 4, Math.max(contentY, y + at.height + 4 - height)));
            contentX = editor.wrap ? 0 : Math.max(0, Math.min(at.x - 10, Math.max(contentX, at.x + 20 - width)));
        }
        onWidthChanged: Qt.callLater(follow)
        onHeightChanged: Qt.callLater(follow)

        TextEdit {
            id: edit
            objectName: "edit"
            cursorDelegate: Caret { field: edit }
            y: 6
            width: editor.wrap ? view.width : Math.max(view.width, Math.ceil(contentWidth) + leftPadding + rightPadding)
            height: Math.max(implicitHeight, view.height - y)
            leftPadding: 10
            rightPadding: 10
            bottomPadding: 6
            textFormat: TextEdit.PlainText
            wrapMode: editor.wrap ? TextEdit.Wrap : TextEdit.NoWrap
            color: Theme.ink
            selectionColor: Theme.ink
            selectedTextColor: Theme.paper
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize
            selectByMouse: true
            persistentSelection: true
            activeFocusOnTab: false
            focus: true
            Accessible.name: qsTr("Text")
            // The cursor goes a page down or up, and the view with it.
            function page(by: int): bool {
                const at = cursorRectangle, step = by * Math.max(at.height, view.height - 2 * at.height);
                const before = cursorPosition;
                view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, view.contentY + step));
                cursorPosition = positionAt(at.x, at.y + at.height / 2 + step);
                return cursorPosition !== before;
            }
            onTextChanged: {
                editor.changes++;
                editor.countLines();
            }
            onCursorRectangleChanged: view.follow()

            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: point => editor.menuRequested(point.position.x - view.contentX + view.x, point.position.y + edit.y - view.contentY)
            }
        }
    }

    Loader {
        id: colours
        // Every change of colour goes through the whole text, so a long one has none.
        readonly property bool wanted: editor.coloured && editor.name !== "" && edit.length < 300000
        readonly property bool dark: Theme.dark

        function load() {
            if (wanted)
                setSource("CodeColours.qml", { textEdit: edit, name: editor.name, dark: dark });
            else
                source = "";
        }

        onWantedChanged: Qt.callLater(load)
        Component.onCompleted: load()
        Binding { target: colours.item; property: "name"; value: editor.name; when: colours.item !== null }
        Binding { target: colours.item; property: "dark"; value: colours.dark; when: colours.item !== null }
    }
}
