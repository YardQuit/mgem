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

    grabs: false
    fontFamily: Theme.barFontFamily
    fontSize: Theme.barFontSize

    // The lines stay as they are when the menu closes: what is chosen in it runs after that.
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

    onChosen: does => {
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
