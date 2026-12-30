// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Toolkit
import "NoticeRules.js" as Rules

/*! The notices on the screen in use, under the menu bar at the right. They never take the keyboard. */
Scope {
    id: popups

    required property NoticeKeeper keeper
    /*! Whether they are hidden for now, such as while a password is asked for. */
    property alias hidden: shown.hidden
    /*! Whether the screen is locked. What comes then is only kept, but critical ones are shown after it. */
    property alias locked: shown.locked

    /*! A \a notice is to be shown whole, in the window. */
    signal opened(notice: var)
    /*! The program of a notice was asked to do something, and may want to come to the front. */
    signal asked

    function act(notice: var, place: int) {
        asked();
        keeper.ask("act", notice, place);
        // The program can keep it for more, but it has been dealt with here.
        shown.drop(notice.id);
    }

    NoticeStack {
        id: shown
        onOver: notice => popups.keeper.ask("over", notice)
    }

    Connections {
        target: popups.keeper
        function onShown(notice, comes, passing) { shown.take(notice, comes, passing); }
        function onGone(id) { shown.drop(id); }
        function onServingChanged() {
            if (!popups.keeper.serving)
                for (const entry of shown.entries.concat(shown.waiting))
                    shown.drop(entry.notice.id);
        }
    }

    // Whether a critical one has come since there was none at all. It does not change back before that, or a notice
    // that is critical by turns would have the window made anew all the time, and no click would count.
    property bool over: false
    readonly property bool none: shown.entries.length === 0
    readonly property bool critical: shown.entries.some(entry => entry.notice.critical)
    onCriticalChanged: if (critical) over = true
    onNoneChanged: if (none) over = false

    // Made each time, so that it comes on the screen in use. It is made anew for a critical one too: a window that is
    // under one that fills the screen is not drawn, and could not change its layer.
    Variants {
        model: none || shown.hidden || shown.locked ? [] : [over]

        PanelWindow {
            id: win
            required property bool modelData
            // For the shadows.
            readonly property int space: 30

            anchors { top: true; bottom: true; right: true }
            implicitWidth: cards.width + space + cards.anchors.rightMargin
            exclusionMode: ExclusionMode.Normal
            color: "transparent"
            mask: Region { item: cards }
            WlrLayershell.namespace: "mgem-notices"
            // A critical one is seen over a window that fills the screen.
            WlrLayershell.layer: modelData ? WlrLayer.Overlay : WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            NoticeCards {
                id: cards
                anchors { right: parent.right; rightMargin: 12; top: parent.top; topMargin: 12 }
                stack: shown
                room: parent.height - 24
                pixels: PixelGrid { ratio: win.devicePixelRatio }
                onActed: (notice, place) => popups.act(notice, place)
                onClicked: notice => {
                    const place = Rules.defaultOf(notice);
                    if (place >= 0) {
                        popups.act(notice, place);
                        return;
                    }
                    // Without anything to do for the program, the whole of it can be read.
                    if (!shown.entries.find(entry => entry.notice.id === notice.id)?.passing)
                        popups.opened(notice);
                    popups.keeper.ask("read", notice);
                }
                onClosed: notice => popups.keeper.ask("away", notice)
            }
        }
    }
}
