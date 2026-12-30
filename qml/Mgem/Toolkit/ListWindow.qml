// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! A window with a ListPanel in it, for the programs that look after the computer. */
FrameWindow {
    id: win

    /*! The panel, to be filled. */
    readonly property alias panel: inside

    /*! The window is done with. */
    signal finished

    /*! Goes back a step, for Escape. Returns whether there was one; if not, the window is done with. */
    function back(): bool {
        return inside.endSearch();
    }

    form: Frame.Accessory
    resizable: true
    implicitWidth: Theme.fontSize * 36
    implicitHeight: Theme.fontSize * 38
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    flickable: inside
    onCloseRequested: finished()
    onClosed: finished()

    Shortcut { sequences: [StandardKey.Close]; onActivated: win.finished() }
    Shortcut { sequences: [StandardKey.Cancel]; onActivated: if (!win.back()) win.finished() }
    Shortcut { sequences: [StandardKey.Find]; onActivated: inside.find() }

    ListPanel {
        id: inside
        anchors.fill: parent
        pixels: win.pixels
    }
}
