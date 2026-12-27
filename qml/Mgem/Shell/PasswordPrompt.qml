// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.Polkit
import Quickshell.Wayland
import Mgem.Files

/*!
    Answers polkit, which asks for a password when a program wants to do something for the
    whole computer. polkit's own helper checks it; it is passed on and not kept. The window
    is over all others and has the keyboard alone, so nothing that is typed goes elsewhere.
*/
Scope {
    id: prompt

    /*! The request that is shown, or the last one that was. */
    property AuthFlow flow: null
    /*! Whether a password is being asked for. */
    readonly property bool asking: flow !== null && !flow.isCompleted

    PolkitAgent {
        id: agent
        path: "/org/mgem/PolicyKit1/AuthenticationAgent"

        // Quickshell 0.3.2 puts a second request in the place of the first, which is then never
        // answered. The question must not change under someone who types, so the new one is
        // refused, and the program can ask again.
        onAuthenticationRequestStarted: {
            if (prompt.flow !== null && !prompt.flow.isCompleted) {
                flow.cancelAuthenticationRequest();
                prompt.adrift = true;
            } else {
                prompt.adrift = false;
                prompt.tried = false;
                prompt.flow = flow;
            }
        }
    }

    // After such a refusal Quickshell does not hear when polkit gives up the first one, whose
    // password would then be wrong for ever. So it has one try left.
    property bool adrift: false
    /*! Whether an answer was given to the person who is asked now. */
    property bool tried: false

    Connections {
        target: prompt.flow
        function onAuthenticationFailed() {
            const flow = prompt.flow;
            if (prompt.adrift && prompt.tried)
                Qt.callLater(() => flow.cancelAuthenticationRequest());
        }
    }

    // Hyprland gives the keyboard to a window that wants it when the pointer gets to it, such as
    // that of an applet on another screen. Under these it does not get there.
    Variants {
        model: prompt.asking ? Quickshell.screens.filter(screen => screen !== question.item?.screen) : []

        PanelWindow {
            required property ShellScreen modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "#80000000"
            WlrLayershell.namespace: "mgem-password-cover"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        }
    }

    LazyLoader {
        id: question
        active: prompt.asking

        PanelWindow {
            id: win

            property double typedAt: 0
            // What was being typed elsewhere as the window came up is no answer.
            property bool settled: false

            Timer { interval: 500; running: true; onTriggered: win.settled = true }

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "#80000000"
            WlrLayershell.namespace: "mgem-password"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            PromptDialog {
                id: dialog
                readonly property var people: prompt.flow?.identities ?? []

                x: Math.round((parent.width - width) / 2)
                y: Math.round((parent.height - height) / 2)
                width: implicitWidth
                height: implicitHeight
                ratio: win.devicePixelRatio
                // It can hold a name that some program chose.
                message: Listing.shown(prompt.flow?.message ?? "")
                action: prompt.flow?.actionId ?? ""
                person: prompt.flow?.selectedIdentity?.displayName ?? ""
                others: people.length > 1
                question: prompt.flow?.inputPrompt ?? ""
                notice: prompt.flow?.supplementaryMessage
                    || (prompt.tried && prompt.flow?.failed ? qsTr("Not the password. Try again.") : "")
                secret: !(prompt.flow?.responseVisible ?? false)
                ready: win.settled && (prompt.flow?.isResponseRequired ?? false)
                onTypedChanged: win.typedAt = Date.now()
                onAccepted: {
                    const text = typed;
                    typed = "";
                    prompt.tried = true;
                    prompt.flow.submit(text);
                }
                onCancelled: prompt.flow.cancelAuthenticationRequest()
                onPersonRequested: {
                    typed = "";
                    prompt.tried = false;
                    const now = people.indexOf(prompt.flow.selectedIdentity);
                    prompt.flow.selectedIdentity = people[(now + 1) % people.length];
                }
            }

            // What someone typed and left is not there for the next one.
            Timer {
                interval: 1000
                repeat: true
                running: dialog.typed !== ""
                onTriggered: if (Date.now() - win.typedAt > 30000) dialog.typed = ""
            }
        }
    }
}
