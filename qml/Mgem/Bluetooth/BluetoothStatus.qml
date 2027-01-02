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
    // Whether Quickshell has been asked for its devices. It keeps those of a BlueZ that has stopped.
    property bool met: false
    // The paths that BlueZ has since it came back, by their names, or null while Quickshell's are right.
    property var real: null
    // What was asked to connect from here, by its key: its name, and from when on it is told of as failed, or 0 while
    // it may still come.
    property var asked: ({})

    onSleepingChanged: if (sleeping) asked = ({})
    onThereChanged: {
        if (!there)
            return;
        if (met)
            real = ({});
        met = true;
    }

    function forget(key: string) {
        const rest = Object.assign({}, asked);
        delete rest[key];
        asked = rest;
    }

    /*! Does what a line of the menu says in its \c does. */
    function act(does: var) {
        if (does.what === "connect") {
            asked = Object.assign({}, asked, { [does.key]: { name: does.name, due: 0 } });
            pairs.connect(does.key);
            follow();
        } else if (does.what === "disconnect") {
            forget(does.key);
            pairs.disconnect(does.key);
        } else if (does.what === "radio") {
            pairs.setOn(does.on);
        } else if (does.what === "window") {
            Quickshell.execDetached(["mgem-bluetooth"]);
        }
    }

    function tell(text: string) {
        Quickshell.execDetached(NoticeRules.sending(qsTr("Bluetooth"), text, "preferences-system-bluetooth"));
    }

    // Quickshell tells of no failure: what is no longer being connected and is not connected has failed, unless the
    // device is gone or Bluetooth off. BlueZ also says no to one that is connecting by itself, so it is looked at again
    // a little later.
    function follow() {
        const rest = {};
        for (const [key, one] of Object.entries(asked)) {
            const device = pairs?.list.find(other => other.key === key);
            if (device?.changing) {
                rest[key] = { name: one.name, due: 0 };
            } else if (device && !device.connected && pairs.on) {
                const due = one.due || Date.now() + 2000;
                if (Date.now() < due)
                    rest[key] = { name: one.name, due: due };
                else
                    tell(qsTr("%1: It could not be connected.").arg(one.name));
            }
        }
        asked = rest;
    }

    Timer {
        interval: 500
        repeat: true
        running: Object.values(status.asked).some(one => one.due > 0)
        onTriggered: status.follow()
    }

    // Quickshell looks for BlueZ once, when it is first asked, and does not tell that it has stopped. The bus tells of
    // both. gdbus is not asked to follow BlueZ's name: that would start it, and it is not for the bar to do that.
    Kept {
        wanted: status.wanted
        command: Listing.tied(["gdbus", "monitor", "--system", "--dest", "org.freedesktop.DBus",
            "--object-path", "/org/freedesktop/DBus"])
        stdinEnabled: true
        onRunningChanged: if (!running) status.there = false
        stdout: SplitParser {
            onRead: line => {
                const owner = /NameOwnerChanged \('org\.bluez', '[^']*', '([^']*)'\)/.exec(line);
                if (owner)
                    status.there = owner[1] !== "";
                // It listens from now on, so what is asked now cannot be missed.
                else if (line.startsWith("The name org.freedesktop.DBus is owned by"))
                    first.running = true;
            }
        }
    }

    Process {
        id: first
        command: ["busctl", "--system", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus",
            "org.freedesktop.DBus", "NameHasOwner", "s", "org.bluez"]
        stdout: StdioCollector { onStreamFinished: status.there = text.trim() === "b true" }
    }

    // After BlueZ has come back: what it has now, and what it gets later. Started only while it is there.
    Kept {
        wanted: status.wanted && status.there && status.real !== null
        command: Listing.tied(["gdbus", "monitor", "--system", "--dest", "org.bluez", "--object-path", "/"])
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                const added = /InterfacesAdded \(objectpath '([^']*)'/.exec(line);
                if (added)
                    status.real = Object.assign({}, status.real, { [added[1]]: true });
                else if (line.startsWith("The name org.bluez is owned by"))
                    objects.running = true;
            }
        }
    }

    Process {
        id: objects
        command: ["busctl", "--system", "--json=short", "call", "org.bluez", "/",
            "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = NoticeRules.objectIn(text)?.data?.[0] ?? {};
                status.real = Object.assign({}, status.real,
                    Object.fromEntries(Object.keys(found).map(path => [path, true])));
            }
        }
    }

    LazyLoader {
        id: made
        active: status.wanted && status.there
        Pairs {
            pairedOnly: true
            only: status.real
            onListChanged: status.follow()
            onRefused: sentence => status.tell(sentence)
        }
    }
}
