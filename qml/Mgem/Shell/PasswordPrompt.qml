// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Mgem.Files

/*!
    Answers polkit, which asks for a password or a finger when a program wants to do something
    for the whole computer. polkit's own helper checks it; it is passed on and not kept. The
    window is over all others and has the keyboard alone, so nothing that is typed goes elsewhere.
*/
Scope {
    id: prompt

    /*! Whether a password is being asked for. */
    readonly property bool asking: requests.current !== null

    /*! Whether it is out of sight for now. What is asked waits, and is shown afterwards. */
    property bool hidden: false

    /*! Whether the screens are off. */
    property alias dark: requests.dark

    PolkitRequests { id: requests }

    // Hyprland gives the keyboard to a window that wants it when the pointer gets to it, such as
    // that of an applet on another screen. Under these it does not get there.
    Variants {
        model: question.active ? Quickshell.screens.filter(screen => screen !== question.item?.screen) : []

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
        active: prompt.asking && !prompt.hidden

        PanelWindow {
            id: win

            property double typedAt: 0
            // What was being typed elsewhere as the window came up is no answer.
            property bool settled: false

            Timer { id: settling; interval: 500; running: true; onTriggered: win.settled = true }

            // The next request can come as soon as one is answered, and is as new as the first.
            readonly property int number: requests.current?.id ?? 0
            onNumberChanged: {
                dialog.typed = "";
                settled = false;
                settling.restart();
            }

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "#80000000"
            WlrLayershell.namespace: "mgem-password"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            PromptDialog {
                id: dialog
                readonly property var request: requests.current
                readonly property var people: request?.people ?? []
                readonly property int asked: request?.person ?? 0

                x: Math.round((parent.width - width) / 2)
                y: Math.round((parent.height - height) / 2)
                width: implicitWidth
                height: implicitHeight
                ratio: win.devicePixelRatio
                // It can hold a name that some program chose.
                message: Listing.shown(request?.message ?? "")
                action: request?.action ?? ""
                person: Listing.shown(people[asked] ?? "")
                others: people.length > 1
                question: Listing.shown(request?.question || qsTr("Password:"))
                // What was typed for one question is no answer to another.
                onQuestionChanged: typed = ""
                notice: PromptRules.notice(request)
                secret: request?.secret ?? true
                ready: win.settled && request !== null && !request.checking
                onTypedChanged: win.typedAt = Date.now()
                onAccepted: {
                    const text = typed;
                    typed = "";
                    requests.answer(text);
                }
                onCancelled: requests.refuse()
                onPersonRequested: {
                    typed = "";
                    requests.choose((asked + 1) % people.length);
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
