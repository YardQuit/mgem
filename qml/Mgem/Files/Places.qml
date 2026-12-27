// SPDX-License-Identifier: GPL-3.0-or-later
import QtCore
import QtQuick
import "Listing.js" as Listing

/*! The folders with a purpose, as URIs. */
QtObject {
    readonly property string system: "file:///"
    readonly property string trash: "trash:///"
    readonly property string home: uri(StandardPaths.HomeLocation)
    readonly property string desktop: uri(StandardPaths.DesktopLocation)
    readonly property string pictures: uri(StandardPaths.PicturesLocation)

    /*! Their icons, by URI. */
    readonly property var icons: ({
        [home]: "user-home",
        [uri(StandardPaths.DocumentsLocation)]: "folder-documents",
        [uri(StandardPaths.DownloadLocation)]: "folder-download",
        [uri(StandardPaths.MusicLocation)]: "folder-music",
        [pictures]: "folder-pictures",
        [uri(StandardPaths.MoviesLocation)]: "folder-videos"
    })

    function uri(location: int): string {
        return Listing.uriOf(decodeURIComponent(StandardPaths.writableLocation(location).toString()).replace(/^file:\/\//, ""));
    }
}
