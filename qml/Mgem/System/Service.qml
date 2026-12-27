// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import "ServiceRules.js" as Rules

/*! A service of the system, which systemd runs, to be switched on and off for good. */
Scope {
    id: service

    /*! Its name for mgem-service: "ssh" or "firewall". */
    required property string name
    /*! The units that can run it. */
    required property var units
    /*! Whether it runs, or waits for whoever calls. */
    property bool on: false
    /*! Whether the computer has it. */
    property bool present: true
    /*! Whether it is known by now how it is. */
    property bool known: false
    readonly property bool busy: change.running
    /*! What is to be known when it will be another way after a restart, or empty. */
    property string note
    /*! Why the last change did not happen, or empty. */
    property string trouble

    /*! It was looked at again. */
    signal looked

    /*! Starts it now and with the computer, or stops both. An administrator's password is asked for. */
    function set(on: bool) {
        run(name, on);
    }

    /*! Changes something of the service, such as "root" of "ssh". An administrator's password is asked for. */
    function setPart(part: string, on: bool) {
        run(name + "-" + part, on);
    }

    function run(what: string, on: bool) {
        if (change.running)
            return;
        trouble = "";
        change.exec(["pkexec", "/usr/libexec/mgem-service", what + (on ? "-on" : "-off")]);
    }

    function look() {
        state.running = true;
    }

    Process {
        id: state
        command: ["systemctl", "show", "--property=ActiveState,LoadState,UnitFileState", ...service.units]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const found = Rules.read(text);
                service.on = found.on;
                service.present = found.present;
                service.note = found.on === found.later ? "" : found.on ? qsTr("After a restart it will be off.")
                    : qsTr("After a restart it will be on.");
                service.known = true;
                service.looked();
            }
        }
    }

    Process {
        id: change
        stderr: StdioCollector { id: errors }
        onExited: code => {
            // 126 is for a prompt that was closed, 127 for a refusal.
            service.trouble = code === 0 ? "" : code === 126 || code === 127 ? qsTr("It was not changed.")
                : errors.text.trim().split("\n").pop() || qsTr("It could not be changed.");
            service.look();
        }
    }
}
