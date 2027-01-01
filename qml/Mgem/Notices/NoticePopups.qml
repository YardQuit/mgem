// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Toolkit
import "NoticeRules.js" as Rules

/*! The notices on the screen in use, under the menu bar at the \l place of the bell. They never take the keyboard. */
Scope {
    id: popups

    required property NoticeKeeper keeper
    /*! The zone of the menu bar that the bell is in: "left", "centre", or anything else for the right. */
    property string place: "right"
    /*! Whether they are hidden for now, such as while a password is asked for. */
    property alias hidden: shown.hidden
    /*! Whether the screen is locked. What comes then is only kept, but critical ones are shown after it. */
    property alias locked: shown.locked

    /*!
        A notice of the shell's own, which stays until this is null: with a \c title, a \c text and the text of its
        \c button, or an empty one for none. It is kept nowhere. Put away, it comes back when this is set anew.
    */
    property var own: null
    /*! Its button, or it, was clicked. */
    signal ownChosen

    // Which of the shell's own is shown now. No program's notice has the id 0.
    property int ownRev: 0
    function showOwn() {
        if (!own) {
            shown.drop(0);
            return;
        }
        shown.take({ id: 0, rev: ++ownRev, time: new Date(), app: "", name: "MGEM", title: own.title, text: own.text,
            critical: true, unread: false, wait: 0, icon: "preferences-system", picture: "", themed: false,
            actions: own.button ? [{ key: "own", text: own.button }] : [] }, true, false)
    }
    onOwnChanged: showOwn()
    Component.onCompleted: showOwn()

    /*! A \a notice is to be shown whole, in the window. */
    signal opened(notice: var)
    /*! The program of a notice was asked to do something, and may want to come to the front. */
    signal asked

    function act(notice: var, place: int) {
        asked();
        if (notice.id === 0) {
            ownChosen();
            return;
        }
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
                    if (entry.notice.id !== 0)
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
    // under one that fills the screen is not drawn, and could not change its layer. And when the bell is moved, so
    // that a click that was on its way does nothing.
    Variants {
        model: none || shown.hidden || shown.locked ? [] : [`${over ? "over" : "top"} ${place}`]

        PanelWindow {
            id: win
            required property string modelData
            readonly property string side: modelData.split(" ")[1]
            // From the edges of the screen, and for the shadows.
            readonly property int edge: 12
            readonly property int space: 30

            anchors { top: true; bottom: true; left: win.side === "left"; right: win.side !== "left" && win.side !== "centre" }
            implicitWidth: cards.width + space + (side === "centre" ? space : edge)
            exclusionMode: ExclusionMode.Normal
            color: "transparent"
            mask: Region { item: cards }
            WlrLayershell.namespace: "mgem-notices"
            // A critical one is seen over a window that fills the screen.
            WlrLayershell.layer: modelData.startsWith("over") ? WlrLayer.Overlay : WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            NoticeCards {
                id: cards
                x: win.side === "left" ? win.edge : win.side === "centre" ? win.space : parent.width - width - win.edge
                y: win.edge
                stack: shown
                room: parent.height - 2 * win.edge
                pixels: PixelGrid { ratio: win.devicePixelRatio }
                onActed: (notice, place) => popups.act(notice, place)
                onClicked: notice => {
                    if (notice.id === 0) {
                        if (notice.actions.length > 0)
                            popups.act(notice, 0);
                        return;
                    }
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
                onClosed: notice => notice.id === 0 ? shown.drop(0) : popups.keeper.ask("away", notice)
            }
        }
    }
}
