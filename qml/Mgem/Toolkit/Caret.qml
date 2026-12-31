// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    The cursor of a TextInput or TextEdit, as its \c cursorDelegate. It blinks while the box is in use and then
    stays, so that a box that is left alone draws nothing. Qt's own blinks for as long as the box has the keyboard.
*/
Rectangle {
    id: caret

    /*! The TextInput or TextEdit that it is the cursor of. */
    required property Item field
    /*! How long it blinks after it was last used, in milliseconds. */
    property int blinksFor: 15000

    property bool lit: true
    property int turns: 0
    property bool rested: false
    // A TextEdit goes on to blink, and to draw, whatever its delegate shows, unless its cursor is switched off.
    readonly property bool blinksItself: field instanceof TextEdit

    // Shows it, and lets it blink from now on.
    function used() {
        if (rested && blinksItself)
            field.cursorVisible = field.activeFocus;
        rested = false;
        lit = true;
        turns = 0;
        if (field.activeFocus && blink.interval > 0)
            blink.restart();
        else
            blink.stop();
    }

    objectName: "caret"
    width: 1
    color: field.color
    visible: field.activeFocus && (field.cursorVisible || rested && blinksItself) && lit
    Component.onCompleted: used()
    onBlinksForChanged: used()

    Timer {
        id: blink
        interval: Qt.styleHints.cursorFlashTime / 2
        repeat: true
        onTriggered: {
            if (++caret.turns * interval < caret.blinksFor) {
                caret.lit = !caret.lit;
            } else {
                caret.lit = true;
                caret.rested = true;
                if (caret.blinksItself)
                    caret.field.cursorVisible = false;
                stop();
            }
        }
    }

    Connections {
        target: caret.field

        function onActiveFocusChanged() {
            caret.used();
        }

        function onCursorPositionChanged() {
            caret.used();
        }

        function onTextChanged() {
            caret.used();
        }
    }
}
