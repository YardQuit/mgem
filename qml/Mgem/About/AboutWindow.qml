// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.System
import Mgem.Toolkit

/*! The About window of a program. Return, Escape and the close box close it. */
FrameWindow {
    id: win

    /*! The name of the command, such as "mgem-files", or empty for MGEM itself. */
    property string program

    visible: false
    form: Frame.Accessory
    title: qsTr("About %1").arg(sheet.program.name)
    implicitWidth: sheet.implicitWidth
    // With the title above it.
    implicitHeight: pixels.snap(sheet.implicitHeight + Theme.fontSize + 14)
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: minimumSize
    onCloseRequested: visible = false
    // Closed from outside, such as by a key of the desktop.
    onClosed: visible = false
    onVisibleChanged: {
        if (visible) {
            sheet.reset();
            sheet.forceActiveFocus();
            system.running = true;
        }
    }

    Shortcut { sequences: [StandardKey.Cancel]; onActivated: win.visible = false }

    SystemFacts { id: system; running: false }
    Release { id: release }

    AboutSheet {
        id: sheet
        width: parent.width
        focus: true
        program: Catalogue.programs[win.program]
        version: release.version
        build: release.build
        facts: system.facts
        pixels: win.pixels
        onCopyAsked: text => Quickshell.execDetached(["wl-copy", "--", text])
        onFinished: win.visible = false
    }
}
