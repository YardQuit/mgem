// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    Calls methods of the system's services on the bus. A service may have polkit ask for a
    password. polkit remembers that for some minutes, for as long as this is there, so what
    follows can happen without a password.
*/
Scope {
    id: bus

    /*! Whether something is on its way. */
    readonly property bool busy: Object.keys(waiting).length > 0

    property var waiting: ({})
    property int count: 0

    /*!
        Calls a method with a list of arguments of this D-Bus \a signature, and then
        \a then with a list of results and null, or with null and an error, which has a \c name
        and a \c message. The service has \a limit seconds to answer: five minutes, as a person may be looking for the
        password, or less where nothing is asked.
    */
    function call(service: string, path: string, iface: string, method: string, signature: string, given: var,
            then: var, limit = 300) {
        const id = ++count;
        waiting = Object.assign({}, waiting, { [id]: then });
        const line = JSON.stringify({ id, service, path, interface: iface, method, signature, arguments: given, limit })
            + "\n";
        if (helper.ready) {
            helper.write(line);
        } else {
            helper.early += line;
            helper.running = true;
        }
    }

    /*! Returns what a person is told of an \a error, as \l call hands it on. */
    function reason(error: var): string {
        return /PermissionDenied|NotAuthorized|AccessDenied|InteractiveAuthorization/.test(error.name + error.message)
            ? qsTr("Without the password this cannot be done.")
            : /NoReply/.test(error.name) ? qsTr("The service of the system for this does not answer.")
            : error.message.split("\n")[0].slice(0, 200);
    }

    function answer(id: var, result: var, error: var) {
        const then = waiting[id];
        const left = Object.assign({}, waiting);
        delete left[id];
        waiting = left;
        if (then)
            then(result, error);
    }

    Process {
        id: helper
        running: true
        command: ["/usr/bin/python3", "-I", Qt.resolvedUrl("bus.py").toString().replace("file://", "")]
        stdinEnabled: true
        // What is written before it has started is lost.
        property bool ready: false
        property string early: ""
        onStarted: {
            ready = true;
            write(early);
            early = "";
        }
        stdout: SplitParser {
            onRead: line => {
                const said = JSON.parse(line);
                bus.answer(said.id, said.result ?? null, said.error ?? null);
            }
        }
        // Without Python it never starts, and then nothing exits.
        onRunningChanged: {
            if (running)
                return;
            ready = false;
            early = "";
            for (const id of Object.keys(bus.waiting))
                bus.answer(id, null, { name: "", message: qsTr("The helper for this has ended. It needs python3-gobject-base.") });
        }
    }
}
