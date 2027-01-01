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

    readonly property string documents: uri(StandardPaths.DocumentsLocation)
    readonly property string downloads: uri(StandardPaths.DownloadLocation)

    /*! Those that a person often keeps files in, by name. */
    readonly property var folders: [{ name: qsTr("Documents"), uri: documents },
        { name: qsTr("Downloads"), uri: downloads }, { name: qsTr("Pictures"), uri: pictures }]

    /*! Their icons, by URI. */
    readonly property var icons: ({
        [home]: "user-home",
        [documents]: "folder-documents",
        [downloads]: "folder-download",
        [uri(StandardPaths.MusicLocation)]: "folder-music",
        [pictures]: "folder-pictures",
        [uri(StandardPaths.MoviesLocation)]: "folder-videos"
    })

    function uri(location: int): string {
        return Listing.uriOf(decodeURIComponent(StandardPaths.writableLocation(location).toString()).replace(/^file:\/\//, ""));
    }
}
