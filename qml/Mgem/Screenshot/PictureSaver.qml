// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import Mgem.Files
import Mgem.Pictures
import "Marks.js" as Marks

/*!
    Saves a picture with what was put on it, as the pixels that it then has, and copies it. The helper
    mgem-keep-picture decides whether the file is replaced or stays beside a new one. Nothing of this is seen.
*/
Item {
    id: saver

    /*! The picture to begin with, as a URI. */
    required property string picture
    /*! The path of the folder with the pictures of the screen. */
    required property string folder
    /*! The path of a folder in memory for the pixels. */
    required property string work
    /*! What is drawn, as MarkedPicture has it. */
    required property string source
    required property var size
    required property var marks

    /*! Pixels of the screen to one unit of length. */
    required property real ratio

    /*! Whether it is at work. */
    readonly property bool busy: stage.active || keeping.running || cleaning

    /*!
        It is saved with these \a marks. \a words say so to the person, and \a well whether all else went well too: it
        is copied, and nothing is left of the picture as it was.
    */
    signal done(marks: var, words: string, well: bool)
    /*! It is not, and the file is as it was. \a words say why. */
    signal failed(words: string)

    // The path that is replaced where that may be: after the first time, what was made then. One in the
    // trash has none.
    property string place: Listing.pathOf(picture)
    /*! The path of what was saved, or empty. */
    property string saved: ""
    /*! Whether the picture was put back with something changed. */
    property bool changed: false
    property bool puttingBack: false
    property bool cleaning: false

    function save() {
        begin(false);
    }

    /*! Puts the picture in the place of the one to begin with, which lies in memory, and does no more. */
    function putBack() {
        begin(true);
    }

    function begin(back: bool) {
        if (busy)
            return;
        puttingBack = back;
        stage.active = true;
    }

    function fail(words: string) {
        stage.active = false;
        failed(words);
    }

    opacity: 0

    // The picture with one of its pixels to one of the screen, for as long as it takes.
    Loader {
        id: stage
        active: false

        sourceComponent: Item {
            id: whole
            readonly property var marks: saver.marks
            // Hyprland's scales are parts of 120, so that this many units are a whole number of pixels.
            function room(pixels: int): int {
                return Math.ceil(pixels / saver.ratio / 120) * 120;
            }

            width: room(saver.size[0])
            height: room(saver.size[1])

            MarkedPicture {
                source: saver.source
                size: saver.size
                marks: whole.marks
                enlarged: 1 / saver.ratio
                onReadyChanged: if (ready) whole.take()
                Component.onCompleted: if (ready) whole.take()
            }

            function take() {
                const file = saver.work + "/pixels.ppm";
                const pixels = [width, height].map(units => Math.round(units * saver.ratio));
                const begun = grabToImage(result => {
                    if (result.saveToFile(file))
                        keeping.keep(file, pixels, marks);
                    else
                        saver.fail(qsTr("The picture could not be written."));
                }, Qt.size(width, height));
                if (!begun)
                    saver.fail(qsTr("The picture could not be written."));
            }
        }
    }

    Process {
        id: keeping
        property var marks: []
        property string words
        property bool copied

        function keep(file: string, pixels: var, now: var) {
            marks = now;
            command = ["/usr/bin/sh", "-c", 'pixels="$1"; shift; exec < "$pixels" && rm -f "$pixels" && exec "$@"',
                "sh", file, "/usr/libexec/mgem-keep-picture"].concat(saver.puttingBack ? ["--hold"] : [], "over",
                pixels.join(","), Marks.left(now, saver.size).join(","),
                saver.puttingBack ? saver.place.replace(/\/[^/]*$/, "") : saver.folder, saver.place);
            running = true;
        }

        stdout: StdioCollector { id: where }
        stderr: StdioCollector { id: problem }
        onExited: code => {
            stage.active = false;
            if (saver.puttingBack) {
                if (code) {
                    saver.failed(qsTr("Not changed: %1").arg(where.text.trim()));
                } else {
                    saver.changed = true;
                    saver.done(marks, "", true);
                }
                return;
            }
            const told = problem.text.trim().replace(/\n/g, " ");
            if (code) {
                saver.failed(qsTr("Not saved: %1").arg(told));
                return;
            }
            const before = saver.place, now = where.text.replace(/\n$/, "");
            const name = Listing.nameOf(now), same = name === Listing.nameOf(before);
            words = told ? (same ? qsTr("Saved.") : qsTr("Saved as %1.").arg(name)) + " " + told
                : same ? qsTr("Saved and copied") : qsTr("Saved as %1 and copied").arg(name);
            copied = !told;
            saver.place = saver.saved = now;
            saver.cleaning = true;
            // The folder can be a link, and other programs have come to the file through that.
            small.forget(now, [before, saver.folder + "/" + name]);
        }
    }

    SmallPictures {
        id: small
        onForgotten: well => {
            saver.cleaning = false;
            saver.done(keeping.marks, well ? keeping.words
                : keeping.words + " " + qsTr("Small pictures of it as it was may be left."),
                well && keeping.copied);
        }
    }
}
