// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell

/*! Gives NoticeLook the names of the apps that are installed. */
QtObject {
    Component.onCompleted: {
        // The .desktop files are read after the start.
        NoticeLook.appName = id => DesktopEntries.applications.values.length > 0 && DesktopEntries.byId(id)?.name || "";
    }
}
