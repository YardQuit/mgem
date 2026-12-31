// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

/*!
    The inside of a window for something that is switched on and off and has a list, such as
    networks: a switch at the top, the list, and below it what can be done with the chosen
    one. It says what was asked for; whoever uses it does it.
*/
LeastHeight {
    id: panel

    /*! What is switched on and off, or empty for no switch. */
    property string label
    property bool on: false
    property bool switchable: true
    /*! What stands above the list in place of a switch, such as whom the list is about, or null. */
    property Component header: null
    /*! Lines above the list, each with a \c name and a \c detail. */
    property var lines: []
    /*!
        The list, in the form that PickList has it. An item can have more words that it is
        found by, in \c words.
    */
    property var items: []
    /*!
        What can be done besides, such as making a new one, in the same form. They stand below the list's own ones, whose
        names are bold then unless they say \c bold themselves, and a line parts the two.
    */
    property var deeds: []
    readonly property var foundItems: Search.found(items, search)
    /*! Whether there is a box to search the list with. */
    property bool searchable: false
    /*! What is searched for. Items with all of its words in them are shown. */
    property alias search: finder.text
    /*! The value of the chosen one. */
    property alias chosen: list.current
    /*!
        Whether the lit one is the chosen one, so that an arrow is enough to read what is said of each. Return, a space or
        two clicks then are for \l entered.
    */
    property bool follows: false
    /*! The same with one click in place of two, for a list whose items are marked. */
    property bool atOnce: false
    /*! What the list says when it is empty. */
    property string empty
    /*! The name of the chosen one, which is not always the lit one. */
    readonly property string heading: items.find(item => item.value === chosen)?.name ?? ""
    /*! What is to be said about the chosen one, or of what came of the last wish. */
    property string words
    /*! Whether the words say why something could not be done. */
    property bool wrong: false
    /*! For how many lines of \l words there always is room. More take it from the list, and a low window keeps none. */
    property int wordLines: 2
    /*!
        Short texts that belong to the chosen one, shown as buttons under its name, of which one is marked.
        Left and Right in the list move the mark, and Delete asks for the action "delete", if there is one.
    */
    property var choices: []
    /*! The place of the marked one. It is the first again when another is chosen. */
    property int choice: 0
    /*! For how many rows of \l choices there is room, or 0 where there are none. */
    property int choiceLines: 0
    /*! What is to be typed, such as "Password", or empty for nothing. */
    property string asked
    /*! Whether what is typed is hidden. */
    property bool secret: false
    /*! Whether something can be pasted in the box. */
    property bool pasting: !secret
    /*! What stands in place of the list, or null. It is a FocusScope, and has the keyboard first. */
    property Component instead: null
    /*! What is typed. */
    property alias entry: box.text
    /*! The buttons, each with its \c name, its \c id, and whether it is \c primary or \c off. */
    property var actions: []
    property PixelGrid pixels: PixelGrid {}

    // The list keeps a few rows.
    least: edge.y + edge.height + 4 * list.rowHeight + foot.height

    /*! It is to be switched on or off. */
    signal switched(on: bool)
    /*! One of the list was chosen. */
    signal picked(value: string)
    /*! Something is to be done with one of a list that \l follows. */
    signal entered(value: string)
    /*! A button was pressed, or Return in the box, which stands for the primary one. */
    signal acted(id: string)

    function answer() {
        const first = actions.find(action => action.primary && !action.off);
        if (first && !pause.running)
            act(first.id);
    }

    /*!
        Lets the primary button, and Return in the box, do nothing for half a second. It is for a step that has just
        come in the place of another, where a click or a key was meant for what was there.
    */
    function hold() {
        pause.restart();
    }

    Timer { id: pause; interval: 500 }

    /*! Goes to the box to search with, if there is one. */
    function find() {
        if (searchable)
            finder.takeFocus();
    }

    /*! Shows the whole list again. Returns whether it was searched. */
    function endSearch(): bool {
        if (search === "")
            return false;
        search = "";
        list.forceActiveFocus();
        return true;
    }

    /*! Gives the list the keyboard. */
    function takeFocus() {
        list.forceActiveFocus();
    }

    /*! Goes a page in the list, as PickList does. */
    function page(by: int): bool {
        return list.page(by);
    }

    /*! Brings the chosen one into view and lights it. */
    function reveal() {
        list.showCurrent();
    }

    /*! The same without taking the keyboard from the box. */
    function light() {
        // Once the list has what was asked for with it.
        Qt.callLater(list.light);
    }

    // What can be done below must not concern one that is not seen.
    onSearchChanged: {
        const item = items.concat(deeds).find(item => item.value === chosen);
        if (item && Search.found([item], search).length === 0)
            chosen = "";
    }

    function act(id: string) {
        acted(id);
        // A password does not stay on the screen, whatever comes of it.
        if (secret)
            entry = "";
    }

    onAskedChanged: {
        entry = "";
        if (asked !== "")
            box.takeFocus();
        else
            // Return in a box that is gone would still press the button.
            list.forceActiveFocus();
    }
    onChosenChanged: {
        entry = "";
        choice = 0;
    }
    onChoicesChanged: choice = Math.max(0, Math.min(choice, choices.length - 1))

    // Moves the mark among the choices of the one that is lit, which is chosen first.
    function mark(step: int) {
        if (list.items[list.currentIndex]?.value !== chosen)
            list.choose();
        else if (choices.length > 0)
            choice = (choice + step + choices.length) % choices.length;
    }

    Column {
        id: head
        x: 18
        y: panel.header ? 10 : 18
        width: parent.width - 36
        spacing: 10

        Loader {
            width: parent.width
            active: panel.header !== null
            visible: active
            sourceComponent: panel.header
        }
        Row {
            visible: panel.label !== ""
            spacing: 10
            Label {
                width: panel.pixels.snap(Theme.fontSize * 10)
                height: on.height
                verticalAlignment: Text.AlignVCenter
                text: panel.label
                elide: Text.ElideRight
            }
            Button {
                id: on
                objectName: "on"
                text: qsTr("On")
                checked: panel.on
                enabled: panel.switchable
                pixels: panel.pixels
                onClicked: panel.switched(true)
            }
            Button {
                objectName: "off"
                text: qsTr("Off")
                checked: !panel.on
                enabled: panel.switchable
                pixels: panel.pixels
                onClicked: panel.switched(false)
            }
        }
        Repeater {
            model: panel.lines
            Row {
                id: line
                required property var modelData
                spacing: 10
                Label {
                    width: panel.pixels.snap(Theme.fontSize * 10)
                    text: line.modelData.name
                    elide: Text.ElideRight
                }
                Label {
                    width: head.width - panel.pixels.snap(Theme.fontSize * 10) - 10
                    text: line.modelData.detail
                    wrapMode: Text.Wrap
                }
            }
        }
        Row {
            visible: panel.searchable
            spacing: 10
            Label {
                width: panel.pixels.snap(Theme.fontSize * 10)
                height: finder.height
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Search")
            }
            TextBox {
                id: finder
                objectName: "search"
                width: head.width - panel.pixels.snap(Theme.fontSize * 10) - 10
                label: qsTr("Search")
                pixels: panel.pixels
                onAccepted: list.enter()
                Keys.onDownPressed: list.enter()
            }
        }
    }

    Rectangle {
        id: edge
        y: panel.pixels.snap(head.height > 0 ? head.y + head.height + (panel.header ? 10 : 14) : 0)
        width: parent.width
        height: panel.pixels.line
        color: Theme.ink
        visible: y > 0
    }

    PickList {
        id: list
        objectName: "list"
        y: edge.y + edge.height
        width: parent.width
        height: Math.max(0, foot.y - y)
        clip: true
        focus: true
        visible: panel.instead === null
        items: panel.deeds.length === 0 ? panel.foundItems
            : panel.foundItems.map(item => Object.assign({ bold: true }, item)).concat(Search.found(panel.deeds, panel.search))
        parting: panel.deeds.length === 0 ? 0 : panel.foundItems.length
        pixels: panel.pixels
        twice: panel.follows && !panel.atOnce
        onChosen: value => panel.follows ? panel.entered(value) : panel.picked(value)
        onMoved: value => {
            if (panel.follows && value !== panel.chosen)
                panel.picked(value);
        }
        Keys.onLeftPressed: event => {
            event.accepted = panel.choiceLines > 0;
            if (event.accepted)
                panel.mark(-1);
        }
        Keys.onRightPressed: event => {
            event.accepted = panel.choiceLines > 0;
            if (event.accepted)
                panel.mark(1);
        }
        Keys.onDeletePressed: event => {
            event.accepted = panel.actions.some(action => action.id === "delete" && !action.off);
            if (event.accepted)
                panel.act("delete");
        }

        Label {
            x: 18
            y: 14
            width: parent.width - 36
            visible: list.count === 0
            text: panel.items.length > 0 ? qsTr("Nothing found.") : panel.empty
            color: panel.wrong && panel.items.length === 0 ? Theme.error : Theme.ink
            wrapMode: Text.Wrap
        }
    }

    Loader {
        y: list.y
        width: list.width
        height: list.height
        active: panel.instead !== null
        sourceComponent: panel.instead
        onLoaded: item.forceActiveFocus()
    }

    ScrollBar {
        x: parent.width - width - 5 - panel.barRoom
        y: list.y + 5
        height: Math.max(0, list.height - 10)
        overlay: true
        flickable: panel.instead ? null : list
        pixels: panel.pixels
    }

    // Its height does not depend on what is chosen, so that the list does not jump, unless that needs more room. In a
    // low window it has only what is needed.
    Item {
        id: foot
        y: panel.pixels.snap(parent.height - height)
        width: parent.width
        height: panel.pixels.snap(Theme.fontSize * 6.8 + 46 + further + words.height + buttons.height - buttons.line
            - (tight && !box.visible ? box.height + 6 : 0))
        readonly property bool tight: panel.height < Theme.fontSize * 30
        readonly property real choiceRoom: Math.max(choices.height > 0 ? choices.height + 8 : 0,
            tight ? 0 : panel.choiceLines * panel.pixels.snap(Theme.fontSize + 22))
        // How much lower things stand than with a name of one line and no choices.
        readonly property real further: choiceRoom + panel.pixels.snap(heading.height - heading.height / heading.lineCount)

        Rectangle { width: parent.width; height: panel.pixels.line; color: Theme.ink }

        Label {
            id: heading
            objectName: "heading"
            x: 18
            y: 12
            width: parent.width - 36
            text: panel.heading
            wrapMode: Text.Wrap
            font.bold: true
        }
        Flow {
            id: choices
            x: 18
            y: panel.pixels.snap(Theme.fontSize * 1.4 + 18) + foot.further - foot.choiceRoom
            width: parent.width - 36
            spacing: 8
            Repeater {
                // By their number, so that a button keeps the keyboard when the texts change.
                model: panel.choices.length
                Button {
                    required property int index
                    objectName: "choice" + index
                    text: panel.choices[index] ?? ""
                    checked: index === panel.choice
                    pixels: panel.pixels
                    onClicked: panel.choice = index
                }
            }
        }
        Label {
            id: words
            objectName: "words"
            x: 18
            y: panel.pixels.snap(Theme.fontSize * 1.4 + 12) + foot.further
            width: parent.width - 36
            height: Math.max(foot.tight ? 0 : Theme.fontSize * 1.4 * panel.wordLines, implicitHeight)
            text: panel.words
            color: panel.wrong ? Theme.error : Theme.ink
            wrapMode: Text.Wrap
        }
        TextBox {
            id: box
            objectName: "entry"
            x: 18
            y: panel.pixels.snap(words.y + words.height + 6)
            width: parent.width - 36
            visible: panel.asked !== ""
            label: panel.asked
            secret: panel.secret
            pasting: panel.pasting
            pixels: panel.pixels
            onAccepted: panel.answer()
            // A Return that is held down answers once, not also what comes after.
            onKeyPressed: event => event.accepted = event.isAutoRepeat
                && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
        }
        // In one line at the right, or in more from the left where they do not fit in one.
        Flow {
            id: buttons
            readonly property real line: panel.pixels.snap(Theme.fontSize + 14)
            readonly property real whole: Array.from(children).reduce((sum, item) => sum + (item.width > 0 ? item.width + spacing : 0),
                -spacing)
            x: panel.pixels.snap(parent.width - 21 - width)
            y: panel.pixels.snap(parent.height - 16 - height)
            width: Math.min(Math.ceil(whole) + 1, parent.width - 39)
            height: Math.max(line, childrenRect.height)
            spacing: 14
            Repeater {
                model: panel.actions
                Button {
                    required property var modelData
                    objectName: "act-" + modelData.id
                    text: modelData.name
                    primary: modelData.primary ?? false
                    enabled: !(modelData.off ?? false) && !(pause.running && primary)
                    pixels: panel.pixels
                    onClicked: panel.act(modelData.id)
                }
            }
        }
    }
}
