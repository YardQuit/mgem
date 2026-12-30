// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Region
import Mgem.Settings
import Mgem.Toolkit
import "NoticeRules.js" as Rules

/*!
    The inside of the Notices window: a list by day, and the chosen notice beside it. It says what was asked for;
    NoticesWindow does it.
*/
Item {
    id: view

    /*! All that are kept, as NoticeRules.kept returns them. */
    property var notices: []
    /*! The settings, as Look.settings returns them. */
    property var values: Look.settings("{}").values
    /*! Why nothing can be changed now, or empty. */
    property string trouble
    /*! Whether all are listed, and not only those that were unread when they were seen here. */
    property bool all: false
    /*! The \c id of the chosen one, or 0. */
    property real chosen: 0
    property PixelGrid pixels: PixelGrid {}

    /*! The \a notice, or for "readAll" none, is to be changed as NoticeRules.wishes has it. */
    signal asked(what: string, notice: var, action: int)
    /*! What becomes of the notices of a \a program from now on, as Look.noticesOf has it. */
    signal choiceAsked(program: string, show: string)

    /*! Goes to the box to search with. */
    function find() {
        finder.takeFocus();
    }

    /*! Ends a search. Returns whether there was one. */
    function endSearch(): bool {
        if (finder.text === "")
            return false;
        finder.clear();
        list.forceActiveFocus();
        return true;
    }

    /*! Chooses the one with this \a id, which is read then. */
    function choose(id: real) {
        const found = notices.find(notice => notice.id === id) ?? null;
        chosen = found ? id : 0;
        if (found?.unread)
            asked("read", found, 0);
    }

    // Those that were read since the window was opened stay among the unread ones, so that the list does not jump.
    property var seen: []
    readonly property var listed: Search.found(notices
        .filter(notice => all || notice.unread || seen.includes(notice.id) || notice.id === chosen)
        .map(notice => ({ name: NoticeLook.nameOf(notice), detail: notice.title, words: notice.text, notice: notice })),
        finder.text)
    readonly property var lines: Rules.lines(listed.map(item => item.notice), clock.today)
    readonly property var notice: listed.find(item => item.notice.id === chosen)?.notice ?? null
    readonly property int unread: notices.filter(notice => notice.unread).length
    readonly property string program: notice ? Rules.programOf(notice) : ""

    onNoticesChanged: {
        const now = notices.filter(notice => notice.unread).map(notice => notice.id);
        const more = now.filter(id => !seen.includes(id));
        if (more.length > 0)
            seen = seen.concat(more);
    }

    // The id of the first one in the list from the place \a start on that is no day, or 0.
    function next(start: int, by: int): real {
        for (let i = start; i >= 0 && i < lines.length; i += by)
            if (lines[i].notice)
                return lines[i].notice.id;
        return 0;
    }

    function move(id: real) {
        if (id === 0)
            return;
        choose(id);
        const place = lines.findIndex(line => line.notice?.id === id);
        list.positionViewAtIndex(lines[place - 1]?.day ? place - 1 : place, ListView.Contain);
        list.positionViewAtIndex(place, ListView.Contain);
    }

    function remove() {
        if (!notice || trouble !== "")
            return;
        const place = lines.findIndex(line => line.notice?.id === chosen);
        const other = next(place + 1, 1) || next(place - 1, -1);
        asked("delete", notice, 0);
        chosen = 0;
        move(other);
    }

    // What Return does.
    function answer() {
        const place = notice && trouble === "" ? Rules.defaultOf(notice) : -1;
        if (place >= 0)
            asked("act", notice, place);
    }

    QtObject {
        id: clock
        // Looked at again whenever the list changes, which is often enough for the names of the days.
        readonly property date today: { view.notices; return new Date(); }
    }

    component Line: Rectangle {
        color: Theme.ink
    }

    TextBox {
        id: finder
        objectName: "search"
        x: 18
        y: view.pixels.snap(16)
        width: side.x - 36
        label: qsTr("Search")
        hint: qsTr("Search")
        pixels: view.pixels
        onAccepted: list.enter()
        Keys.onDownPressed: list.enter()
    }

    Row {
        x: view.pixels.snap(side.x + 16)
        y: finder.y
        spacing: 8
        Button {
            objectName: "unread"
            text: qsTr("Unread")
            checked: !view.all
            pixels: view.pixels
            onClicked: view.all = false
        }
        Button {
            objectName: "all"
            text: qsTr("All")
            checked: view.all
            pixels: view.pixels
            onClicked: view.all = true
        }
    }

    Button {
        objectName: "readAll"
        x: view.pixels.snap(parent.width - width - 18)
        y: finder.y
        text: qsTr("Mark all read")
        enabled: view.unread > 0 && view.trouble === ""
        pixels: view.pixels
        onClicked: view.asked("readAll", null, 0)
    }

    Line {
        id: top
        y: view.pixels.snap(finder.y + finder.height + 14)
        width: parent.width
        height: view.pixels.line
    }
    Line {
        id: side
        x: view.pixels.snap(parent.width * 0.475)
        y: top.y
        width: view.pixels.line
        height: parent.height - y
    }

    ListView {
        id: list
        objectName: "list"

        function enter() {
            if (!view.notice)
                view.move(view.next(0, 1));
            forceActiveFocus();
        }

        y: top.y + top.height
        width: side.x
        height: parent.height - y
        clip: true
        focus: true
        activeFocusOnTab: true
        model: view.lines.length
        // The bar scrolls; dragging does not.
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false

        Accessible.role: Accessible.List

        Keys.onPressed: event => {
            const place = view.lines.findIndex(line => line.notice && line.notice.id === view.chosen);
            event.accepted = true;
            if (event.key === Qt.Key_Down)
                view.move(view.next(place + 1, 1));
            else if (event.key === Qt.Key_Up)
                view.move(view.next(place - 1, -1));
            else if (event.key === Qt.Key_Home)
                view.move(view.next(0, 1));
            else if (event.key === Qt.Key_End)
                view.move(view.next(view.lines.length - 1, -1));
            else if (event.key === Qt.Key_Delete)
                view.remove();
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                view.answer();
            else
                event.accepted = false;
        }

        delegate: Item {
            id: row
            required property int index
            readonly property var line: view.lines[index] ?? null
            readonly property var notice: line?.notice ?? null
            readonly property bool lit: notice !== null && notice.id === view.chosen
            readonly property color ink: lit ? Theme.accentInk : Theme.ink

            objectName: "line" + index
            width: list.width
            height: view.pixels.snap(Theme.fontSize + (notice ? 16 : 14))

            Accessible.role: notice ? Accessible.ListItem : Accessible.Heading
            Accessible.name: notice ? [name.text, title.text, time.text, notice.unread ? qsTr("unread") : ""]
                .filter(text => text !== "").join(", ") : day.text
            Accessible.selected: lit

            Label {
                id: day
                objectName: "day"
                x: 18
                y: view.pixels.snap(parent.height - height - 4)
                visible: row.notice === null
                text: row.line?.day ? NoticeLook.dayOf(row.line.day, row.line.ago) : ""
                color: Theme.dim
                font.pixelSize: Theme.smallFontSize
            }

            Rectangle {
                objectName: "lit"
                anchors.fill: parent
                visible: row.lit
                color: Theme.accent
                border.width: Theme.accentFaint ? view.pixels.line : 0
                border.color: Theme.ink
            }
            Label {
                id: name
                objectName: "name"
                x: 18
                y: view.pixels.snap((parent.height - height) / 2)
                width: Math.min(implicitWidth, row.width * 0.4)
                visible: row.notice !== null
                text: row.notice ? NoticeLook.nameOf(row.notice) : ""
                elide: Text.ElideRight
                font.bold: row.notice?.unread ?? false
                color: row.ink
            }
            Label {
                id: title
                objectName: "title"
                x: view.pixels.snap(name.x + name.width + Theme.fontSize)
                y: name.y
                width: time.x - x - 10
                visible: name.visible
                text: row.notice ? Rules.headline(row.notice) : ""
                elide: Text.ElideRight
                maximumLineCount: 1
                font.bold: name.font.bold
                color: row.ink
            }
            Label {
                id: time
                x: row.width - width - 18
                y: name.y
                visible: name.visible
                text: row.notice ? Format.time(row.notice.time) : ""
                color: row.lit ? row.ink : Theme.dim
            }
            MouseArea {
                anchors.fill: parent
                enabled: row.notice !== null
                onClicked: {
                    list.forceActiveFocus();
                    view.choose(row.notice.id);
                }
            }
        }

        Label {
            objectName: "empty"
            x: 18
            y: 14
            width: parent.width - 36
            visible: view.lines.length === 0
            text: finder.text !== "" ? qsTr("Nothing found.") : view.all ? qsTr("No notices.") : qsTr("Nothing unread.")
            wrapMode: Text.Wrap
        }
    }

    ScrollBar {
        x: side.x - width - 5
        y: list.y + 5
        height: list.height - 10
        overlay: true
        flickable: list
        pixels: view.pixels
    }

    // The chosen one.
    Item {
        id: whole
        x: side.x + side.width
        y: list.y
        width: parent.width - x
        height: foot.y - y
        visible: view.notice !== null
        readonly property real margin: view.pixels.snap(22)

        Icon {
            id: icon
            x: whole.margin
            y: whole.margin
            size: 48
            ratio: view.pixels.ratio
            name: view.notice ? NoticeLook.drawingOf(view.notice) : "mgem-notices"
            picture: view.notice ? NoticeLook.pictureOf(view.notice) : ""
        }
        Column {
            id: head
            x: view.pixels.snap(icon.x + icon.width + 16)
            y: whole.margin
            width: parent.width - x - whole.margin
            spacing: view.pixels.snap(5)
            Label {
                objectName: "wholeTitle"
                width: parent.width
                visible: text !== ""
                text: view.notice?.title ?? ""
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                font.bold: true
                font.pixelSize: Theme.fontSize + 4
            }
            Label {
                objectName: "from"
                width: parent.width
                text: view.notice ? qsTr("%1, %2 at %3").arg(NoticeLook.nameOf(view.notice))
                    .arg(dayName(NoticeLook.dayOf(view.notice.time, Rules.daysAgo(view.notice.time, clock.today))))
                    .arg(Format.time(view.notice.time)) : ""
                wrapMode: Text.Wrap
                color: Theme.dim
                font.pixelSize: Theme.smallFontSize

                // Within a sentence.
                function dayName(name: string): string {
                    return name.charAt(0).toLowerCase() + name.slice(1);
                }
            }
        }

        Flickable {
            id: words
            x: whole.margin
            y: view.pixels.snap(Math.max(icon.y + icon.height, head.y + head.height) + 18)
            width: parent.width - 2 * x
            // The buttons follow the text, and stay in view when it is long.
            height: Math.max(0, Math.min(contentHeight, whole.height - y - deeds.height - 2 * whole.margin))
            contentHeight: said.text === "" ? 0 : said.height
            clip: true
            acceptedButtons: Qt.NoButton
            boundsBehavior: Flickable.StopAtBounds
            Label {
                id: said
                objectName: "wholeText"
                width: words.width
                text: view.notice?.text ?? ""
                wrapMode: Text.Wrap
            }
        }
        ScrollBar {
            x: parent.width - width - 5
            y: words.y
            height: words.height
            visible: words.contentHeight > words.height
            overlay: true
            flickable: words
            pixels: view.pixels
        }

        Flow {
            id: deeds
            readonly property var names: view.notice?.actions.map(action => action.text) ?? []
            x: whole.margin
            y: view.pixels.snap(words.y + words.height + (words.height > 0 ? whole.margin : 0))
            width: parent.width - 2 * x
            spacing: 10
            Repeater {
                model: view.notice?.actions ?? []
                Button {
                    required property int index
                    required property var modelData
                    objectName: "action" + index
                    width: Math.min(implicitWidth, deeds.width)
                    text: modelData.text || qsTr("Open")
                    // What a click does has no name with many programs, and is there with one as well.
                    readonly property bool twice: modelData.text === "" && deeds.names.includes(text)
                    visible: !twice
                    primary: modelData.key === Rules.defaultKey
                    enabled: view.trouble === ""
                    pixels: view.pixels
                    onClicked: view.asked("act", view.notice, index)
                }
            }
            Button {
                objectName: "delete"
                text: qsTr("Delete")
                enabled: view.trouble === ""
                pixels: view.pixels
                onClicked: view.remove()
            }
        }
    }

    Label {
        objectName: "trouble"
        x: whole.x + whole.margin
        y: whole.y + whole.margin
        width: whole.width - 2 * whole.margin
        visible: view.trouble !== "" && !whole.visible
        text: view.trouble
        color: Theme.error
        wrapMode: Text.Wrap
    }

    Item {
        id: foot
        x: whole.x
        y: view.pixels.snap(parent.height - height)
        width: whole.width
        height: visible ? view.pixels.snap(choices.y + choices.height + 20) : 0
        visible: view.program !== ""

        Line {
            width: parent.width
            height: view.pixels.line
            opacity: 0.25
        }
        Label {
            id: from
            objectName: "program"
            x: whole.margin
            y: view.pixels.snap(16)
            width: parent.width - 2 * x
            text: view.notice ? qsTr("From %1").arg(NoticeLook.nameOf(view.notice)) : ""
            elide: Text.ElideRight
        }
        Row {
            id: choices
            x: whole.margin
            y: view.pixels.snap(from.y + from.height + 10)
            spacing: 8
            Repeater {
                model: [{ name: qsTr("Show"), show: "yes" }, { name: qsTr("Only keep"), show: "keep" },
                    { name: qsTr("Never"), show: "never" }]
                Button {
                    required property var modelData
                    objectName: "show-" + modelData.show
                    text: modelData.name
                    checked: Look.noticesOf(view.values, view.program) === modelData.show
                    pixels: view.pixels
                    onClicked: view.choiceAsked(view.program, modelData.show)
                }
            }
        }
    }
}
