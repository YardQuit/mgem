// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io
import "ReleaseRules.js" as Rules

/*! Which MGEM this is, as the package says. Run from the source tree there is no such file. */
QtObject {
    id: release

    /*! The version and the build, as ReleaseRules.read returns them. */
    readonly property var facts: Rules.read(file.text())
    /*! The version, or "from source". */
    readonly property string version: facts.version || qsTr("from source")
    /*! The build on one line, or "". */
    readonly property string build: Rules.build(facts)
    /*! Both on one line. */
    readonly property string line: build ? qsTr("%1, build %2").arg(version).arg(build) : version

    // The package puts it beside the folder with the QML.
    readonly property FileView file: FileView {
        path: Qt.resolvedUrl("../../../release")
        blockLoading: true
        printErrors: false
    }
}
