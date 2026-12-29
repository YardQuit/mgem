// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Programs
import Mgem.Toolkit

/*!
    The applets that other packages have put into the bar, beside each other. An applet is a folder
    with a BarWidget.qml in /usr/share/quickshell/bar-applets, as Niwaniwa's bar loads them. It
    is given \c theme, with colours, fonts and sizes, and \c barWindow, for a window of its own.

    They run in mgem-shell, which also asks for passwords. So only those that an administrator
    has installed are loaded, and none from the home folder. After two crashes in a row
    bin/mgem-shell starts without them.
*/
Row {
    id: applets

    /*! The window of the bar. */
    required property var barWindow
    /*! The colours of the theme, from Settings. */
    required property var colours
    property real barHeight: 28

    // Tests have a folder of their own.
    readonly property string folder: Quickshell.env("MGEM_APPLETS") || "/usr/share/quickshell/bar-applets"
    property var found: []

    // The names are those that Niwaniwa's bar gives, which the applets know.
    readonly property QtObject look: QtObject {
        readonly property color background: applets.colours.paper
        readonly property color surface: applets.colours.paper
        readonly property color foreground: applets.colours.ink
        readonly property color muted: applets.colours.dim
        readonly property color accent: Colours.readable(applets.colours.accent, applets.colours, 4.5)
        readonly property color urgent: Colours.readable(applets.colours.frame, applets.colours, 4.5)
        readonly property color line: applets.colours.ink
        readonly property string font: Theme.fontFamily
        readonly property int fontSize: Theme.fontSize
        readonly property int fontSizeSmall: Theme.smallFontSize
        readonly property int fontSizeHeading: Theme.fontSize + 2
        readonly property int fontSizeTitle: Theme.fontSize + 5
        readonly property string barFont: Theme.barFontFamily
        readonly property int barFontSize: Theme.barFontSize
        readonly property real barHeight: applets.barHeight
    }

    Process {
        command: ["sh", "-c", 'cd "$1" 2> /dev/null && ls -d ./*/BarWidget.qml 2> /dev/null; true', "sh", applets.folder]
        running: Quickshell.env("MGEM_SHELL_PLAIN") !== "1"
        stdout: StdioCollector {
            onStreamFinished: applets.found = text.split("\n").map(line => /^\.\/([A-Za-z0-9._-]+)\/BarWidget\.qml$/.exec(line)?.[1])
                .filter(name => name)
        }
    }

    Repeater {
        model: applets.found

        Loader {
            id: applet
            required property string modelData
            // One that does not load takes no room and says so in the journal.
            visible: status === Loader.Ready
            Component.onCompleted: setSource(`file://${applets.folder}/${modelData}/BarWidget.qml`,
                { theme: applets.look, barWindow: applets.barWindow })
        }
    }
}
