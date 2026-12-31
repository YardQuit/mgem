// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "../Toolkit/Places.js" as Places

/*!
    What is in the window where usual settings are put back: the parts to choose from. After sessions that failed it
    first says what happened. It says what was asked for; UsualWindow does it.
*/
Item {
    id: panel

    /*! What "mgem reset --list --json" says, or null until it is known. */
    property var known: null
    /*! Whether this session has the usual settings because two before it failed. */
    property bool failed: false
    /*! Whether something is being done. */
    property bool busy: false
    /*! What came of the last wish, or empty. */
    property string note
    /*! Whether that is the reason why it could not be done. */
    property bool trouble: false
    property PixelGrid pixels: PixelGrid {}

    /*! The names of the parts that are chosen. */
    property var chosen: []
    /*! Whether it still says what happened. */
    property bool telling: failed

    /*! These parts, by name, are to have their usual settings. */
    signal asked(parts: var)
    /*! The last reset or undo is to be taken back. */
    signal undoAsked
    /*! What is known of the fault is to be shown. */
    signal faultAsked
    /*! The window is done with. */
    signal finished

    readonly property var parts: [
        { name: "look", title: qsTr("Look"), says: qsTr("Theme, colours, fonts, wallpaper, prompt") },
        { name: "windows", title: qsTr("Windows"), says: qsTr("Gaps, title bars, frames, windows in Strip") },
        { name: "depth", title: qsTr("Depth"), says: qsTr("Shadows, dimming, black gap") },
        { name: "shortcuts", title: qsTr("Shortcuts"), says: qsTr("The keys of the desktop, and your own") },
        { name: "screens", title: qsTr("Screens"), says: qsTr("Resolution, scale, place, which are on") },
        { name: "bar", title: qsTr("Menu bar"), says: qsTr("What it shows, and its font") },
        { name: "keyboard", title: qsTr("Keyboard"), says: qsTr("Layouts and keys, mouse and touchpad") },
        { name: "all", title: qsTr("All"), says: qsTr("These, all other settings, and your hyprland.lua") }
    ]

    function toggle(name: string) {
        note = "";
        if (name === "all" || chosen.includes("all"))
            chosen = chosen.includes("all") ? [] : ["all"];
        else
            chosen = chosen.includes(name) ? chosen.filter(one => one !== name) : chosen.concat(name);
    }

    function titlesOf(names: var): string {
        return names.map(name => parts.find(part => part.name === name)?.title ?? name).join(", ");
    }

    readonly property real edge: 18

    /*! What is scrolled where there is not room for all. */
    readonly property Flickable view: scroll

    implicitWidth: pixels.snap(Theme.fontSize * 46)
    implicitHeight: pixels.snap(body.height + foot.height + 2 * edge + 24)

    // What Tab goes to comes into view. A click is on something that is in view, and nothing is to move under it.
    readonly property Item focused: Window.activeFocusItem
    onFocusedChanged: Qt.callLater(follow)
    function follow() {
        if (Places.within(focused, body) && !press.active)
            scroll.contentY = Places.shownAt(focused, scroll, 6);
    }
    PointHandler { id: press }

    // On a small screen, or one with a scale that is too large, the buttons at the foot stay in sight.
    Flickable {
        id: scroll
        objectName: "scroll"
        x: panel.edge
        y: panel.edge
        width: panel.width - 2 * panel.edge
        height: Math.min(body.height, foot.y - y - 12)
        contentHeight: body.height
        clip: bar.most > 0
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: body
            width: scroll.width
            spacing: 10

            Label {
                objectName: "says"
                width: parent.width
                wrapMode: Text.Wrap
                text: panel.telling
                    ? qsTr("MGEM ended by a fault twice, soon after it had started. This time it has its usual settings, and "
                        + "neither applets nor your own hyprland.lua.\n\nYour own settings are as you left them, and are "
                        + "tried again at the next login. What you change until then is not kept.")
                    : qsTr("Choose what is to have its usual settings again. What you have now is moved away, not deleted, "
                        + "and can be put back. Your documents, networks, keys and users are not touched.")
            }

            Repeater {
                model: panel.telling ? [] : panel.parts

                Item {
                    id: line
                    required property var modelData
                    readonly property var found: panel.known?.parts.find(part => part.name === modelData.name)
                    readonly property string state: !panel.known ? "" : found?.problem ? found.problem : found?.own ? "" : qsTr("as usual")
                    width: body.width
                    height: Math.max(name.height, says.height)

                    Button {
                        id: name
                        objectName: "part-" + line.modelData.name
                        width: panel.pixels.snap(Theme.fontSize * 9)
                        text: line.modelData.title
                        checked: panel.chosen.includes(line.modelData.name) || panel.chosen.includes("all")
                        enabled: !panel.busy && (line.found?.own ?? false) && !line.found.problem
                        pixels: panel.pixels
                        onClicked: panel.toggle(line.modelData.name)
                    }
                    Label {
                        id: says
                        anchors.verticalCenter: name.verticalCenter
                        x: name.width + 14
                        width: parent.width - x
                        wrapMode: Text.Wrap
                        color: name.enabled ? Theme.ink : Theme.dim
                        text: line.modelData.says + (line.state !== "" ? ` (${line.state})` : "")
                    }
                }
            }

            Label {
                objectName: "note"
                width: parent.width
                visible: !panel.telling && text !== ""
                wrapMode: Text.Wrap
                color: panel.trouble ? Theme.error : Theme.ink
                text: panel.note || (panel.known?.undo ? (panel.known.undo.cut
                        ? qsTr("On %1 this was cut off: %2.") : panel.known.undo.doing === "undo"
                        ? qsTr("On %1 this was taken back: %2.") : qsTr("On %1 the usual settings were put back for: %2."))
                    .arg(panel.known.undo.when).arg(panel.titlesOf(panel.known.undo.parts)) : "")
            }
        }
    }

    ScrollBar {
        id: bar
        x: panel.pixels.snap(panel.width - width)
        y: scroll.y
        height: scroll.height
        visible: most > 0
        flickable: scroll
        pixels: panel.pixels
    }

    Item {
        id: foot
        x: panel.edge
        y: panel.pixels.snap(panel.height - height - panel.edge)
        width: panel.width - 2 * panel.edge
        height: put.height

        Button {
            objectName: panel.telling ? "fault" : "undo"
            visible: panel.telling || (panel.known?.undo ?? null) !== null
            enabled: !panel.busy
            text: panel.telling ? qsTr("What went wrong") : panel.known?.undo?.cut ? qsTr("Put that right") : qsTr("Take that back")
            pixels: panel.pixels
            onClicked: panel.telling ? panel.faultAsked() : panel.undoAsked()
        }
        Button {
            objectName: "close"
            x: panel.pixels.snap(put.x - width - 14)
            text: panel.telling ? qsTr("Keep mine") : qsTr("Close")
            pixels: panel.pixels
            onClicked: panel.finished()
        }
        Button {
            id: put
            objectName: "put"
            x: panel.pixels.snap(parent.width - width - 3)
            text: panel.telling ? qsTr("Usual settings...") : qsTr("Put back")
            primary: true
            enabled: panel.telling || !panel.busy && panel.chosen.length > 0
            pixels: panel.pixels
            onClicked: {
                if (panel.telling)
                    panel.telling = false;
                else
                    panel.asked(panel.chosen);
            }
        }
    }
}
