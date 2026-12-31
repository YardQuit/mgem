// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "../Files/Listing.js" as Listing

/*!
    Fills in one field of a form, where it stands on the page, or the words of a note. A text is typed there, choices
    are in a list below it, and Space presses a box to tick. What is typed is given out as \l value; whoever uses it
    takes it from there.
*/
Item {
    id: editor

    /*! The field, as read.py tells it, or null for none. */
    property var field: null
    /*! Units of length to a point of the page. */
    required property real enlarged
    /*! How much room there is below the field. With too little the list of choices stands above it. */
    property real below: 1000
    property PixelGrid pixels: PixelGrid {}

    readonly property string kind: field?.kind ?? ""
    readonly property bool lines: kind === "lines"
    readonly property bool choosing: kind === "choice"
    readonly property bool line: kind === "text" || kind === "secret" || choosing && (field?.own ?? false)
    /*! What is to be in the field: a text, or the places of the choices. */
    readonly property var value: lines ? area.text : choosing && !written ? chosen : box.text
    /*! Whether something else was put in than what was there. */
    readonly property bool changed: begun && (lines || line || choosing)
        && JSON.stringify(value) !== JSON.stringify(first)

    /*! Another field is wanted: the next one with 1, the one before with -1. */
    signal stepped(by: int)
    /*! This one is done. */
    signal accepted
    /*! A box to tick was pressed. */
    signal pressed

    // The value to begin with, the choices that are chosen, and whether a text of one's own is in their place.
    property var first: ""
    property var chosen: []
    property bool written: false
    property bool begun: false

    // How many letters can be in it. What is there already is never cut.
    readonly property int most: Math.max(field?.most > 0 ? field.most : lines ? 2147483647 : 32767, first.length ?? 0)

    // Letters of the size that the form asks for. One that leaves it open gets what fits.
    readonly property real letters: Math.max(6, (field?.size > 0 ? field.size
        : lines ? 12 : Math.min(12, (field?.area[3] ?? 12) * 0.7)) * enlarged)

    // Begins with what is in the field, and takes the keyboard.
    function begin() {
        if (!field)
            return;
        written = typeof field.value === "string";
        // A PDF ends its lines in several ways.
        first = written ? field.value.replace(/\r\n?/g, "\n") : field.value;
        chosen = Array.isArray(field.value) ? field.value : [];
        area.text = lines ? first : "";
        box.text = written ? first : chosen.map(place => field.choices[place]).join(", ");
        if (lines) {
            area.cursorPosition = area.length;
            area.forceActiveFocus();
        } else if (line) {
            box.forceActiveFocus();
            box.selectAll();
        } else if (choosing) {
            list.enter();
            list.currentIndex = chosen[0] ?? 0;
            list.positionViewAtIndex(list.currentIndex, ListView.Contain);
        } else {
            forceActiveFocus();
        }
        // Not every letter comes back from Qt as it was, such as a space that does not break. That is no change.
        first = value;
        begun = true;
    }

    // Takes a choice, or gives it up again where there can be several.
    function choose(place: int) {
        written = false;
        if (field.several) {
            chosen = chosen.includes(place) ? chosen.filter(other => other !== place)
                : chosen.concat(place).sort((a, b) => a - b);
        } else {
            chosen = [place];
            accepted();
        }
    }

    visible: field !== null
    // Later, as what cannot be seen yet does not get the keyboard.
    onFieldChanged: {
        begun = false;
        Qt.callLater(begin);
    }

    Keys.onTabPressed: stepped(1)
    Keys.onBacktabPressed: stepped(-1)
    Keys.onSpacePressed: pressed()
    Keys.onReturnPressed: accepted()
    Keys.onEnterPressed: accepted()

    // Paper is white in every theme.
    Rectangle {
        anchors.fill: parent
        anchors.margins: -editor.pixels.line * 2
        color: editor.lines || editor.line ? "white" : "transparent"
        border.width: editor.pixels.line * 2
        border.color: "black"
    }

    TextInput {
        id: box
        objectName: "box"
        cursorDelegate: Caret { field: box }
        anchors.fill: parent
        anchors.leftMargin: 2 * editor.enlarged
        anchors.rightMargin: anchors.leftMargin
        visible: editor.line
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        selectByMouse: editor.kind !== "secret"
        echoMode: editor.kind === "secret" ? TextInput.Password : TextInput.Normal
        maximumLength: editor.most
        color: "black"
        selectionColor: "black"
        selectedTextColor: "white"
        font.family: Theme.fontFamily
        font.pixelSize: editor.letters
        Accessible.role: Accessible.EditableText
        Accessible.name: editor.field?.name ?? ""
        Accessible.passwordEdit: editor.kind === "secret"
        onTextEdited: editor.written = true
        onAccepted: editor.accepted()
        Keys.onDownPressed: if (editor.choosing) list.enter()
    }

    Flickable {
        id: scroller
        anchors.fill: parent
        anchors.leftMargin: 2 * editor.enlarged
        anchors.rightMargin: anchors.leftMargin
        visible: editor.lines
        contentWidth: width
        contentHeight: area.height
        boundsBehavior: Flickable.StopAtBounds
        acceptedButtons: Qt.NoButton
        clip: true

        TextEdit {
            id: area
            objectName: "area"
            cursorDelegate: Caret { field: area }
            width: scroller.width
            height: Math.max(implicitHeight, scroller.height)
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            selectByMouse: true
            readOnly: editor.field?.fixed ?? false
            color: "black"
            selectionColor: "black"
            selectedTextColor: "white"
            font.family: Theme.fontFamily
            font.pixelSize: editor.letters
            Accessible.role: Accessible.EditableText
            Accessible.name: editor.field?.name ?? ""
            // Otherwise it would write them.
            Keys.onTabPressed: editor.stepped(1)
            Keys.onBacktabPressed: editor.stepped(-1)
            onTextChanged: if (length > editor.most) remove(editor.most, length)
            onCursorRectangleChanged: {
                const top = cursorRectangle.y, end = top + cursorRectangle.height;
                scroller.contentY = Math.max(end - scroller.height, Math.min(top, scroller.contentY));
            }
        }
    }

    Rectangle {
        readonly property real rows: list.rowHeight * Math.min(8, Math.max(1, list.count))
        visible: editor.choosing
        y: editor.height + height + 4 <= editor.below ? editor.height + 4 : -height - 4
        width: Math.max(180, editor.width)
        height: rows + 2 * editor.pixels.line
        color: Theme.paper
        border.width: editor.pixels.line
        border.color: Theme.ink

        // What is pressed or turned here is not for the page below.
        MouseArea { anchors.fill: parent; onWheel: event => event.accepted = true }

        PickList {
            id: list
            objectName: "list"
            anchors.fill: parent
            anchors.margins: editor.pixels.line
            clip: true
            pixels: editor.pixels
            items: (editor.field?.choices ?? []).map((name, place) => ({
                name: Listing.shown(name), value: String(place),
                marked: !editor.written && editor.chosen.includes(place)
            }))
            onChosen: value => editor.choose(Number(value))
        }
        ScrollBar {
            anchors.right: parent.right
            height: parent.height
            overlay: true
            flickable: list
            pixels: editor.pixels
        }
    }
}
