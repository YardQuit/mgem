// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    Lies over what something is answered with for another program, and lets no key and no button through to that until
    the hands have been still. What it lies on forwards its keys to this. Escape and the right button, which give
    nothing away, leave it at any time.

    A click has to be meant for this window too: until the pointer has \l moved in it, none goes through. Otherwise a
    program could have its own window, in which one clicks slowly, go away from over an answer. Keys do not wait for
    that. It has to stay visible as long as that is to hold, also when it is \l open.
*/
Item {
    id: guard

    /*! Shared by the screens, as there can be one hand on the keyboard and one on the mouse. */
    required property StillHands hands

    /*! Whether keys and buttons go through. A window can ask for more than still hands. */
    property bool open: hands.over

    /*!
        Whether the pointer has clearly been moved in the window since that last came under it: when it opened, when
        what lay over it went, when it was put elsewhere, or when the keyboard came back from another window. A finger
        has to tap in two places that are as far apart. Where what lay over it went as the hand was on its way, what
        counts is how it moves after a short rest.
    */
    readonly property alias moved: way.moved
    /*! Whether the last click went nowhere as the pointer had not \l moved, which the window can then say. */
    readonly property alias refused: way.refused
    /*! Whether a menu of the window's own is open. Nothing begins anew when it takes the keyboard. */
    property bool busy: false
    /*! Whether the person has chosen that the keyboard goes to the window under the pointer. */
    property bool keyboardFollows: false

    /*! It is not wanted. */
    signal abandoned

    // The keys that were let through and are held down still.
    property var through: []

    // Runs for a second after a key that marks something.
    Timer { id: marked; interval: guard.hands.interval }
    // The pointer has just come into the window, or the keyboard has. The one and the other together, in either order,
    // mean that a window over this one went, where the keyboard does not follow the pointer. A click takes longer. Where
    // it follows there is no click, and a busy computer can take a while.
    Timer { id: entered; interval: guard.keyboardFollows ? 300 : 100 }
    Timer { id: focused; interval: 100 }
    // Then they also come together.
    Timer { id: opened; interval: 1000 }

    anchors.fill: parent

    // By its place on the keyboard, as Shift can change which key it is while it is held.
    function named(event: var): string {
        return "key " + event.nativeScanCode;
    }

    readonly property bool shown: visible && Window.visibility !== Window.Hidden
    onShownChanged: {
        if (shown)
            opened.restart();
        way.anew();
    }

    // Whether the keyboard is with another window, or was there until now, and not only with a menu of this one.
    property bool away: true

    Window.onActiveChanged: {
        if (!Window.active) {
            away = away || !busy;
            return;
        }
        // The keyboard has come. Keys that were let go in another window are not told of here.
        if (away || hands.held.some(one => one.startsWith("key")))
            hands.forget("key");
        // The way to a part of this that was seen beside another window was perhaps meant for that one.
        if (away) {
            focused.restart();
            way.back();
        }
        away = false;
    }

    Keys.onPressed: event => {
        event.accepted = false;
        if (event.key === Qt.Key_Escape)
            return;
        // Nothing is chosen with letters, so those are meant for something else. So is what would take the answer right
        // after an arrow: Up and Return repeat a command in a terminal.
        const takes = [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key);
        if (open && !(event.text > " ") && !(takes && marked.running)) {
            if (!takes)
                marked.restart();
            through = through.concat([named(event)]);
            return;
        }
        hands.press(named(event));
        event.accepted = true;
    }
    Keys.onReleased: event => {
        event.accepted = false;
        if (event.isAutoRepeat)
            return;
        // One that was pressed before this came up counts too.
        if (through.includes(named(event)))
            through = through.filter(one => one !== named(event));
        else
            hands.release(named(event));
    }

    // The way of the pointer, and that of a finger from one tap to another.
    QtObject {
        id: way

        // A hand that clicks moves the pointer by a few units.
        readonly property real enough: 24
        property bool pointed: false
        property bool tapped: false
        readonly property bool moved: pointed || tapped
        property bool refused: false
        // How far the pointer has to go from where, and where it was last. Null while it is not in the window.
        property real needed: enough
        property var from: null
        property var last: null
        // Whether the hand was on its way when the window came to lie under it, and has not rested since.
        property bool passing: false
        readonly property Timer rest: Timer { interval: 200; onTriggered: way.passing = false }
        // Where a finger tapped first.
        property var tap: null

        function far(one: point, other: point, distance: real): bool {
            return Math.hypot(one.x - other.x, one.y - other.y) >= distance;
        }

        // The pointer has come into the window or has left it, or the window has come to lie under it.
        function enter() {
            pointed = passing = false;
            from = last = null;
            if (!hover.hovered)
                return;
            start(hover.point.position);
            if (entered.running && focused.running && !opened.running && !guard.keyboardFollows) {
                passing = true;
                rest.restart();
            }
        }

        function start(at: point) {
            from = last = at;
            // Who comes in slowly over the edge has less to go to what is beside it, where nothing is that answers.
            const edge = Math.min(at.x, at.y, guard.width - at.x, guard.height - at.y);
            needed = edge <= 6 ? enough / 2 : enough;
        }

        function go(to: point) {
            if (!from)
                return start(to);
            if (passing) {
                if (far(to, last, 1))
                    rest.restart();
                return start(to);
            }
            // So much at once is the window that was moved. After a quick hand more steps follow.
            if (far(to, last, enough))
                from = Qt.point(from.x + to.x - last.x, from.y + to.y - last.y);
            last = to;
            if (far(to, from, needed))
                pointed = true;
        }

        // A button was pressed, or a finger has tapped.
        function press(at: point, finger: bool) {
            if (moved)
                return;
            if (!finger)
                start(at);
            else if (!tap)
                tap = at;
            else if (far(at, tap, enough))
                tapped = true;
        }

        function forgetTaps() {
            tapped = refused = false;
            tap = null;
        }

        function anew() {
            enter();
            forgetTaps();
        }

        // The keyboard has come back. Where it follows the pointer, or the window has just opened, the way in counts.
        function back() {
            if (!entered.running || !opened.running && !guard.keyboardFollows)
                enter();
            forgetTaps();
        }

        onMovedChanged: refused = false
    }

    HoverHandler {
        id: hover
        // A tap has the pointer leave and come back, so that says nothing of the finger.
        onHoveredChanged: {
            if (hovered)
                entered.restart();
            way.enter();
        }
        onPointChanged: {
            if (hovered && !way.pointed)
                way.go(point.position);
        }
    }

    // Not at once, as a menu of the window's own is closed a moment before the keyboard is back.
    Timer {
        interval: 200
        running: !guard.Window.active && !guard.busy
        onTriggered: guard.away = true
    }

    MouseArea {
        anchors.fill: parent
        enabled: !guard.open || !guard.moved
        acceptedButtons: Qt.AllButtons
        onPressed: event => {
            way.press(Qt.point(event.x, event.y), event.source !== Qt.MouseEventNotSynthesized);
            if (!guard.open)
                guard.hands.press("button " + event.button);
            else if (guard.moved)
                event.accepted = false;
            else
                way.refused = true;
        }
        onReleased: event => {
            if (guard.hands.held.includes("button " + event.button))
                guard.hands.release("button " + event.button);
            if (event.button === Qt.RightButton)
                guard.abandoned();
        }
        onCanceled: guard.hands.forget("button")
    }
}
