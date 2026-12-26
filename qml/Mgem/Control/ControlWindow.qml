// SPDX-License-Identifier: GPL-3.0-or-later
import QtCore
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit

/*!
    The Control Panel. A change is saved at once, so that the whole desktop shows
    it. Save keeps it; Cancel and the close box put back what was there before.
*/
FrameWindow {
    id: win

    required property Settings settings

    /*! The window is done with. */
    signal finished

    /*! The settings file as it was when the window opened. */
    property string before: ""
    /*! What was asked for and is not saved yet. */
    property var waiting: ({})
    /*! Why the last change could not be saved, or empty. */
    property string problem: ""
    property bool choosingFont: false

    function change(changes: var) {
        waiting = Object.assign({}, waiting, changes);
        if (!pace.running)
            pace.start();
    }

    function write() {
        pace.stop();
        if (Object.keys(waiting).length === 0)
            return;
        problem = settings.save(waiting);
        waiting = {};
    }

    function finish(keep: bool) {
        if (keep) {
            write();
            // A file with a mistake in it takes nothing; the panel says so.
            if (problem !== "")
                return;
        } else {
            pace.stop();
            settings.restore(before);
        }
        before = settings.snapshot();
        finished();
    }

    function back() {
        if (choosingFont)
            choosingFont = false;
        else
            finish(false);
    }

    title: choosingFont ? qsTr("Control Panel/Font/") : qsTr("Control Panel")
    form: Frame.Accessory
    flickable: choosingFont ? fonts : page
    implicitWidth: Theme.fontSize * 46
    implicitHeight: panel.implicitHeight + Theme.fontSize + 16
    minimumSize: Qt.size(360, 240)
    onCloseRequested: back()
    onClosed: finish(false)
    onChoosingFontChanged: if (choosingFont) fonts.showCurrent()

    Component.onCompleted: before = settings.snapshot()

    // A slider asks for more changes than need saving.
    Timer { id: pace; interval: 80; onTriggered: win.write() }

    Shortcut { sequences: [StandardKey.Cancel]; onActivated: win.back() }

    Flickable {
        id: page
        anchors.fill: parent
        visible: !win.choosingFont
        contentWidth: width
        contentHeight: panel.implicitHeight
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Panel {
            id: panel
            width: page.width
            height: implicitHeight
            values: Object.assign({}, win.settings.values, win.waiting)
            colours: win.settings.colours
            themes: list.items
            facts: system.facts
            notice: win.problem
            pixels: win.pixels
            onChanged: changes => win.change(changes)
            onFontRequested: win.choosingFont = true
            onPicturesRequested: Quickshell.execDetached(["sh", "-c", '[ -d "$1" ] || set --; exec mgem-files "$@"',
                "sh", Listing.pathOf(StandardPaths.writableLocation(StandardPaths.PicturesLocation).toString())])
            onSaved: win.finish(true)
            onCancelled: win.finish(false)
        }
    }

    FontList {
        id: fonts
        anchors.fill: parent
        visible: win.choosingFont
        clip: true
        font: panel.values.font
        pixels: win.pixels
        onChosen: name => win.change({ font: name })
    }

    SystemFacts { id: system }

    ThemeList { id: list; dark: panel.values.dark }
}
