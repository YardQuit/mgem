// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Wayland

/*!
    One screen as it was at one moment, over all windows. Until it is \l shown nothing of it is seen, and nothing here
    takes the mouse or the keyboard.
*/
PanelWindow {
    id: win

    /*! Whether the pointer is in the picture. */
    property bool pointer: false
    /*! Whether the picture is seen, and what lies over it can be used. */
    property bool shown: false
    /*! Whether this one has the keyboard. */
    property bool used: false
    /*! What lies over the picture, as large as the screen. It is given this as \c frozen. */
    property Component over

    /*! Whether the picture may be taken. It is of what is drawn after that. */
    property bool open: true

    /*! Whether what is \l shown has been drawn, over all that is under it. */
    property bool drawn: false

    /*! Whether there is a picture. */
    readonly property alias ready: view.hasContent
    /*! The size of the picture in pixels, as Parts.js takes it. */
    readonly property var size: [view.sourceSize.width, view.sourceSize.height]
    /*! What shows the picture, to be enlarged. */
    readonly property alias picture: view

    /*!
        Writes all pixels of the picture to a file at \a path, as a PPM, and calls \a done with whether that went well.
    */
    function save(path: string, done: var) {
        // What is asked for in units comes in the pixels of the screen, which has a whole number of units.
        const units = Qt.size(Math.round(size[0] / devicePixelRatio), Math.round(size[1] / devicePixelRatio));
        if (!view.grabToImage(result => done(result.saveToFile(path)), units))
            done(false);
    }

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: shown ? null : nowhere
    WlrLayershell.namespace: "mgem-capture"
    WlrLayershell.layer: WlrLayer.Overlay
    // Menus that are open close when another window takes the keyboard, so they are in the picture first.
    WlrLayershell.keyboardFocus: shown && used ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Region { id: nowhere }

    // It is not drawn before it is shown, but by what saves it.
    Item {
        anchors.fill: parent
        opacity: win.shown ? 1 : 0

        ScreencopyView {
            id: view
            anchors.fill: parent
            // Hyprland draws the whole screen anew for the first picture that is asked for, and gives that.
            captureSource: win.open ? win.screen : null
            paintCursor: win.pointer
        }

        Connections {
            target: view.Window.window
            enabled: win.shown && !win.drawn
            function onFrameSwapped() { win.drawn = true; }
        }

        Loader {
            anchors.fill: parent
            focus: true
            active: win.shown
            sourceComponent: win.over
            property FrozenScreen frozen: win
        }
    }
}
