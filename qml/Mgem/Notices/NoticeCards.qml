// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Mgem.Toolkit

/*! The notices of a NoticeStack below each other, as many as there is room for. */
Item {
    id: cards

    required property NoticeStack stack
    /*! The height that there is room for. The first is always shown. */
    property real room: 10000
    property PixelGrid pixels: PixelGrid {}

    /*! The action at this \a place of a \a notice was chosen. */
    signal acted(notice: var, place: int)
    /*! A \a notice was clicked itself. */
    signal clicked(notice: var)
    /*! A \a notice was put away. */
    signal closed(notice: var)

    /*! How many are seen. */
    readonly property int count: {
        let count = 0;
        for (const place of shownPlaces)
            if (place.index === 0 || place.y + place.height <= room)
                count = Math.max(count, place.index + 1);
        return count;
    }

    // A click goes to what was seen: not to what has just come under the pointer.
    readonly property int settling: 400
    // One that comes under a pointer that lies still is not held by it.
    readonly property bool touched: pointer.hovered && moved
    property bool moved: false
    property point entered

    onTouchedChanged: stack.touched = touched
    Component.onDestruction: stack.touched = false

    // Without the Repeater, which is among them.
    readonly property var shownPlaces: Array.from(places.children).filter(place => place.number !== undefined)

    // The cards stay the same while those around them come and go.
    function follow() {
        const ids = stack.entries.map(entry => entry.notice.id);
        for (let i = known.count - 1; i >= 0; i--)
            if (!ids.includes(known.get(i).number))
                known.remove(i);
        ids.forEach((id, place) => {
            if (known.count <= place || known.get(place).number !== id)
                known.insert(place, { number: id });
        });
    }

    width: pixels.snap(Theme.fontSize * 26.5)
    height: Math.max(0, ...shownPlaces.filter(place => place.index < count).map(place => place.y + place.height))

    ListModel { id: known }

    Connections {
        target: cards.stack
        function onEntriesChanged() { cards.follow(); }
    }
    Component.onCompleted: follow()

    HoverHandler {
        id: pointer
        onHoveredChanged: {
            cards.moved = false;
            cards.entered = point.position;
        }
        onPointChanged: {
            const place = point.position;
            if (hovered && (place.x !== cards.entered.x || place.y !== cards.entered.y))
                cards.moved = true;
        }
    }

    Timer {
        interval: 500
        repeat: true
        running: cards.stack.entries.some(entry => entry.left > 0) && !cards.stack.touched && !cards.stack.hidden
        onTriggered: cards.stack.pass(interval / 1000, cards.count)
    }

    component Place: Item {
        id: place
        required property int index
        required property real number
        // The last one stays until it is gone.
        property var notice: null
        readonly property var now: cards.stack.entries.find(entry => entry.notice.id === number)?.notice ?? null
        property double since: Date.now()
        // The same for the place alone. A program can change its notice all the time.
        property double placed: Date.now()

        function when(start: double, act: var) {
            if (Date.now() - start >= cards.settling)
                act();
        }

        onNowChanged: {
            if (!now)
                return;
            if (notice?.rev !== now.rev)
                since = Date.now();
            notice = now;
        }
        onYChanged: since = placed = Date.now()

        // Under the pointer it only grows, or the cards below would go up and down with each change.
        readonly property real needed: card.item?.height ?? 0
        property real kept: 0
        onNeededChanged: kept = cards.touched ? Math.max(kept, needed) : needed
        Connections {
            target: cards
            function onTouchedChanged() { place.kept = place.needed; }
        }

        width: cards.width
        height: Math.max(kept, needed)

        Loader {
            id: card
            active: place.notice !== null
            visible: place.index < cards.count
            sourceComponent: Item {
                width: face.width
                height: face.height
                RectangularShadow {
                    anchors.fill: face
                    radius: Theme.corner
                    offset.y: 8
                    blur: 20
                    color: Qt.rgba(0, 0, 0, Theme.shadow)
                }
                NoticeCard {
                    id: face
                    objectName: "notice" + place.index
                    notice: place.notice
                    pixels: cards.pixels
                    onActed: action => place.when(place.since, () => cards.acted(notice, action))
                    onClicked: place.when(place.since, () => cards.clicked(notice))
                    // Whatever it says by now, it can be put away.
                    onClosed: place.when(place.placed, () => cards.closed(notice))
                }
            }
        }
    }

    Column {
        id: places
        spacing: cards.pixels.snap(10)
        Repeater { model: known; Place {} }
    }
}
