// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    Calls methods of the system's services on the bus. A service may have polkit ask for a password. Each \l call and
    each list of them that \l change makes has a process of its own, mgem-change, which ends with it. polkit forgets the
    password with that process, so no other program can use it, and the next change asks again.
*/
Scope {
    id: bus

    /*! Whether something is on its way. */
    readonly property bool busy: waiting > 0

    property int waiting: 0

    /*!
        Calls a method with a list of arguments of this D-Bus \a signature, and then
        \a then with a list of results and null, or with null and an error, which has a \c name
        and a \c message. The service has \a limit seconds to answer: five minutes, as a person may be looking for the
        password, or less where nothing is asked.
    */
    function call(service: string, path: string, iface: string, method: string, signature: string, given: var,
            then: var, limit = 300) {
        change([{ service, path, interface: iface, method, signature, arguments: given, limit }],
            answers => then(answers[0].result ?? null, answers[0].error ?? null));
    }

    /*!
        Makes several calls one after the other, for which the password is asked once. mgem-change says what each of
        \a calls has. Without a \c limit it is five minutes. \a then is called with the answers, of which each has a
        \c result or an \c error as in \l call. The first that fails is the last one.
    */
    function change(calls: var, then: var) {
        waiting++;
        const text = JSON.stringify(calls.map(one => Object.assign({ limit: 300 }, one)));
        helper.createObject(bus, { environment: { MGEM_CALLS: text, MGEM_WINDOW: String(Quickshell.processId) },
            count: calls.length, then: then }).running = true;
    }

    // Returns what mgem-change answered in \a text, where \a count answers are due. One that it did not get to, or that
    // is cut off in the middle, is an error.
    function answersIn(text: string, count: int): var {
        const answers = [];
        for (const line of text.split("\n").filter(line => line !== "")) {
            try {
                answers.push(JSON.parse(line));
            } catch (error) {
                break;
            }
        }
        const ended = qsTr("The helper for this has ended. It is in the package mgem-helpers.");
        if (answers.length < count && !answers[answers.length - 1]?.error)
            answers.push({ error: { name: "", message: ended } });
        return answers;
    }

    /*! Returns what a person is told of an \a error, as \l call hands it on. */
    function reason(error: var): string {
        return /PermissionDenied|NotAuthorized|AccessDenied|InteractiveAuthorization/.test(error.name + error.message)
            ? qsTr("Without the password this cannot be done.")
            : /NoReply/.test(error.name) ? qsTr("The service of the system for this does not answer.")
            : error.message.split("\n")[0].slice(0, 200);
    }

    Component {
        id: helper

        Process {
            id: job
            required property int count
            required property var then
            command: ["/usr/libexec/mgem-change"]
            stdout: StdioCollector { id: told }
            stderr: SplitParser { onRead: line => console.warn(line) }
            // One that could not be started only stops running.
            onRunningChanged: {
                if (running)
                    return;
                bus.waiting--;
                then(bus.answersIn(told.text, count));
                destroy();
            }
        }
    }
}
