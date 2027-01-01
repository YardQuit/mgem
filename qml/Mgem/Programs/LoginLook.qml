// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Settings

/*!
    Hands the colours in use to MGEM's login screen, at the start and whenever they change, or takes them away when the
    person does not want them there. AccountsService keeps them, by login.sh.
*/
Scope {
    id: look

    /*! The settings, with the theme. */
    required property Settings settings

    // Null where the file of settings does not tell, by a mistake in it. Then what was handed over before stays.
    readonly property var wanted: !settings.known || decisive.some(name => settings.mistaken.includes(name)) ? null
        : settings.values.loginColours ? LoginColours.numbers(settings.colours) : []
    readonly property var decisive: ["loginColours", "theme", "dark", "deskColour", "accentColour"]
    // What was handed over last, in the form of \l wanted.
    property var handed: null

    function hand() {
        // In a session with the usual settings the person's own are still those of the next one.
        if (folders.usual || !wanted || setter.running || JSON.stringify(handed) === JSON.stringify(wanted))
            return;
        handed = wanted;
        setter.running = true;
    }

    // Settings and theme change together. The settings are read when all that starts with this is there.
    onWantedChanged: Qt.callLater(hand)
    Component.onCompleted: Qt.callLater(hand)

    Folders { id: folders }

    Process {
        id: setter
        command: ["sh", Qt.resolvedUrl("login.sh").toString().replace("file://", ""), ...look.handed ?? []]
        stderr: SplitParser { onRead: line => console.warn("The login screen does not get the colours: " + line) }
        // They may have changed meanwhile.
        onExited: Qt.callLater(look.hand)
    }
}
