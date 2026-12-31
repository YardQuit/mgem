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

    /*! Nothing can be asked, so all that needs a password is refused. */
    signal unable()

    PolkitRequests {
        id: requests
        onUnable: prompt.unable()
    }

    // Whether the window is there. It stays a moment after the answer: a menu that an applet asked for meanwhile opens
    // when the menu bar is back, and Hyprland closes it when a window that wants the keyboard alone comes after it.
    property bool up: false
    onAskingChanged: up = asking || question.active
    onHiddenChanged: if (!asking) up = false

    // Hyprland gives the keyboard to a window that wants it when the pointer gets to it, such as
    // that of an applet on another screen. Under these it does not get there.
    Variants {
        model: question.active ? Quickshell.screens.filter(screen => screen !== question.item?.screen) : []

        PanelWindow {
            required property ShellScreen modelData
            screen: modelData
            // Put up anew together with the question.
            visible: prompt.asking && (question.item?.visible ?? false)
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
        active: prompt.up && !prompt.hidden

        PanelWindow {
            id: win

            property double typedAt: 0
            // What was being typed elsewhere as the window came up is no answer, nor is the rest of it: first nobody
            // types for a moment. It is a longer one when a password was cut off, whose rest can come after a pause.
            property bool settled: false
            // Keys that came too early.
            property int early: 0

            Timer {
                id: settling
                interval: win.raised > 0 || win.lost === "again" ? 2000 : 500
                running: true
                onTriggered: win.settled = true
            }

            function settle() {
                dialog.typed = "";
                settled = false;
                early = 0;
                settling.restart();
            }

            // The next request can come as soon as one is answered, and is as new as the first.
            readonly property int number: requests.current?.id ?? 0
            onNumberChanged: {
                raised = 0;
                lost = "";
                settle();
            }

            // Hyprland gives the keyboard to the newest window that wants it alone, and puts that over the
            // others. When one comes after this, such as an applet's, this is put up anew and the answer is typed
            // from the beginning. One that takes the keyboard back each time can have it.
            readonly property bool heard: dialog.Window.active
            // How often, for this request.
            property int raised: 0
            // Why what was typed is gone, as PromptRules.notice takes it, until something is typed.
            property string lost: ""
            onHeardChanged: {
                if (!heard && !visible)
                    return;
                if (!heard) {
                    lost = raised < 3 ? "once" : "again";
                    if (raised < 3)
                        raising.start();
                }
                settle();
            }

            Timer {
                id: raising
                interval: 20
                onTriggered: {
                    win.raised++;
                    win.putUp();
                }
            }

            function putUp() {
                const screens = Quickshell.screens;
                if (screens.length === 0)
                    return;
                // Where it was, and not where the pointer is by now.
                screen = screens.includes(screen) ? screen : screens[0];
                visible = false;
                visible = true;
            }

            // The compositor closes it with its screen.
            Connections {
                target: Quickshell
                function onScreensChanged() {
                    if (!win.visible || !Quickshell.screens.includes(win.screen))
                        win.putUp();
                }
            }

            // After the answer. The menu bar is back by the first time.
            Timer {
                property int times: 0
                interval: 60
                repeat: true
                running: !prompt.asking
                onRunningChanged: times = 0
                onTriggered: {
                    if (++times === 1)
                        win.putUp();
                    else if (times === 3)
                        prompt.up = false;
                }
            }

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: prompt.asking ? "#80000000" : "transparent"
            WlrLayershell.namespace: "mgem-password"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            PromptDialog {
                id: dialog
                visible: prompt.asking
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
                notice: PromptRules.notice(request, win.lost)
                secret: request?.secret ?? true
                ready: win.settled && request !== null && !request.checking
                onTypedChanged: {
                    win.typedAt = Date.now();
                    if (typed !== "")
                        win.lost = "";
                }
                onUnheard: {
                    if (win.settled)
                        return;
                    settling.restart();
                    // One key alone is as a rule the end of what was typed elsewhere.
                    if (++win.early > 1 && win.lost === "")
                        win.lost = "early";
                }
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
