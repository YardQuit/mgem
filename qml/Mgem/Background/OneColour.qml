// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "BackgroundRules.js" as Rules

/*!
    The icon of a program in one colour. A figure on a ground, such as a white letter on a disc, is cut out of it.
    A program without a picture that can be told from a spot has the first letter of its name in a frame.
*/
Item {
    id: root

    /*! The name of our own \c drawing, or else the address of a \c picture. Both can be empty. */
    property var sign: ({ drawing: "", picture: "" })
    /*! The name of the program. */
    property string name
    property real size: 20
    property PixelGrid pixels: PixelGrid {}
    property color ink: Theme.ink

    /*! How the picture is shown, as BackgroundRules.inked returns it. */
    property var look: null
    readonly property bool lettered: sign.drawing === "" && (look === null || picture.status === Image.Error)

    width: size
    height: size
    Accessible.ignored: true

    Loader {
        active: root.sign.drawing !== ""
        sourceComponent: Icon {
            name: root.sign.drawing
            size: root.size
            ratio: root.pixels.ratio
            ink: root.ink
            marked: ({ ink: Qt.colorEqual(ink, Theme.ink) ? Theme.paper : Theme.ink, paper: paper })
        }
    }

    Image {
        id: picture
        anchors.fill: parent
        visible: root.look !== null && root.sign.drawing === ""
        source: root.sign.drawing === "" ? root.sign.picture : ""
        sourceSize: Qt.size(Math.round(root.size * root.pixels.ratio), Math.round(root.size * root.pixels.ratio))
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        cache: false
        // The one before stays until the next can be shown.
        retainWhileLoading: true

        layer.enabled: visible
        layer.effect: ShaderEffect {
            readonly property real cut: root.look?.cut ? 1 : 0
            readonly property color ground: Qt.rgba(...(root.look?.ground ?? [0, 0, 0]), 1)
            readonly property color figure: Qt.rgba(...(root.look?.figure ?? [0, 0, 0]), 1)
            readonly property color ink: root.ink
            fragmentShader: "ink.frag.qsb"
        }
    }

    Rectangle {
        objectName: "letter"
        anchors.fill: parent
        anchors.margins: root.pixels.line
        visible: root.lettered
        color: "transparent"
        radius: root.size / 5
        border.width: root.pixels.line
        border.color: root.ink

        Label {
            anchors.centerIn: parent
            text: Array.from(root.name)[0]?.toUpperCase() ?? "?"
            color: root.ink
            font.family: Theme.barFontFamily
            font.bold: true
            font.pixelSize: root.size * 0.6
        }
    }

    // The colours are taken from a small copy.
    Canvas {
        id: sample
        readonly property string address: picture.source.toString()
        property string loaded: ""
        width: 32
        height: 32
        opacity: 0
        onAddressChanged: read()
        onAvailableChanged: read()
        onImageLoaded: requestPaint()
        onPaint: {
            if (address === "" || !isImageLoaded(address))
                return;
            const context = getContext("2d");
            context.clearRect(0, 0, width, height);
            context.drawImage(address, 0, 0, width, height);
            root.look = Rules.inked(context.getImageData(0, 0, width, height).data, width);
        }

        function read() {
            if (!available)
                return;
            if (loaded !== "" && loaded !== address)
                unloadImage(loaded);
            loaded = address;
            if (address === "")
                root.look = null;
            else
                loadImage(address, Qt.size(width, height));
            // One that is there already is not told of.
            if (address !== "" && isImageLoaded(address))
                requestPaint();
        }
    }
}
