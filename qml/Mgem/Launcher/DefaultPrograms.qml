// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import "DefaultRules.js" as DefaultRules

/*! The usual programs for the web, mail, music and the like, and changing them. */
Scope {
    id: root

    /*! Whether they are read, again each time this becomes true. */
    property bool whole: false
    /*! The installed programs. */
    required property ProgramList installed
    /*! What there is to choose, as DefaultRules.found returns it, or null until it is read. */
    readonly property var found: kinds.known && installed.loaded ? DefaultRules.found(installed.items, kinds.known) : null
    readonly property bool busy: kinds.busy
    /*! Why the last choice does not count, or empty. */
    property string trouble

    /*! Makes a program, by its id, the usual one for a \a purpose, for all of it that the program opens. */
    function set(purpose: string, program: string) {
        if (busy)
            return;
        trouble = "";
        kinds.keep(program, DefaultRules.typesFor(purpose, program, installed.items, kinds.known));
    }

    function read() {
        if (whole)
            kinds.read(DefaultRules.allTypes());
    }

    onWholeChanged: read()

    Connections {
        target: root.installed
        function onItemsChanged() {
            root.read();
        }
    }
    Kinds { id: kinds; onRefused: reason => root.trouble = reason }
}
