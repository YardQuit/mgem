// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io

/*!
    Logs a person in on the login screen, by mgem-greeter-login, which speaks with greetd. Login names stay there:
    a person is known here by a number and the full name.
*/
Scope {
    id: login

    /*! Where the program keeps who was chosen last. */
    required property string folder
    /*! Who can be chosen, each with an \c id and a \c name. */
    readonly property var people: said.people
    /*! The colours of those who have handed some over, each with an \c id, and \c numbers as LoginColours reads them. */
    readonly property var colours: said.colours
    /*! The desktops, in the same form. */
    readonly property var sessions: said.sessions
    /*! The id of who logged in last, or 0. */
    readonly property int person: said.person
    /*! The id of the desktop to begin with. */
    readonly property string session: said.session
    /*! Whether a password is being checked. */
    readonly property bool checking: said.checking
    /*! Whether a check that was given up has not ended yet. No other can begin before. */
    readonly property bool waiting: said.waiting
    /*! Why the last login led to nothing, as mgem-greeter-login has it, or empty. */
    readonly property string trouble: said.trouble
    /*! Whether the session begins as soon as this program ends. */
    readonly property bool started: said.started
    /*! The pictures of those people who have one, each with an \c id and as Faces.icon takes them. They come later. */
    property var faces: []
    /*! Whether it is known who can be chosen. */
    property bool known: false

    /*! It is known now, or known anew after the program had ended. */
    signal ready

    property var said: ({
        people: [], colours: [], sessions: [], person: 0, session: "", checking: false, waiting: false, trouble: "",
        started: false
    })

    /*!
        Checks \a password for \a who, which is the id of a person or a login name that was typed, and starts
        \a session.
    */
    function begin(who: var, session: string, password: string) {
        const asked = { session: session, answer: password };
        asked[typeof who === "number" ? "person" : "login"] = who;
        program.write(JSON.stringify(asked) + "\n");
    }

    /*! Gives up the check that is under way. */
    function stop() {
        program.write(JSON.stringify({ stop: true }) + "\n");
    }

    Process {
        id: program
        // In a session of its own nothing ends it with this window: it stays until greetd has answered a check, or
        // greetd would crash.
        command: ["setsid", "--fork", "--wait", "/usr/libexec/mgem-greeter-login", login.folder]
        running: true
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                const said = JSON.parse(line);
                // These come in a line of their own.
                if (said.faces) {
                    login.faces = said.faces;
                    return;
                }
                login.said = said;
                if (!login.known) {
                    login.known = true;
                    login.ready();
                }
            }
        }
        onExited: {
            login.known = false;
            const trouble = login.checking || login.waiting ? "greetd" : "";
            login.said = Object.assign({}, login.said, { checking: false, waiting: false, trouble: trouble });
            if (!login.started)
                again.start();
        }
    }

    Timer { id: again; interval: 1000; onTriggered: program.running = true }
}
