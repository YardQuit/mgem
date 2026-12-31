// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Services.Pam

/*!
    Waits for a finger on the locked screen, beside the password, through PAM's service
    mgem-lock-finger. \l succeeded comes when PAM says so and at no other time. After a few
    wrong fingers only the password opens.
*/
Scope {
    id: auth

    /*! Whether a finger opens the screen: there are stored ones, and it is wanted. */
    property bool wanted: false
    /*! What is to be said, or empty. */
    readonly property string message: !wanted ? ""
        : given ? qsTr("Too many wrong fingers. Type the password.")
        : wrong ? qsTr("Not recognised. Touch again, or type the password.")
        : pam.active ? qsTr("Type the password, or touch the reader.") : ""

    /*! PAM has accepted a finger. */
    signal succeeded

    // PAM's check ends after three wrong fingers or half a minute. This many with a wrong one are allowed.
    readonly property int rounds: 2
    /*! How many of the rounds are used up. A lock screen that takes over from another begins with that one's \l used. */
    property int lost: 0
    readonly property int used: Math.min(rounds, lost + (wrong ? 1 : 0))
    readonly property bool given: lost >= rounds
    property bool wrong: false
    property int failures: 0
    property double startedAt: 0

    /*! Tries again when the reader could not be used, as after a sleep. */
    function nudge() {
        failures = 0;
        start();
    }

    function start() {
        if (!wanted || given || pam.active)
            return;
        startedAt = Date.now();
        if (!pam.start())
            failures++;
    }

    onWantedChanged: wanted ? start() : pam.abort()

    PamContext {
        id: pam
        config: "mgem-lock-finger"

        // It can name the finger that is stored, which is nobody else's business. A question
        // has no place here, so the check ends.
        onPamMessage: {
            if (responseRequired)
                abort();
            else if (messageIsError)
                auth.wrong = true;
        }

        onCompleted: result => {
            if (result === PamResult.Success) {
                auth.succeeded();
                return;
            }
            // Two wrong ones and then none also count, or there would be no end of tries.
            if (auth.wrong)
                auth.lost++;
            auth.wrong = false;
            // PAM waits half a minute for a finger. When it ends at once, there is no reader.
            auth.failures = Date.now() - auth.startedAt < 2000 ? auth.failures + 1 : 0;
            if (auth.failures < 4)
                again.start();
        }
    }

    Timer { id: again; interval: 1500; onTriggered: auth.start() }
}
