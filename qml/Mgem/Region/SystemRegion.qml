// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Settings
import Mgem.System
import "Regions.js" as Regions

/*!
    The region of the whole computer, through systemd's localed: how dates, numbers, money, measures and
    paper are, for the login screen, new accounts and those who have chosen none. A change may need a
    password and holds from the next start.
*/
Daemon {
    id: computer

    /*!
        The region, such as "sv_SE", or empty for none. Until localed has told it, it is the one that
        this session began with.
    */
    property string region: Regions.keyOf(Quickshell.env("MGEM_SYSTEM_REGION") || Quickshell.env("LC_TIME")
        || Quickshell.env("LANG") || "")
    /*! Whether localed has told it. */
    property bool known: false

    name: "org.freedesktop.locale1"
    path: "/org/freedesktop/locale1"

    onTold: properties => {
        region = Regions.of(properties.Locale);
        known = true;
    }

    /*! Sets the region of the computer, or none for "". Its language and all else stay. */
    function set(region: string) {
        // localed replaces all, so it is given what stands there now.
        ask("SetLocale", "asb", properties => [Regions.replaced(properties.Locale, region), true]);
    }

    // Where localed keeps it, so that a change made elsewhere is seen. The tests have another file.
    WatchedFile {
        place: computer.begun ? Quickshell.env("MGEM_LOCALE_FILE") || "/etc/locale.conf" : ""
        onChanged: computer.look()
    }
}
