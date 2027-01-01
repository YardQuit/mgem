// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Region
import Mgem.Settings
import Mgem.Toolkit
import "NoticeRules.js" as Rules

/*!
    The inside of the Notices window: a list by day, and the chosen notice beside it, or in its place where the window
    is narrow. It says what was asked for; NoticesWindow does it.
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
    /*! Whether there is no room for the list beside a notice, which is then shown in its place, with a way back. */
    readonly property bool narrow: width < Theme.fontSize * 44
    /*! Whether a notice is shown in place of the list. */
    readonly property bool turned: narrow && opened && notice !== null

    /*! The \a notice, or for "readAll" none, is to be changed as NoticeRules.wishes has it. */
    signal asked(what: string, notice: var, action: int)
    /*! What becomes of the notices of a \a program from now on, as Look.noticesOf has it. */
    signal choiceAsked(program: string, show: string)

    /*! Goes to the box to search with. */
    function find() {
        opened = false;
        finder.takeFocus();
    }

    /*! Goes back to the list where a notice is in its place, or ends a search. Returns whether either was so. */
    function goBack(): bool {
        if (turned) {
            opened = false;
            return true;
        }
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
        opened = found !== null;
        if (found?.unread)
            asked("read", found, 0);
    }

    // Whether the chosen one was opened, and not only lit in a narrow list.
    property bool opened: false
    onNarrowChanged: if (!narrow && notice) choose(chosen)
    onTurnedChanged: (turned ? page : list).forceActiveFocus()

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
        // A notice that is not seen is not read.
        if (narrow && !turned)
            chosen = id;
        else
            choose(id);
        const place = lines.findIndex(line => line.notice?.id === id);
        list.positionViewAtIndex(lines[place - 1]?.day ? place - 1 : place, ListView.Contain);
        list.positionViewAtIndex(place, ListView.Contain);
    }

    // Goes a page down or up in the list, for the window's keys. A notice that is shown alone is scrolled instead.
    function page(by: int): bool {
        if (turned)
            return false;
        let id = chosen;
        let place = lines.findIndex(line => line.notice && line.notice.id === chosen);
        for (let left = PageKeys.rows(list.height, Theme.fontSize + 16); left > 0; left--) {
            const other = next(place < 0 ? 0 : place + by, place < 0 ? 1 : by);
            if (other === 0)
                break;
            id = other;
            place = lines.findIndex(line => line.notice?.id === other);
        }
        if (id === chosen)
            return false;
        move(id);
        return true;
    }

    function remove() {
        if (!notice || trouble !== "")
            return;
        const place = lines.findIndex(line => line.notice?.id === chosen);
        const other = next(place + 1, 1) || next(place - 1, -1);
        asked("delete", notice, 0);
        if (other === 0)
            chosen = 0;
        move(other);
    }

    // What Return does.
    function answer() {
        if (narrow && !turned) {
            choose(chosen);
            return;
        }
        const place = notice && trouble === "" ? Rules.defaultOf(notice) : -1;
        if (place >= 0)
            asked("act", notice, place);
    }

    // The keys that go through the notices, from the list and from the one that is shown.
    function steer(event: var) {
        const place = view.lines.findIndex(line => line.notice && line.notice.id === view.chosen);
        event.accepted = true;
        const key = ViKeys.arrow(event) || event.key;
        if (key === Qt.Key_Down)
            view.move(view.next(place + 1, 1));
        else if (key === Qt.Key_Up)
            view.move(view.next(place - 1, -1));
        else if (key === Qt.Key_Home)
            view.move(view.next(0, 1));
        else if (key === Qt.Key_End)
            view.move(view.next(view.lines.length - 1, -1));
        else if (key === Qt.Key_Delete)
            view.remove();
        else if (key === Qt.Key_Return || key === Qt.Key_Enter)
            view.answer();
        else
            event.accepted = false;
    }

    QtObject {
        id: clock
        // Looked at again whenever the list changes, which is often enough for the names of the days.
        readonly property date today: { view.notices; return new Date(); }
    }

    // How far things keep from the edge of the window.
    readonly property int edge: narrow ? 12 : 18

    component Line: Rectangle {
        color: Theme.ink
    }

    TextBox {
        id: finder
        objectName: "search"
        x: view.edge
        y: view.pixels.snap(16)
        width: (view.narrow ? view.width : side.x) - 2 * x
        visible: !view.turned
        label: qsTr("Search")
        hint: qsTr("Search")
        pixels: view.pixels
        onAccepted: list.enter()
        Keys.onDownPressed: list.enter()
    }

    Row {
        id: kinds
        x: view.narrow ? view.edge : view.pixels.snap(side.x + 16)
        y: view.narrow ? view.pixels.snap(finder.y + finder.height + 8) : finder.y
        visible: !view.turned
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
        id: readAll
        objectName: "readAll"
        // Below the two where there is no room beside them.
        readonly property bool below: parent.width - width - view.edge < kinds.x + kinds.width + 8
        x: below ? kinds.x : view.pixels.snap(parent.width - width - view.edge)
        y: below ? view.pixels.snap(kinds.y + kinds.height + 8) : kinds.y
        visible: !view.turned
        text: qsTr("Mark all read")
        enabled: view.unread > 0 && view.trouble === ""
        pixels: view.pixels
        onClicked: view.asked("readAll", null, 0)
    }

    Button {
        id: back
        objectName: "back"
        x: view.edge
        y: finder.y
        visible: view.turned
        text: qsTr("All notices")
        pixels: view.pixels
        onClicked: view.goBack()
    }

    Line {
        id: top
        y: view.pixels.snap((view.turned ? back.y + back.height
            : Math.max(finder.y + finder.height, readAll.y + readAll.height)) + 14)
        width: parent.width
        height: view.pixels.line
    }
    Line {
        id: side
        x: view.narrow ? 0 : view.pixels.snap(parent.width * 0.475)
        visible: !view.narrow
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
        width: view.narrow ? view.width : side.x
        height: (why.inList ? why.y - 10 : parent.height) - y
        visible: !view.turned
        clip: true
        focus: true
        activeFocusOnTab: true
        model: view.lines.length
        // The bar scrolls; dragging does not.
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false

        Accessible.role: Accessible.List

        Keys.onPressed: event => view.steer(event)

        delegate: Item {
            id: row
            required property int index
            readonly property var line: view.lines[index] ?? null
            readonly property var notice: line?.notice ?? null
            readonly property bool lit: notice !== null && notice.id === view.chosen
            readonly property color ink: lit ? Theme.accentInk : Theme.ink

            objectName: "line" + index
            width: list.width
            height: notice ? view.pixels.snap(Theme.fontSize + 16) : view.pixels.snap(day.height + 12)

            Accessible.role: notice ? Accessible.ListItem : Accessible.Heading
            Accessible.name: notice ? [name.text, title.text, time.text, notice.unread ? qsTr("unread") : ""]
                .filter(text => text !== "").join(", ") : day.text
            Accessible.selected: lit

            Headline {
                id: day
                objectName: "day"
                x: view.pixels.snap(view.edge - 8)
                y: view.pixels.snap(8)
                // The scroll bar lies beside it.
                width: parent.width - x - view.edge
                visible: row.notice === null
                text: row.line?.day ? NoticeLook.dayOf(row.line.day, row.line.ago) : ""
                pixels: view.pixels
                // The line says it.
                Accessible.ignored: true
            }

            SelectionFill {
                objectName: "lit"
                anchors.fill: parent
                visible: row.lit
                pixels: view.pixels
            }
            Label {
                id: name
                objectName: "name"
                x: view.edge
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
                x: row.width - width - view.edge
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
            x: view.edge
            y: 14
            width: parent.width - 2 * x
            visible: view.lines.length === 0
            text: finder.text !== "" ? qsTr("Nothing found.") : view.all ? qsTr("No notices.") : qsTr("Nothing unread.")
            wrapMode: Text.Wrap
        }
    }

    ScrollBar {
        x: list.width - width - 5
        visible: list.visible
        y: list.y + 5
        height: list.height - 10
        overlay: true
        flickable: list
        pixels: view.pixels
    }

    // The chosen one, and what becomes of others from its program.
    LeastHeight {
        id: page
        objectName: "page"
        x: view.narrow ? 0 : side.x + side.width
        y: top.y + top.height
        width: parent.width - x
        height: parent.height - y
        visible: view.notice !== null && (view.turned || !view.narrow)
        least: whole.needed + foot.height
        Keys.onPressed: event => view.steer(event)

        Item {
            id: whole
            width: parent.width
            height: foot.y
            readonly property real margin: view.narrow ? view.edge : view.pixels.snap(22)
            // A few lines of the text are always seen. In a narrow window all of it scrolls with the rest.
            readonly property real needed: words.y + deeds.height + 2 * margin
                + (view.narrow ? words.contentHeight : Math.min(words.contentHeight, Theme.fontSize * 4))

            Icon {
                id: icon
                x: whole.margin
                y: whole.margin
                size: view.narrow ? 32 : 48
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

        Item {
            id: foot
            y: view.pixels.snap(parent.height - height)
            width: parent.width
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

    ScrollBar {
        x: parent.width - width - 4
        y: page.y + 5
        height: page.height - 10
        visible: page.visible && page.low
        overlay: true
        flickable: page
        pixels: view.pixels
    }

    Label {
        id: why
        objectName: "trouble"
        // Under the list where that has the whole window.
        readonly property bool inList: visible && view.narrow
        x: page.x + whole.margin
        y: view.pixels.snap(view.narrow ? parent.height - height - 10 : page.y + whole.margin)
        width: page.width - 2 * whole.margin
        visible: view.trouble !== "" && !page.visible
        text: view.trouble
        color: Theme.error
        wrapMode: Text.Wrap
    }
}
