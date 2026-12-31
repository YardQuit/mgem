pragma Singleton
// SPDX-License-Identifier: GPL-3.0-or-later
import QtCore
import QtQuick

/*! Where pictures of the screen are kept. */
QtObject {
    /*! The path of the folder: Screenshots in the one that the person has for pictures. It need not be there. */
    readonly property string path: decodeURIComponent(
        StandardPaths.writableLocation(StandardPaths.PicturesLocation).toString())
        .replace(/^file:\/\//, "") + "/Screenshots"
}
