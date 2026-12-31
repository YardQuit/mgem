// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*!
    A box that narrows a FileGrid down to what is typed. It stands above the grid and takes the keys for it,
    since only a box for text can be typed in with dead keys and input methods from the first sign. Until
    something is typed, or Ctrl+F, it has no height, unless it is \l standing.

    What the box hides is no longer marked, so nothing is done with what cannot be seen. What was marked
    when the box was opened is marked again when it closes, unless something else was marked or \l forget
    was called meanwhile.
*/
Item {
    id: search

    /*! The view below. Its items are set with \l show. */
    required property FileGrid grid
    /*! Returns those of the items that fit a text. */
    property var match: (items, text) => {
        const wanted = Search.folded(text);
        // What Listing.parse read has it already, which counts in a large folder.
        return items.filter(item => (item.folded ?? Search.folded(item.name)).includes(wanted));
    }
    property PixelGrid pixels: PixelGrid {}
    /*! Whether the box is there also when nothing is searched for. */
    property bool standing: false
    /*! What stands in the box while it is empty. */
    property string hint
    /*! The room left of the box, for something that whoever uses it puts there. */
    property real lead: 0
    /*! Whether something is searched for, or Ctrl+F was pressed. */
    readonly property alias open: state.open
    /*! All the items, also those that do not fit. */
    readonly property alias items: state.items

    /*! Backspace was pressed with no box shown. */
    signal backRequested

    /*!
        Shows other items in the grid, as FileGrid.show does, narrowed down if something is typed. One of
        \a wanted that does not fit closes the box, so that it is seen.
    */
    function show(items: var, wanted: var) {
        // Something was made, and is what is marked now.
        if (wanted.length > 0)
            forget();
        state.items = items;
        const found = state.fitting();
        if (found !== items && wanted.length > 0) {
            // Objects, since a Set here is searched from end to end.
            const sought = grid.all(wanted), shown = grid.all(found.map(item => item.uri));
            if (items.some(item => sought[item.uri] && !shown[item.uri])) {
                close();
                state.put(items, wanted);
                return;
            }
        }
        state.put(found, wanted);
    }

    /*! Something was done to files, so what was marked before the box was opened stays unmarked. */
    function forget() {
        state.before = null;
    }

    /*! Shows the box and takes the keyboard to it, with what was typed selected. */
    function find() {
        state.begin();
        state.inFiles = false;
        box.takeFocus();
        box.select(box.text.length);
    }

    /*! Takes the keyboard to the box and adds \a text, which was typed elsewhere. */
    function type(text: string) {
        state.begin();
        state.inFiles = false;
        box.takeFocus();
        box.text += text;
    }

    /*! Takes the box away and shows all again, with what is marked in view. */
    function close() {
        if (!state.open)
            return;
        state.open = false;
        state.inFiles = true;
        box.clear();
        state.narrow();
        if (state.before) {
            const there = grid.all(state.items.map(item => item.uri));
            state.own = true;
            grid.marks = grid.all(state.before.filter(uri => there[uri]));
            state.own = false;
            state.before = null;
        }
        const first = grid.chosen[0];
        if (grid.currentIndex < 0 && first)
            grid.positionViewAtIndex(grid.items.findIndex(item => item?.uri === first.uri), GridView.Contain);
    }

    // Returns whether the key would put a sign in the box.
    function writes(event: var): bool {
        return !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier)) && /^[^\x00-\x1f\x7f]/.test(event.text);
    }

    function press(event: var) {
        const key = event.key, plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier));
        const enter = key === Qt.Key_Return || key === Qt.Key_Enter;
        event.accepted = true;
        if (!state.open) {
            // Held down to empty the box, it must not go on and leave the folder.
            if (key === Qt.Key_Backspace && plain) {
                if (!event.isAutoRepeat)
                    backRequested();
            } else if (key !== Qt.Key_Space)
                grid.take(event);
        } else if (key === Qt.Key_Escape || key === Qt.Key_Backspace && box.text === "") {
            close();
        } else if (enter) {
            const item = grid.selected ?? (grid.chosen.length === 0 ? grid.items[0] : null);
            if (item && grid.ready)
                grid.opened(item);
            else if (grid.chosen.length > 1)
                grid.take(event);
        } else if (state.inFiles) {
            if (key === Qt.Key_Backspace || writes(event)) {
                state.inFiles = false;
                event.accepted = false;
            } else if (key === Qt.Key_Up && plain && grid.currentIndex < grid.perLine)
                state.inFiles = false;
            else
                grid.take(event);
        } else if (key === Qt.Key_Down && plain) {
            if (grid.items.length > 0) {
                state.inFiles = true;
                if (grid.chosen.length === 0)
                    grid.select(grid.items[0].uri);
            }
        } else if (key === Qt.Key_F2 || key === Qt.Key_PageUp || key === Qt.Key_PageDown)
            grid.take(event);
        else if (key !== Qt.Key_Up)
            event.accepted = false;
    }

    implicitHeight: standing || open ? pixels.snap(box.height + 16) : 0
    // Also without height it keeps the keyboard, which a hidden item would not.
    clip: true
    opacity: standing || open ? 1 : 0

    Component.onCompleted: {
        grid.jumps = false;
        grid.takeKeyboard = () => {
            box.takeFocus();
            state.inFiles = true;
        };
        box.takeFocus();
    }

    QtObject {
        id: state
        property bool open: false
        // Whether the keys are for the files and not for the text.
        property bool inFiles: true
        property var items: []
        // What was marked when the box was opened, by URIs, for as long as it is to come back.
        property var before: null
        // Whether any item is marked, and whether it is the box that changes which are.
        property bool marked: false
        property bool own: false

        onInFilesChanged: box.caret = !inFiles

        function fitting(): var {
            return open && box.text !== "" ? search.match(items, box.text) : items;
        }

        function begin() {
            if (open)
                return;
            before = Object.keys(search.grid.marks);
            marked = before.length > 0;
            open = true;
        }

        function put(items: var, wanted: var) {
            own = true;
            search.grid.show(items, wanted);
            own = false;
        }

        function narrow() {
            put(fitting(), []);
            if (search.grid.currentIndex < 0)
                search.grid.positionViewAtBeginning();
        }

        // Something was typed or taken away.
        function typed() {
            if (box.text !== "" || box.composing !== "") {
                begin();
                inFiles = false;
            } else
                search.close();
        }
    }

    Connections {
        target: search.grid

        // Marks that the person changes are the ones to keep. Unmarking where nothing was marked changes nothing.
        function onMarksChanged() {
            if (!state.open)
                return;
            const marked = Object.keys(search.grid.marks).length > 0;
            if (!state.own && (marked || state.marked))
                search.forget();
            state.marked = marked;
        }

        function onCarried() {
            search.forget();
        }
    }

    Shortcut { sequences: [StandardKey.Find]; onActivated: search.find() }

    TextBox {
        id: box
        objectName: "box"
        x: 8 + search.lead
        y: 8
        width: search.pixels.snap(parent.width - x - (count.visible ? count.width + 10 : 0)
            - (shut.visible ? shut.width + 4 : 0) - 8)
        label: search.hint || qsTr("Find")
        hint: search.hint
        pixels: search.pixels
        onTextChanged: {
            state.typed();
            if (state.open)
                state.narrow();
        }
        onComposingChanged: state.typed()
        onKeyPressed: event => search.press(event)
    }

    // Over the box, and leaves the click to it.
    Item {
        anchors.fill: box
        PointHandler { onActiveChanged: if (active) state.inFiles = false }
    }

    Label {
        id: count
        objectName: "count"
        anchors { right: shut.left; rightMargin: 4; verticalCenter: box.verticalCenter }
        visible: box.text !== ""
        text: search.grid.items.length === 0 ? qsTr("Nothing found.") : qsTr("%1 found").arg(search.grid.items.length)
        font.pixelSize: Theme.smallFontSize
    }

    MarkButton {
        id: shut
        objectName: "closeSearch"
        x: parent.width - width - 4
        y: box.y
        width: height
        height: box.height
        visible: state.open || !search.standing
        mark: "close"
        label: qsTr("Close the search")
        pixels: search.pixels
        onClicked: {
            search.close();
            box.takeFocus();
        }
    }

    Rectangle {
        y: parent.height - height
        width: parent.width
        height: search.pixels.line
        color: Theme.ink
    }
}
