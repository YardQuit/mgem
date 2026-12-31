// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick

/*!
    Whether the keyboard or the pointer was used last, window by window. A window is known here by its content item,
    Window.contentItem. It is the keyboard's once keys() says that one moved it there, and the pointer's again when
    the pointer moves or is pressed there, or the window is hidden.
*/
QtObject {
    id: used

    /*! The content item of the window where the keyboard was used last, or null. */
    property Item keyboard: null

    /*! A key moved the keyboard in the window of \a content. */
    function keys(content: Item) {
        keyboard = content;
    }

    /*! Watches the pointer in the window of \a content from now on. */
    function watch(content: Item) {
        if (!content || watched.includes(content))
            return;
        // A window that is gone has left a null.
        watched = watched.filter(one => one).concat(content);
        hover.createObject(content);
        presses.createObject(content);
        // The first Tab in a window that was just opened: nothing in it that Tab stops at has the keyboard, so the key
        // comes all the way out here before it moves it.
        content.Keys.pressed.connect(event => {
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
                keys(content);
        });
    }

    function pointer(content: Item) {
        if (keyboard === content)
            keyboard = null;
    }

    property var watched: []

    // Handlers of the content item itself hear of the pointer also over what is in it, and keep nothing from that.
    readonly property Component hover: Component {
        HoverHandler {
            property point at
            property bool seen: false

            // Where it first is, a window may just have opened under it. It has moved when it is elsewhere, which it
            // is not when something is scrolled or laid out under it.
            onPointChanged: {
                if (!hovered)
                    return;
                const now = point.scenePosition;
                if (seen && (now.x !== at.x || now.y !== at.y))
                    used.pointer(parent);
                at = now;
                seen = true;
            }
        }
    }

    // A press does not get down to the content item, so this lies over the window. Its handler takes nothing: what it
    // sees goes on to what is below. A hover handler here would keep the hovering from there.
    readonly property Component presses: Component {
        Item {
            id: over

            // Tab may leave something that says nothing of its keys, so the way the keyboard goes is looked at: to the
            // next stop of Tab or the one before, with nothing pressed. QtQuick.Templates would say how it came, but
            // loading that lets the shortcuts of hidden dialogs take keys from their window.
            // Of no type, as this singleton can be gone before the window is, and then it is undefined.
            readonly property var focused: Window.activeFocusItem
            property Item before: null

            function holds(outer: Item, item: Item): bool {
                while (item && item !== outer)
                    item = item.parent;
                return item !== null;
            }

            onFocusedChanged: {
                // What is around the new one had the keyboard only as long as nothing in it did, as in a new window.
                if (before && focused && !press.active && !holds(before, focused)
                        && (before.nextItemInFocusChain(true) === focused
                            || before.nextItemInFocusChain(false) === focused))
                    used.keys(parent);
                before = focused ?? null;
            }

            anchors.fill: parent
            z: 1000000
            PointHandler {
                id: press
                acceptedButtons: Qt.AllButtons
                onActiveChanged: if (active) used.pointer(over.parent)
            }
        }
    }
}
