// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick

/*!
    The inside of a window for something that is switched on and off and has a list, such as
    networks: a switch at the top, the list, and below it what can be done with the chosen
    one. It says what was asked for; whoever uses it does it.
*/
Item {
    id: panel

    /*! What is switched on and off, or empty for no switch. */
    property string label
    property bool on: false
    property bool switchable: true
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
    /*! What the list says when it is empty. */
    property string empty
    /*! The name of the chosen one, which is not always the lit one. */
    readonly property string heading: items.find(item => item.value === chosen)?.name ?? ""
    /*! What is to be said about the chosen one, or of what came of the last wish. */
    property string words
    /*! Whether the words say why something could not be done. */
    property bool wrong: false
    /*! For how many lines of \l words there is room. */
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
    /*! What is typed. */
    property alias entry: box.text
    /*! The buttons, each with its \c name, its \c id, and whether it is \c primary or \c off. */
    property var actions: []
    property PixelGrid pixels: PixelGrid {}

    /*! It is to be switched on or off. */
    signal switched(on: bool)
    /*! One of the list was chosen. */
    signal picked(value: string)
    /*! A button was pressed, or Return in the box, which stands for the primary one. */
    signal acted(id: string)

    function answer() {
        const first = actions.find(action => action.primary && !action.off);
        if (first)
            act(first.id);
    }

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
        y: 18
        width: parent.width - 36
        spacing: 10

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
                    elide: Text.ElideRight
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
        y: panel.pixels.snap(head.height > 0 ? head.y + head.height + 14 : 0)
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
        items: panel.deeds.length === 0 ? panel.foundItems
            : panel.foundItems.map(item => Object.assign({ bold: true }, item)).concat(Search.found(panel.deeds, panel.search))
        parting: panel.deeds.length === 0 ? 0 : panel.foundItems.length
        pixels: panel.pixels
        onChosen: value => panel.picked(value)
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

    ScrollBar {
        x: parent.width - width - 5
        y: list.y + 5
        height: Math.max(0, list.height - 10)
        overlay: true
        flickable: list
        pixels: panel.pixels
    }

    // Its height does not depend on what is chosen, so that the list does not jump.
    Item {
        id: foot
        y: panel.pixels.snap(parent.height - height)
        width: parent.width
        height: panel.pixels.snap(Theme.fontSize * (6.8 + 1.4 * panel.wordLines) + 46) + choiceRoom
        readonly property real choiceRoom: panel.choiceLines * panel.pixels.snap(Theme.fontSize + 22)

        Rectangle { width: parent.width; height: panel.pixels.line; color: Theme.ink }

        Label {
            objectName: "heading"
            x: 18
            y: 12
            width: parent.width - 36
            text: panel.heading
            elide: Text.ElideRight
            font.bold: true
        }
        Flow {
            x: 18
            y: panel.pixels.snap(Theme.fontSize * 1.4 + 18)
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
            objectName: "words"
            x: 18
            y: panel.pixels.snap(Theme.fontSize * 1.4 + 12) + foot.choiceRoom
            width: parent.width - 36
            height: Theme.fontSize * 1.4 * panel.wordLines
            text: panel.words
            color: panel.wrong ? Theme.error : Theme.ink
            wrapMode: Text.Wrap
            elide: Text.ElideRight
            maximumLineCount: panel.wordLines
        }
        TextBox {
            id: box
            objectName: "entry"
            x: 18
            y: panel.pixels.snap(Theme.fontSize * 1.4 * (panel.wordLines + 1) + 18) + foot.choiceRoom
            width: parent.width - 36
            visible: panel.asked !== ""
            label: panel.asked
            secret: panel.secret
            pasting: panel.pasting
            pixels: panel.pixels
            onAccepted: panel.answer()
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 21
            y: panel.pixels.snap(parent.height - Theme.fontSize - 14 - 16)
            spacing: 14
            Repeater {
                model: panel.actions
                Button {
                    required property var modelData
                    objectName: "act-" + modelData.id
                    text: modelData.name
                    primary: modelData.primary ?? false
                    enabled: !(modelData.off ?? false)
                    pixels: panel.pixels
                    onClicked: panel.act(modelData.id)
                }
            }
        }
    }
}
