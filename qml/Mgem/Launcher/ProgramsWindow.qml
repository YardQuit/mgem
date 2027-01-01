// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Menus
import Mgem.Settings
import Mgem.Toolkit

/*!
    A window with the installed programs as icons. One that is opened is started. A list beside them shows those of a
    category or of a collection alone, and has the collections. Typing searches all of them, as ProgramRules.ranked
    does.
*/
FrameWindow {
    id: win

    /*! The programs, as ProgramList has them. */
    property alias programs: pane.programs
    /*! The settings: their \c values, and \c save, as Settings has them. */
    required property var settings
    /*! Whether one click opens, as in FileGrid. */
    property alias oneClick: pane.oneClick

    /*! The program with this id is to be started. */
    signal started(id: string)
    /*! The window is done with. */
    signal finished

    /*! What the window adds to the menu bar. */
    readonly property var menus: [viewMenu]

    title: qsTr("Programs")
    info: pane.info
    implicitWidth: Math.min(room.width, Theme.fontSize * 66)
    implicitHeight: Math.min(room.height, Theme.fontSize * 44)
    flickable: pane.flickable
    onCloseRequested: finished()
    onClosed: finished()

    ProgramsPane {
        id: pane
        anchors.fill: parent
        settings: win.settings
        pixels: win.pixels
        onStarted: id => win.started(id)
        onFinished: win.finished()
        onProgramsMenuWanted: (programs, item, x, y) => menu.openPrograms(programs, item, x, y)
        onCollectionMenuWanted: (name, item, x, y) => menu.openCollection(name, item, x, y)
        onManyWanted: programs => {
            starting.programs = programs;
            starting.visible = true;
        }
        onNameWanted: (before, suggestion, ids) => {
            naming.renaming = before;
            naming.ids = ids;
            naming.ask(suggestion);
        }
        onDeletionWanted: name => {
            deleting.name = name;
            deleting.visible = true;
        }
    }

    AppMenu {
        id: viewMenu
        title: qsTr("View")
        role: "view"

        MenuItem { text: qsTr("Find..."); keys: "^F"; onTriggered: pane.find() }
        MenuItem { text: qsTr("Show list"); keys: "F9"; checked: pane.listed; onTriggered: pane.toggle() }
    }

    ProgramMenu {
        id: menu
        values: pane.values
        groups: pane.groups
        shown: pane.collection
        onStartWanted: programs => pane.start(programs)
        onKeepWanted: (name, ids, inside) => pane.keep(name, ids, inside)
        onCategoryWanted: (programs, category) => pane.categorize(programs, category)
        onNewWanted: ids => pane.askNew(ids)
        onRenameWanted: name => pane.nameWanted(name, name, [])
        onDeleteWanted: name => pane.deletionWanted(name)
        onShiftWanted: (name, by) => pane.shift(name, by)
    }

    NameQuestion {
        id: naming
        parentWindow: win
        // The collection that gets another name, or empty for a new one, and what a new one has.
        property string renaming
        property var ids: []
        title: renaming ? qsTr("Rename") : qsTr("New collection")
        words: renaming ? qsTr("Another name for \"%1\":").arg(Listing.shown(renaming)) : qsTr("A name for the collection:")
        answer: renaming ? qsTr("Rename") : qsTr("Make")
        refuses: name => ProgramGroups.refusal(pane.values, name, renaming)
        onNamed: name => {
            if (!pane.named(renaming, name, ids))
                again(name, pane.note);
        }
    }

    Question {
        id: deleting
        parentWindow: win
        property string name
        title: qsTr("Delete")
        text: qsTr("Delete the collection \"%1\"? Its programs stay installed.").arg(Listing.shown(name))
        answer: qsTr("Delete")
        onAnswered: pane.remove(name)
    }

    Question {
        id: starting
        parentWindow: win
        property var programs: []
        title: qsTr("Start")
        text: qsTr("Start %1 programs?").arg(programs.length)
        answer: qsTr("Start")
        onAnswered: pane.startAll(programs)
    }
}
