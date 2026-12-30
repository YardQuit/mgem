// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtCore
import QtQuick
import Mgem.Files
import Mgem.Region
import Mgem.Toolkit
import "NoticeRules.js" as Rules

/*! How a notice, as NoticeRules.notice returns it, is shown wherever it is. */
QtObject {
    /*! The folder of the pictures, which mgem-keep-notices makes. */
    readonly property string folder: Listing.pathOf(
        StandardPaths.writableLocation(StandardPaths.GenericCacheLocation).toString()) + "/mgem/notices"

    /*! Returns the name of the app with an id by its .desktop file, or an empty text. AppNames sets it. */
    property var appName: id => ""

    /*!
        Returns the name of the program. An app in a sandbox has that of its .desktop file, whatever it calls itself.
        Any other says itself what it is called, or gives an id with such a file, as the portal does for an app.
    */
    function nameOf(notice: var): string {
        const id = Rules.programOf(notice);
        return id === "" ? qsTr("Unknown program") : Rules.cut(Listing.shown(appName(id) || id), 40);
    }

    /*! Returns the name of our own drawing for it, which stands in for a picture that cannot be read too. */
    function drawingOf(notice: var): string {
        return Drawings.has(notice.icon) ? notice.icon : "mgem-notices";
    }

    /*! Returns the address of its picture, or an empty text where our own drawing is to be shown. */
    function pictureOf(notice: var): string {
        return notice.picture === "" || notice.themed && Drawings.has(notice.icon) ? ""
            : Listing.uriOf(folder + "/" + notice.picture);
    }

    /*! Returns the name of a day that is so many days \a ago. */
    function dayOf(date: date, ago: int): string {
        return ago === 0 ? qsTr("Today") : ago === 1 ? qsTr("Yesterday") : Format.day(date, "dddd d MMMM");
    }
}
