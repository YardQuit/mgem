// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import "Tones.js" as Tones

/*!
    A picture that fills its place, cut off where its shape differs. It is shown in its
    own colours or in the theme's. The file is only read.
*/
Item {
    id: root

    /*! The path of the picture, or empty for none. */
    property string path
    /*! Whether it is shown in the theme's colours. */
    property bool toned: false
    /*! The colours of the theme, as Look.theme returns them. */
    required property var colours
    /*! How many screen pixels there are to one unit of length. */
    property real ratio: 1

    /*! The picture cannot be read. */
    signal failed

    readonly property string uri: path === "" ? "" : Listing.uriOf(path)
    readonly property var tones: Tones.coloursOf(colours)
    property var levels: ({ black: 0, white: 1 })

    clip: true

    Image {
        anchors.fill: parent
        source: root.width > 0 ? root.uri : ""
        // Read no larger than it is shown.
        sourceSize: Qt.size(Math.ceil(root.width * root.ratio), Math.ceil(root.height * root.ratio))
        fillMode: Image.PreserveAspectCrop
        autoTransform: true
        asynchronous: true
        cache: false
        // The one before stays until the next can be shown.
        retainWhileLoading: true
        onStatusChanged: if (status === Image.Error) root.failed()

        layer.enabled: root.toned && status !== Image.Null
        layer.effect: ShaderEffect {
            readonly property real black: root.levels.black
            readonly property real white: root.levels.white
            readonly property color low: root.tones.low
            readonly property color middle: root.tones.middle
            readonly property color high: root.tones.high
            fragmentShader: "tones.frag.qsb"
        }
    }

    // The levels are taken from a small copy.
    Canvas {
        id: sample
        readonly property string picture: root.toned ? root.uri : ""
        width: 96
        height: 96
        opacity: 0
        onPictureChanged: read()
        onAvailableChanged: read()
        onImageLoaded: requestPaint()
        onPaint: {
            if (picture === "" || !isImageLoaded(picture))
                return;
            const context = getContext("2d");
            context.clearRect(0, 0, width, height);
            context.drawImage(picture, 0, 0, width, height);
            root.levels = Tones.levels(context.getImageData(0, 0, width, height).data);
        }

        function read() {
            if (available && picture !== "")
                loadImage(picture, Qt.size(width, height));
        }
    }
}
