// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import Mgem.Files
import Mgem.Pictures
import Mgem.Toolkit

/*!
    A picture or a recording of the screen in the middle of this item, no larger than it is, with a line around it. A
    recording plays over and over. Qt reads that here without a sandbox, so only a GIF that lies in \l folder is shown,
    and nothing from elsewhere.
*/
Item {
    id: view

    /*! The path of the file. */
    required property string file
    /*! The path of the folder that a recording has to lie in. */
    required property string folder
    /*! The path of a folder in memory for what is read. */
    required property string work
    /*! Whether somebody else can change a recording while it plays. A copy in \l work is played then. */
    property bool guarded: true
    /*! The pixels of the screen. */
    required property PixelGrid pixels
    /*! How far it stays from the edges. */
    property real margin: 12

    /*! Whether it is a recording. */
    property bool moving: file.endsWith(".gif")
    /*! Whether a recording stands still. */
    property bool paused: false
    /*! Its size, and how long a recording is, or empty until that is known. */
    readonly property string measure: own.width < 1 ? "" : [qsTr("%1 x %2 pixels").arg(own.width).arg(own.height)]
        .concat(moving && seconds >= 0 ? [seconds === 1 ? qsTr("1 second") : qsTr("%1 seconds").arg(seconds),
            Listing.sizeText(bytes)] : []).join(", ")

    // In pixels.
    readonly property size own: moving ? (film.status === AnimatedImage.Ready ? film.sourceSize : Qt.size(0, 0))
        : result?.file ? Qt.size(result.width, result.height) : Qt.size(0, 0)
    property int seconds: -1
    property real bytes: 0
    // In the words of the helper.
    property string refusal: ""
    readonly property string problem: moving
        ? refusal || (film.status === AnimatedImage.Error ? qsTr("This recording cannot be played.") : "")
        : result?.problem ?? ""

    // As large as the screen, so that the size of the window does not matter.
    readonly property var want: ({ uri: Listing.uriOf(file), width: Math.ceil(Screen.width * pixels.ratio),
        height: Math.ceil(Screen.height * pixels.ratio) })
    readonly property var result: reader.result(want)

    PictureReader {
        id: reader
        folder: view.work + "/read"
        wanted: view.moving || view.want.width < 1 ? [] : [view.want]
    }

    Process {
        readonly property string copy: view.work + "/played.gif"
        running: view.moving
        command: ["/usr/libexec/mgem-keep-picture", "recorded", view.folder, view.file].concat(view.guarded ? [copy] : [])
        stdout: StdioCollector { id: facts }
        stderr: StdioCollector { id: said }
        onExited: code => {
            if (code) {
                view.refusal = said.text.trim() || qsTr("This recording cannot be played.");
                return;
            }
            [view.seconds, view.bytes] = facts.text.trim().split(" ").map(Number);
            film.source = Listing.uriOf(view.guarded ? copy : view.file);
        }
    }

    Item {
        id: shown
        // One pixel of it to one of the screen.
        readonly property size natural: Qt.size(view.own.width / view.pixels.ratio, view.own.height / view.pixels.ratio)
        readonly property real shrunk: Math.min(1, (view.width - 2 * view.margin) / natural.width,
            (view.height - 2 * view.margin) / natural.height)
        x: view.pixels.snap((view.width - width) / 2)
        y: view.pixels.snap((view.height - height) / 2)
        // A very long one has a line to be seen still.
        width: Math.max(view.pixels.line, view.pixels.snap(natural.width * shrunk))
        height: Math.max(view.pixels.line, view.pixels.snap(natural.height * shrunk))
        visible: view.own.width > 0 && view.problem === "" && shrunk > 0
        Accessible.role: view.moving ? Accessible.Animation : Accessible.Graphic
        Accessible.name: view.measure

        Image {
            anchors.fill: parent
            source: view.result?.file ?? ""
            cache: false
            asynchronous: true
            mipmap: shown.shrunk < 1
        }
        AnimatedImage {
            id: film
            anchors.fill: parent
            paused: view.paused
            // All its pictures together can take more memory than there is.
            cache: false
            MouseArea { anchors.fill: parent; enabled: view.moving; onClicked: view.paused = !view.paused }
        }
        // Where a picture ends that has the colour of the window.
        Rectangle {
            anchors.fill: parent
            anchors.margins: -border.width
            color: "transparent"
            border.width: view.pixels.line
            border.color: Theme.dim
        }
    }

    Label {
        anchors.centerIn: parent
        visible: text !== ""
        width: parent.width - 24
        wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        text: view.problem
    }
}
