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
    // What was asked to connect from here, by its key: its name, and from when on, by the clock below, it is told of as
    // failed, or 0 while it may still come.
    property var asked: ({})

    // The time of day can be set back.
    readonly property ElapsedTimer clock: ElapsedTimer {}

    onSleepingChanged: if (sleeping) asked = ({})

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
                const due = one.due || clock.elapsedMs() + 2000;
                if (clock.elapsedMs() < due)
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
    // both, of this one name alone. Nothing asks after BlueZ itself: that would start it.
    Kept {
        id: watch

        // Of the signal that is being read: its strings so far, or null for one of no interest.
        property var said: null

        wanted: status.wanted
        command: Listing.tied(["dbus-monitor", "--system",
            "type='signal',sender='org.freedesktop.DBus',member='NameOwnerChanged',arg0='org.bluez'"])
        stdinEnabled: true
        onRunningChanged: if (!running) status.there = false
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("signal ")) {
                    watch.said = line.endsWith("member=NameOwnerChanged") ? [] : null;
                    // The first that it is sent, by which time it listens: what is asked now cannot be missed.
                    if (line.endsWith("member=NameAcquired"))
                        first.running = true;
                    return;
                }
                const text = /^ +string "(.*)"$/.exec(line);
                if (!watch.said || !text)
                    return;
                watch.said.push(text[1]);
                // The name, who had it and who has it now.
                if (watch.said.length === 3 && watch.said[0] === "org.bluez")
                    status.there = watch.said[2] !== "";
            }
        }
        // An ordinary account is refused the newer way to listen, which is said each time, and the older one is used.
        stderr: SplitParser {
            onRead: line => {
                if (!line.includes("new-style monitoring") && !line.includes("eavesdropping"))
                    console.warn("dbus-monitor: " + line);
            }
        }
    }

    Process {
        id: first
        command: ["busctl", "--system", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus",
            "org.freedesktop.DBus", "NameHasOwner", "s", "org.bluez"]
        stdout: StdioCollector { onStreamFinished: status.there = text.trim() === "b true" }
    }

    LazyLoader {
        id: made
        active: status.wanted && status.there
        Pairs {
            pairedOnly: true
            onListChanged: status.follow()
            onRefused: sentence => status.tell(sentence)
        }
    }
}
