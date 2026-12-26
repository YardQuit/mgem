// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    Scrolls a Flickable, or a view made from one. The length of the bar shows how
    much is in view. The bar can be dragged, a press in the track moves a page
    and a press on an arrow moves a step; both go on while the button is held.

    Give it a length; its thickness is its own.
*/
Item {
    id: bar

    /*! What is scrolled. Without it the track is empty. */
    property Flickable flickable: null
    /*! Whether the bar stands upright and scrolls up and down. */
    property bool vertical: true
    /*! A thin bar without arrows, to lie over the edge of the contents. Hidden when all is in view. */
    property bool overlay: false
    /*! The pixels of the screen the bar is on. */
    property PixelGrid pixels: PixelGrid {}
    /*! How far an arrow moves. */
    property real stepLength: 60

    /*! The furthest position; 0 when all is in view. */
    readonly property real most: Math.max(0, total - seen)
    /*! How far the contents are scrolled, from 0 to \l most. */
    readonly property real position: clamp(offset - origin)

    readonly property real total: !flickable ? 0 : vertical ? flickable.contentHeight : flickable.contentWidth
    readonly property real seen: !flickable ? 0 : vertical ? flickable.height : flickable.width
    readonly property real origin: !flickable ? 0 : vertical ? flickable.originY : flickable.originX
    readonly property real offset: !flickable ? 0 : vertical ? flickable.contentY : flickable.contentX
    readonly property real arrowLength: overlay ? 0 : pixels.snap(16)
    readonly property real trackLength: Math.max(0, (vertical ? height : width) - 2 * arrowLength)
    readonly property real thumbLength: Math.min(trackLength, Math.max(24, trackLength * seen / Math.max(1, total)))
    readonly property real room: trackLength - thumbLength

    /*! Moves the contents to \a target at once. */
    function moveTo(target: real) {
        glide.stop();
        place(target);
    }

    /*! Glides \a count steps, back when it is negative. */
    function step(count: real) {
        glideBy(count * stepLength);
    }

    /*! Glides \a count pages, back when it is negative. A page keeps a little of the last one in view. */
    function page(count: real) {
        glideBy(count * seen * 0.9);
    }

    function clamp(value: real): real {
        return Math.max(0, Math.min(most, value));
    }

    function thumbAt(value: real): real {
        return most > 0 ? value / most * room : 0;
    }

    function place(target: real) {
        if (!flickable)
            return;
        const to = origin + pixels.snap(clamp(target));
        if (vertical)
            flickable.contentY = to;
        else
            flickable.contentX = to;
    }

    // A glide that follows another starts from where that one was going, so quick presses add up.
    function glideBy(length: real) {
        if (!flickable)
            return;
        const to = clamp((glide.running ? glide.to : position) + length);
        glide.stop();
        flickable.cancelFlick();
        glide.from = position;
        glide.to = to;
        glide.start();
    }

    implicitWidth: overlay ? 13 : 16
    implicitHeight: implicitWidth
    visible: !overlay || most > 0

    Accessible.role: Accessible.ScrollBar

    NumberAnimation {
        id: glide
        target: glider
        property: "at"
        duration: 220
        easing.type: Easing.OutCubic
    }

    QtObject {
        id: glider
        property real at: 0
        onAtChanged: if (glide.running) bar.place(at)
    }

    // The wheel and the touchpad take over from a glide.
    Connections {
        target: bar.flickable
        function onMovementStarted() { glide.stop(); }
    }

    MarkButton {
        id: back
        width: bar.pixels.snap(16)
        height: width
        visible: !bar.overlay
        mark: bar.vertical ? "up" : "left"
        label: bar.vertical ? qsTr("Scroll up") : qsTr("Scroll left")
        pixels: bar.pixels
        onPressed: bar.step(-1)
    }

    MarkButton {
        id: forward
        x: bar.vertical ? 0 : bar.pixels.snap(bar.width - width)
        y: bar.vertical ? bar.pixels.snap(bar.height - height) : 0
        width: bar.pixels.snap(16)
        height: width
        visible: !bar.overlay
        mark: bar.vertical ? "down" : "right"
        label: bar.vertical ? qsTr("Scroll down") : qsTr("Scroll right")
        pixels: bar.pixels
        onPressed: bar.step(1)
    }

    MouseArea {
        id: track

        // Where in the bar it was taken hold of; negative when it is not being dragged.
        property real hold: -1
        // The way a press beside the bar moves: -1, 1, or 0 for none.
        property int way: 0

        function along(): real {
            return bar.vertical ? mouseY : mouseX;
        }

        // Which side of the bar the pointer is on, reckoned from where a glide will end.
        function side(): int {
            const start = bar.thumbAt(glide.running ? glide.to : bar.position);
            return along() < start ? -1 : along() >= start + bar.thumbLength ? 1 : 0;
        }

        x: bar.vertical ? 0 : bar.arrowLength
        y: bar.vertical ? bar.arrowLength : 0
        width: bar.vertical ? bar.width : bar.trackLength
        height: bar.vertical ? bar.trackLength : bar.height
        enabled: bar.most > 0
        preventStealing: true

        onPressed: {
            const start = bar.thumbAt(bar.position);
            if (along() >= start && along() < start + bar.thumbLength) {
                hold = along() - start;
            } else {
                way = side();
                bar.page(way);
            }
        }
        onPositionChanged: if (hold >= 0 && bar.room > 0) bar.moveTo((along() - hold) / bar.room * bar.most)
        onReleased: { hold = -1; way = 0; }
        onCanceled: { hold = -1; way = 0; }
        onWheel: event => {
            const fine = bar.vertical ? event.pixelDelta.y : event.pixelDelta.x || event.pixelDelta.y;
            if (fine)
                bar.moveTo(bar.position - fine);
            else
                bar.step(-(event.angleDelta.y || event.angleDelta.x) / 120);
        }

        Rectangle {
            readonly property real start: bar.pixels.snap(bar.thumbAt(bar.position))
            readonly property real span: bar.pixels.snap(bar.thumbLength)
            readonly property real inset: bar.pixels.snap(4)
            readonly property real thickness: bar.pixels.snap(bar.overlay ? 5 : 8)

            x: bar.vertical ? inset : start
            y: bar.vertical ? start : inset
            width: bar.vertical ? thickness : span
            height: bar.vertical ? span : thickness
            visible: bar.most > 0
            radius: thickness / 2
            color: Theme.ink
            opacity: bar.overlay && track.hold < 0 ? 0.5 : 1
        }
    }

    Timer {
        interval: 400
        repeat: true
        running: back.pressed || forward.pressed || track.way !== 0
        onRunningChanged: if (!running) interval = 400
        onTriggered: {
            interval = 100;
            if (track.way === 0)
                bar.step(back.pressed ? -1 : 1);
            else if (track.side() === track.way)
                bar.page(track.way);
        }
    }
}
