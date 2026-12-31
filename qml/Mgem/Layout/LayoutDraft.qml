// SPDX-License-Identifier: GPL-3.0-or-later
import QtQml
import Mgem.Settings

/*! A saved layout and the changes to it that are not saved yet. */
QtObject {
    id: draft

    /*! The layout as the settings have it, or null when they have none. */
    property var stored: null
    /*! The layout with the changes. */
    readonly property var layout: next ?? stored
    /*! Whether there are changes. */
    readonly property bool changed: next !== null
    /*! What another program has done to the saved layout since the first change, as a sentence, or an empty text. */
    readonly property string elsewhere: !changed ? "" : stored === null
        ? qsTr("This layout was deleted elsewhere. Save puts it back, \"Undo changes\" lets it go.")
        : StripLayouts.alike(stored, before) ? ""
        : qsTr("This layout was changed elsewhere. Save puts yours in its place, \"Undo changes\" shows the other.")

    property var next: null
    // The saved layout that the changes began with.
    property var before: null

    // Another program can have saved the same.
    onStoredChanged: if (changed && stored !== null) change(next)

    /*! Changes the layout to another one. That is no change when it is as the saved one. */
    function change(layout: var) {
        if (stored !== null && StripLayouts.alike(layout, stored)) {
            drop();
            return;
        }
        before = before ?? stored;
        next = layout;
    }

    /*! Goes back to the saved layout. */
    function drop() {
        next = null;
        before = null;
    }
}
