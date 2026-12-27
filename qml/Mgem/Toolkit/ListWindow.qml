// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! A window with a ListPanel in it, for the programs that look after the computer. */
FrameWindow {
    id: win

    /*! The panel, to be filled. */
    readonly property alias panel: inside

    /*! The window is done with. */
    signal finished

    form: Frame.Accessory
    resizable: true
    implicitWidth: Theme.fontSize * 36
    implicitHeight: Theme.fontSize * 38
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    onCloseRequested: finished()
    onClosed: finished()

    Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: win.finished() }

    ListPanel {
        id: inside
        anchors.fill: parent
        pixels: win.pixels
    }
}
