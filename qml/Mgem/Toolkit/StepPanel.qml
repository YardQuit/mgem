// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

/*!
    The inside of a window for one step of something: lines that say what it is about, a title, boxes to type in, words,
    and buttons. ListPanel is the one for a step with a list. Return presses the primary button.
*/
LeastHeight {
    id: panel

    /*! Lines at the top, each with a \c name and a \c detail. */
    property var lines: []
    /*! What there is to know first, or empty. */
    property string title
    /*! The boxes, each with its \c id, its \c name, and the \c text that is in it at first. */
    property var fields: []
    /*! What is in the boxes, by their \c id. */
    property var entries: ({})
    property string words
    /*! What somebody else says, such as another computer. It stands below the words, set in beside a line. */
    property string quoted
    /*! Whether the words say why something could not be done. */
    property bool wrong: false
    /*! The buttons, as ButtonRow has them. */
    property alias actions: buttons.actions
    /*! Closes the window, for a button "Close" after them, as ButtonRow has it. */
    property alias closing: buttons.closing
    property PixelGrid pixels: PixelGrid {}

    /*! A button was pressed, or Return, which stands for the primary one. */
    signal acted(id: string)
    /*! Something was typed. */
    signal edited

    /*! Returns what is in the boxes without the blanks around it. */
    function trimmed(): var {
        return byId(field => (entries[field.id] ?? "").trim());
    }

    /*! Puts a text in the box with an \a id. */
    function put(id: string, text: string) {
        boxes.itemAt(fields.findIndex(field => field.id === id)).box.text = text;
    }

    /*!
        Shows another step: gives the first box the keyboard, and lets the primary button do nothing for half a second,
        as a key or a click may have been meant for what was there before.
    */
    function begin() {
        contentY = 0;
        buttons.hold();
        takeFocus();
    }

    /*! Gives the first box the keyboard, or the panel itself when it has none. */
    function takeFocus() {
        if (boxes.count > 0)
            boxes.itemAt(0).box.takeFocus();
        else
            keyboard.forceActiveFocus();
    }

    readonly property real labelWidth: pixels.snap(Theme.fontSize * 10) + 10
    least: body.y + body.height + 16 + buttons.height + 16

    onFieldsChanged: entries = byId(field => field.text)

    function byId(value: var): var {
        return fields.reduce((all, field) => Object.assign(all, { [field.id]: value(field) }), {});
    }

    // A Return that is held down answers once, not also what comes after.
    function pressed(event: var) {
        if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
            return;
        event.accepted = true;
        if (!event.isAutoRepeat)
            buttons.answer();
    }

    Item {
        id: keyboard
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => panel.pressed(event)
    }

    FactRows {
        id: head
        x: 18
        y: 18
        width: parent.width - 36
        spacing: 10
        facts: panel.lines.map(line => ({ name: line.name, value: line.detail, key: line.name }))
        labelWidth: panel.labelWidth
        pixels: panel.pixels
    }

    Rectangle {
        id: edge
        y: panel.pixels.snap(head.y + head.height + 14)
        width: parent.width
        height: panel.pixels.line
        color: Theme.ink
    }

    Column {
        id: body
        x: 18
        y: edge.y + 16
        width: parent.width - 36
        spacing: 12

        Label {
            objectName: "title"
            width: parent.width
            visible: text !== ""
            text: panel.title
            font.bold: true
            wrapMode: Text.Wrap
        }
        Repeater {
            id: boxes
            model: panel.fields
            Row {
                id: field
                required property var modelData
                readonly property alias box: typed
                // What is in the box at first was not typed.
                property bool ready: false
                Component.onCompleted: ready = true
                Label {
                    width: panel.labelWidth
                    height: typed.height
                    verticalAlignment: Text.AlignVCenter
                    text: field.modelData.name
                    elide: Text.ElideRight
                }
                TextBox {
                    id: typed
                    objectName: "entry-" + field.modelData.id
                    width: body.width - panel.labelWidth
                    label: field.modelData.name
                    text: field.modelData.text
                    pixels: panel.pixels
                    onTextChanged: {
                        if (!field.ready)
                            return;
                        panel.entries = Object.assign({}, panel.entries, { [field.modelData.id]: text });
                        panel.edited();
                    }
                    onKeyPressed: event => panel.pressed(event)
                }
            }
        }
        Label {
            objectName: "words"
            width: parent.width
            visible: text !== ""
            text: panel.words
            color: panel.wrong && panel.title === "" ? Theme.error : Theme.ink
            wrapMode: Text.Wrap
        }
        Item {
            width: parent.width
            height: quote.implicitHeight
            visible: panel.quoted !== ""
            Rectangle {
                width: panel.pixels.snap(3)
                height: parent.height
                color: Theme.ink
            }
            Label {
                id: quote
                objectName: "quoted"
                x: 18
                width: parent.width - x
                text: panel.quoted
                wrapMode: Text.Wrap
            }
        }
    }

    ButtonRow {
        id: buttons
        pixels: panel.pixels
        onActed: id => panel.acted(id)
    }
}
