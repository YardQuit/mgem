// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Choosing
import Mgem.Files
import Mgem.Region
import Mgem.Toolkit
import "Signatures.js" as Signatures

/*!
    Asks for a certificate to sign with and for its password, shows whose it is, and asks how the signature is to be
    seen. The password is given on with the answer and not kept here.
*/
Scope {
    id: signer

    /*! Asks read.py something, a function of the request and of what takes the answer. */
    required property var ask
    /*! The window that its own belong to. */
    required property var parentWindow
    /*! Whether one of its windows is open. */
    readonly property bool open: picker.visible || locked.visible || shown.visible

    /*!
        The certificate \a wish, as "save" of read.py wants it, is to be used. With \a drawn a drawing by hand is to be
        seen with \a lines of text, which are none for a signature that is not seen.
    */
    signal chosen(wish: var, lines: var, drawn: bool)
    /*! There is a \a reason why one cannot be used, a sentence. */
    signal refused(reason: string)

    // The path of the file that was chosen last.
    property string path

    /*! Asks for the file with the certificate. */
    function begin() {
        picker.open("");
    }

    /*! Closes its windows, without an answer. */
    function close() {
        picker.visible = locked.visible = shown.visible = false;
    }

    // Tries a password on the file. Without one it is tried first, as not every file has one.
    function unlock(word: string) {
        ask({ do: "identity", path: path, password: word }, answer => {
            if (answer.problem === "wrong") {
                locked.text = word === "" ? qsTr("The certificate is locked. Its password:")
                    : qsTr("That is not the password of the certificate. The password:");
                locked.askFor("", 0);
            } else if (answer.problem) {
                refused(Signatures.refusal(answer.problem));
            } else {
                shown.identity = answer;
                shown.password = word;
                shown.visible = true;
            }
        });
    }

    FilePicker {
        id: picker
        parentWindow: signer.parentWindow
        onChosen: uri => {
            signer.path = Listing.pathOf(uri);
            if (signer.path === "")
                signer.refused(qsTr("The certificate has to be a file on this computer."));
            else
                signer.unlock("");
        }
        title: qsTr("Certificate to sign with (.p12 or .pfx)")
    }

    Question {
        id: locked
        parentWindow: signer.parentWindow
        title: qsTr("Password of the certificate")
        typing: true
        secret: true
        answer: qsTr("Go on")
        onAnswered: {
            const word = entry;
            entry = "";
            signer.unlock(word);
        }
        onVisibleChanged: if (!visible) Qt.callLater(() => entry = "")
    }

    FrameWindow {
        id: shown
        parentWindow: signer.parentWindow

        property var identity: null
        property string password
        // How it is to be seen: "no", "words" or "drawn".
        property string look: "words"

        function give() {
            const lines = look === "no" ? [] : identity.lines;
            const wish = { path: signer.path, password: password, certificate: identity.certificate, seen: null };
            signer.chosen(wish, lines, look === "drawn");
            visible = false;
        }

        title: qsTr("Sign")
        form: Frame.Accessory
        visible: false
        implicitWidth: pixels.snap(Theme.fontSize * 40)
        implicitHeight: facts.implicitHeight + looks.height + ok.height + how.height + 132
        minimumSize: Qt.size(implicitWidth, implicitHeight)
        maximumSize: minimumSize
        onCloseRequested: visible = false
        // Closed from outside, such as by a key of the desktop.
        onClosed: visible = false
        onVisibleChanged: if (!visible) password = "";

        Shortcut { sequences: [StandardKey.Cancel, StandardKey.Close]; onActivated: shown.visible = false }
        Shortcut {
            sequences: ["Return", "Enter"]
            enabled: shown.visible && !cancel.activeFocus && !looks.children.some(button => button.activeFocus)
            onActivated: shown.give()
        }

        Label {
            id: facts
            x: 18
            y: 18
            width: parent.width - 36
            wrapMode: Text.Wrap
            text: shown.identity ? Signatures.certificate(shown.identity, date => Format.moment(date)) : ""
        }
        Label {
            id: how
            x: 18
            y: shown.pixels.snap(facts.y + facts.height + 18)
            text: qsTr("On the page:")
        }
        Row {
            id: looks
            x: 18
            y: shown.pixels.snap(how.y + how.height + 10)
            spacing: 10
            component Look: Button {
                required property string look
                checked: shown.look === look
                pixels: shown.pixels
                onClicked: shown.look = look
            }
            Look { objectName: "words"; look: "words"; text: qsTr("Name and time") }
            Look { objectName: "drawn"; look: "drawn"; text: qsTr("With a drawn signature") }
            Look { objectName: "no"; look: "no"; text: qsTr("Nothing") }
        }
        Button {
            id: cancel
            x: ok.x - width - 14
            y: ok.y
            text: qsTr("Cancel")
            pixels: shown.pixels
            onClicked: shown.visible = false
        }
        Button {
            id: ok
            objectName: "go"
            x: shown.pixels.snap(parent.width - width - 21)
            y: shown.pixels.snap(parent.height - height - 18)
            text: qsTr("Go on")
            primary: true
            pixels: shown.pixels
            onClicked: shown.give()
        }
    }
}
