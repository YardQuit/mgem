// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Mgem.Toolkit
import "NetworkMenuRules.js" as Rules

/*! The menu of the network, which hangs from its sign in the menu bar. */
LineMenu {
    id: popup

    required property NetworkStatus network

    // The Wi-Fi networks of the menu, which keep their places while it is open, and the page that it shows.
    property var held: []
    property string page

    // The lines stay as they are when the menu closes: what is chosen in it runs after that.
    property var told: []
    // Which lines there are, and what each does.
    readonly property string steps: Rules.steps(told)

    grabs: false
    fontFamily: Theme.barFontFamily
    fontSize: Theme.barFontSize
    lines: told.map(line => Object.assign(
        { run: () => popup.choose(line.does), ask: () => popup.choose(line.does) }, line))

    // A second click must not go to a line that has just come under the pointer.
    onStepsChanged: if (visible) pause.restart()

    function tell() {
        if (visible && network.facts)
            told = Rules.lines(Object.assign({ held: held }, network.facts), page);
    }

    onVisibleChanged: {
        if (!visible)
            return;
        page = "";
        gathering.restart();
        held = network.facts ? Rules.hold([], network.facts.list) : [];
        tell();
    }
    onPageChanged: tell()

    // Networks that are not known are found one by one, once they are looked for. Until they are in, the
    // strongest take the places.
    readonly property Timer gathering: Timer { id: gathering; interval: 600 }

    readonly property Connections scans: Connections {
        target: popup.network
        // Not by "enabled", which can still be false when the opening of the menu brings the facts.
        function onFactsChanged() {
            if (popup.visible && popup.network.facts)
                popup.held = Rules.hold(gathering.running ? [] : popup.held, popup.network.facts.list);
            popup.tell();
        }
    }

    function choose(does: var) {
        if (!does || settling)
            return;
        if (does.what === "all" || does.what === "back") {
            page = does.what === "all" ? "addresses" : "";
            settle();
            // For the keys, which have just been used or may be next.
            Qt.callLater(() => keyTarget.seek(0, 1, null));
        } else {
            network.act(does);
        }
    }

    readonly property Binding looking: Binding {
        target: popup.network
        property: "looking"
        value: true
        when: popup.visible
    }
}
