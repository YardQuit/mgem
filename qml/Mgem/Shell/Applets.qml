// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Mgem.Settings
import Mgem.Toolkit

/*!
    The applets that other packages have put into the bar. An applet is a folder with a BarWidget.qml in
    /usr/share/quickshell/bar-applets. It is given \c theme, with colours, fonts and sizes, and \c barWindow, for a
    window of its own. MenuBar makes each with \l one, where it stands in the bar.

    They run in mgem-shell, which also asks for passwords. So only those that an administrator
    has installed are loaded, and none from the home folder. After two crashes in a row
    bin/mgem-shell starts without them.
*/
Scope {
    id: applets

    /*! The window of the bar. */
    required property var barWindow
    /*! The colours of the theme, from Settings. */
    required property var colours
    property real barHeight: 28

    /*! The names of the folders of those that are installed. */
    readonly property alias found: list.found

    /*! One of them was pressed. */
    signal pressed

    // These are the names that applets expect to find.
    readonly property QtObject look: QtObject {
        readonly property color background: applets.colours.paper
        readonly property color surface: applets.colours.paper
        readonly property color foreground: applets.colours.ink
        readonly property color muted: applets.colours.dim
        readonly property color accent: Contrast.readable(applets.colours.accent, applets.colours, 4.5)
        readonly property color urgent: Palette.palette(applets.colours).red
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

    AppletList {
        id: list
        wanted: Quickshell.env("MGEM_SHELL_PLAIN") !== "1"
    }

    /*! Makes the applet in the folder \c name. It takes no room when it does not load, and says so in the journal. */
    readonly property Component one: Component {
        Item {
            id: applet

            required property string name
            /*! What the folder's BarWidget.qml makes, or null. */
            readonly property Item applet: loader.item

            width: loader.status === Loader.Ready ? loader.width : 0
            height: applets.barHeight

            Loader {
                id: loader
                // An applet can be lower than the bar.
                anchors.verticalCenter: parent.verticalCenter
                visible: status === Loader.Ready
                Component.onCompleted: setSource(`file://${list.folder}/${applet.name}/BarWidget.qml`,
                    { theme: applets.look, barWindow: applets.barWindow })
            }
            // Over the applet, and leaves the clicks to it.
            Item {
                anchors.fill: parent
                PointHandler { acceptedButtons: Qt.AllButtons; onActiveChanged: if (active) applets.pressed() }
            }
        }
    }
}
