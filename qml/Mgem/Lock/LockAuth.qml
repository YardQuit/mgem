// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Services.Pam

/*!
    Checks who is at the keyboard, through PAM's service mgem-lock, as the account that is
    logged in. \l succeeded comes when PAM says so and at no other time: a mistake, a crash of
    the check or anything unknown leaves the screen locked.
*/
Scope {
    id: auth

    /*! What was said last, and whether it is an error. */
    property string message
    property bool failed: false
    /*! Whether a check is under way. */
    readonly property bool busy: pam.active
    /*! The check waits for an answer to \l message, and whether what is typed may be seen. */
    property bool asking: false
    property bool answerVisible: false

    /*! PAM has accepted the password. */
    signal succeeded

    property string pending
    property bool waiting: false
    // Return is often pressed only to light the screen, and that is no wrong password.
    property bool emptyOnce: false

    /*! Checks a password, or answers what the check has asked. */
    function submit(text: string) {
        if (pam.active) {
            if (asking) {
                asking = false;
                answerVisible = false;
                pam.respond(text);
            }
            return;
        }
        failed = false;
        if (text === "" && !emptyOnce) {
            emptyOnce = true;
            message = qsTr("Type your password. Without one, press Return again.");
            return;
        }
        emptyOnce = false;
        message = "";
        pending = text;
        waiting = true;
        if (!pam.start())
            end(qsTr("The password cannot be checked now."));
    }

    function end(problem: string) {
        pending = "";
        waiting = false;
        asking = false;
        answerVisible = false;
        message = problem;
        failed = problem !== "";
    }

    PamContext {
        id: pam
        config: "mgem-lock"

        onPamMessage: {
            if (responseRequired && !responseVisible && auth.waiting) {
                const text = auth.pending;
                auth.pending = "";
                auth.waiting = false;
                respond(text);
                return;
            }
            auth.message = message;
            auth.failed = messageIsError;
            auth.answerVisible = responseVisible;
            auth.asking = responseRequired;
        }

        onCompleted: result => {
            if (result === PamResult.Success) {
                auth.end("");
                auth.succeeded();
                return;
            }
            auth.end(result === PamResult.Failed ? qsTr("Not the password, or tried too often.")
                : result === PamResult.MaxTries ? qsTr("Too many tries. Wait a while.")
                : qsTr("The password cannot be checked now."));
        }
    }
}
