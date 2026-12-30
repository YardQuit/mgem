// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import "Places.js" as Places

/*! Contents that need some height. Where there is less they scroll. */
Flickable {
    id: page

    /*! What is scrolled, laid out in an item that is never lower than \l least. */
    default property alias contents: inside.data
    /*! The least height that the contents can do with. */
    property real least: 0
    /*! Whether there is less. A thin bar then lies over the right edge, where the contents have none of their own. */
    readonly property bool low: least > height
    /*! How far a bar in the contents keeps from that edge. */
    readonly property real barRoom: low ? 13 : 0

    contentWidth: width
    contentHeight: Math.max(height, least)
    acceptedButtons: Qt.NoButton
    boundsBehavior: Flickable.StopAtBounds
    clip: low
    onContentHeightChanged: returnToBounds()
    onHeightChanged: {
        returnToBounds();
        Qt.callLater(follow);
    }

    // What Tab goes to comes into view. A click is on something that is in view, and nothing is to move under it.
    readonly property Item focused: Window.activeFocusItem
    onFocusedChanged: Qt.callLater(follow)
    function follow() {
        if (low && !press.active && Places.within(focused, inside))
            contentY = Places.shownAt(focused, page, 12);
    }

    PointHandler { id: press; acceptedButtons: Qt.AllButtons }

    Item {
        id: inside
        width: page.width
        height: page.contentHeight
    }
}
