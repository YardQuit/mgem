// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.Notices
import Mgem.System
import "BluetoothMenuRules.js" as Rules

/*!
    Bluetooth for the menu bar: its sign, and for the menu what there is and what can be done. It only hears what BlueZ
    tells, and never looks for devices. A connection asked for here that fails is told in a notice.
*/
Scope {
    id: status

    /*! Whether the bar has Bluetooth at all. */
    property bool wanted: true
    /*! Whether the computer is on its way to sleep: what was being connected then is not told of. */
    property bool sleeping: false

    /*! Whether there is an adapter. */
    readonly property bool present: pairs?.present ?? false
    /*! The sign in the bar, as BluetoothMenuRules.sign returns it, and empty when there is none. */
    readonly property string sign: present ? Rules.sign(pairs.on, pairs.list) : ""
    /*! What BluetoothMenuRules.lines needs to know, but for what the menu holds itself, with all devices as `list`. */
    readonly property var facts: present ? ({ on: pairs.on, blocked: pairs.blocked, list: pairs.list }) : null

    readonly property var pairs: made.item

    // Whether BlueZ is on the bus.
    property bool there: false
    // The names of what was asked to connect from here, by their keys, until it is connected or has failed.
    property var asked: ({})

    onSleepingChanged: if (sleeping) asked = ({})
    onThereChanged: if (!there) asked = ({})

    function forget(key: string) {
        const rest = Object.assign({}, asked);
        delete rest[key];
        asked = rest;
    }

    /*! Does what a line of the menu says in its \c does. */
    function act(does: var) {
        if (does.what === "connect") {
            asked = Object.assign({}, asked, { [does.key]: does.name });
            pairs.connect(does.key);
            follow();
        } else if (does.what === "disconnect") {
            forget(does.key);
            pairs.disconnect(does.key);
        } else if (does.what === "radio") {
            if (!does.on)
                asked = ({});
            pairs.setOn(does.on);
        } else if (does.what === "window") {
            Quickshell.execDetached(["mgem-bluetooth"]);
        }
    }

    // Quickshell tells of no failure: what is no longer being connected and is not connected has failed, unless the
    // device is gone or Bluetooth off.
    function follow() {
        const rest = Object.assign({}, asked);
        for (const key of Object.keys(rest)) {
            const device = pairs?.list.find(one => one.key === key);
            if (device?.changing)
                continue;
            if (device && !device.connected && pairs.on)
                Quickshell.execDetached(NoticeRules.sending(qsTr("Bluetooth"),
                    qsTr("%1: It could not be connected.").arg(rest[key]), "preferences-system-bluetooth"));
            delete rest[key];
        }
        asked = rest;
    }

    // Quickshell looks for BlueZ once, when it is first asked, and does not tell that it has stopped. gdbus tells of
    // both; of an object that there is not, it tells nothing else.
    Kept {
        wanted: status.wanted
        command: Listing.tied(["gdbus", "monitor", "--system", "--dest", "org.bluez",
            "--object-path", "/org/mgem/none"])
        stdinEnabled: true
        onRunningChanged: if (!running) status.there = false
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("The name org.bluez is owned by"))
                    status.there = true;
                else if (line.startsWith("The name org.bluez does not have an owner"))
                    status.there = false;
            }
        }
    }

    LazyLoader {
        id: made
        active: status.wanted && status.there
        Pairs {
            onListChanged: status.follow()
        }
    }
}
