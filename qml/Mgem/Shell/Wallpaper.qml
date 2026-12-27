// SPDX-License-Identifier: GPL-3.0-or-later
import QtCore
import QtQuick
import Mgem.Files
import Mgem.Pictures
import "Tones.js" as Tones

/*!
    A picture that fills its place, cut off where its shape differs. It is shown in its
    own colours or in the theme's. The file is only read, in a sandbox.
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

    // One size for all screens and the lock screen, so that it is read once and is there at the next login.
    readonly property var want: path === "" ? null : { uri: Listing.uriOf(path), width: 3840, height: 2400, cover: true }
    readonly property var result: reader.result(want)
    // The picture as it was read. The one before stays until the next is there.
    property string uri: ""
    readonly property var tones: Tones.coloursOf(colours)
    property var levels: ({ black: 0, white: 1 })

    function take() {
        if (!want || result)
            uri = result?.file ?? "";
        if (result?.problem)
            failed();
    }

    clip: true
    onWantChanged: take()
    onResultChanged: take()

    PictureReader {
        id: reader
        folder: decodeURIComponent(StandardPaths.writableLocation(StandardPaths.GenericCacheLocation).toString()
            .replace(/^file:\/\//, "")) + "/mgem/wallpaper"
        wanted: root.want ? [root.want] : []
    }

    Image {
        anchors.fill: parent
        source: root.width > 0 ? root.uri : ""
        // Read no larger than it is shown.
        sourceSize: Qt.size(Math.ceil(root.width * root.ratio), Math.ceil(root.height * root.ratio))
        fillMode: Image.PreserveAspectCrop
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
