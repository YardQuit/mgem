// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Mgem.Region
import Mgem.Settings
import Mgem.Toolkit
import "NoticeRules.js" as Rules

/*! What hangs from the bell in the menu bar. */
MenuPopup {
    id: popup

    required property NoticeKeeper keeper
    required property Settings settings

    // As they were when it was opened: another one must not come under the pointer.
    property var listed: []
    property int unread: 0

    /*! Opens it under \a item with what is unread now. */
    function openMenu(item: Item) {
        listed = keeper.latest;
        unread = keeper.unread;
        openUnder(item);
    }

    grabs: false
    fontFamily: Theme.barFontFamily
    fontSize: Theme.barFontSize

    component LatestItem: MenuItem {
        required property int place
        readonly property var notice: popup.listed[place] ?? null
        present: notice !== null
        text: notice ? Rules.cut(NoticeLook.nameOf(notice) + ": " + Rules.headline(notice), 42) : ""
        keys: !notice ? "" : Rules.daysAgo(notice.time, new Date()) === 0 ? Format.time(notice.time)
            : Format.day(notice.time, "d MMM")
        onTriggered: Quickshell.execDetached(["mgem-notices", String(notice.id)])
    }

    MenuItem {
        text: qsTr("Not disturbed")
        keys: popup.settings.values.notDisturbed ? qsTr("On") : qsTr("Off")
        onTriggered: popup.settings.save(values => ({ notDisturbed: !values.notDisturbed }))
    }
    MenuItem { line: true }
    LatestItem { place: 0 }
    LatestItem { place: 1 }
    LatestItem { place: 2 }
    LatestItem { place: 3 }
    LatestItem { place: 4 }
    MenuItem { line: true; present: popup.listed.length > 0 }
    MenuItem {
        text: qsTr("Mark all as read")
        enabled: popup.unread > 0
        onTriggered: popup.keeper.ask("readAll", null)
    }
    MenuItem { text: qsTr("All notices..."); onTriggered: Quickshell.execDetached(["mgem-notices"]) }
    MenuItem { enabled: false; text: popup.unread > 0 ? qsTr("%1 unread").arg(popup.unread) : qsTr("Nothing unread") }
}
