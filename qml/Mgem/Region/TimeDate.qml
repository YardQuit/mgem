// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.System
import Mgem.Toolkit
import "Zones.js" as Zones

/*!
    The time zone of the computer and where its time comes from, through systemd. A change is made at
    once, for everyone who uses the computer, and may need a password.
*/
Scope {
    id: time

    /*! Whether these are wanted. Nothing is asked before. */
    property bool whole: false

    /*! The zone, such as "Europe/Stockholm", or empty as long as it is not known. */
    property string zone
    /*! What the zone is called, such as "Stockholm, Sweden". */
    readonly property string zoneName: Search.nameOf(zone, zones)
    /*! The zones to choose from, in the form that PickList has them. */
    readonly property var zones: begun ? Zones.known(zoneFile.text(), countryFile.text()) : []
    /*! Whether the time comes from the network. */
    property bool automatic: false
    /*! Whether the computer has a service that can fetch it. */
    property bool canAutomatic: false
    /*! Why something was not done, or empty. */
    property string trouble
    readonly property bool busy: line.item?.busy ?? false

    // The helper stays from then on, so that polkit remembers the password for a while.
    property bool begun: false
    onWholeChanged: {
        if (!whole)
            return;
        begun = true;
        look();
    }

    function setZone(zone: string) {
        ask("SetTimezone", "sb", [zone, true]);
    }

    /*! Has the time come from the network, or no longer. */
    function setAutomatic(on: bool) {
        ask("SetNTP", "bb", [on, true]);
    }

    /*! Sets the clock of the computer, in milliseconds since 1970. It must not come from the network. */
    function setTime(moment: real) {
        ask("SetTime", "xbb", [moment * 1000, false, true]);
    }

    readonly property string name: "org.freedesktop.timedate1"
    readonly property string path: "/org/freedesktop/timedate1"

    function look() {
        line.item.call(name, path, "org.freedesktop.DBus.Properties", "GetAll", "s", [name], (result, error) => {
            if (error) {
                trouble = line.item.reason(error);
                return;
            }
            // It has two names, and the list one.
            zone = result[0].Timezone === "UTC" ? "Etc/UTC" : result[0].Timezone;
            automatic = result[0].NTP;
            canAutomatic = result[0].CanNTP;
        });
    }

    function ask(method: string, signature: string, given: var) {
        if (!begun || busy)
            return;
        trouble = "";
        line.item.call(name, path, name, method, signature, given, (result, error) => {
            if (error)
                trouble = line.item.reason(error);
            look();
            settled.restart();
        });
    }

    // The service that fetches the time takes a moment to start or stop.
    Timer { id: settled; interval: 1500; onTriggered: time.look() }

    LazyLoader {
        id: line
        active: time.begun
        Bus {}
    }

    component Table: FileView { blockAllReads: true; preload: false }
    Table { id: zoneFile; path: "/usr/share/zoneinfo/zone.tab" }
    Table { id: countryFile; path: "/usr/share/zoneinfo/iso3166.tab" }
}
