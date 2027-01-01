// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit
import "NetworkRules.js" as Rules

/*! The networks of the computer: cable and Wi-Fi. A change is made at once. */
ListWindow {
    id: win

    readonly property var chosen: networks.list.find(network => network.key === panel.chosen) ?? null
    readonly property string trouble: networks.troubles[panel.chosen] ?? ""
    // What each network is called, as the menu of the bar calls it.
    readonly property var names: Rules.titles(networks.list)
    /*! The security that the network had when it was chosen: a stranger can take its name. */
    property string agreed: ""
    readonly property var offer: Rules.offer(chosen, trouble === "password", panel.entry, agreed)

    title: qsTr("Network")

    // What is to be chosen once it is found.
    property string sought

    /*! Chooses the network with this key or name, now or when it is found. An empty text chooses nothing. */
    function choose(which: string) {
        sought = which;
        seek();
    }

    function seek() {
        const found = sought === "" ? null : networks.list.find(network => network.key === sought)
            ?? networks.list.find(network => network.name === sought);
        // What is picked is held to the security it has then, so wait until that is known.
        if (!found?.sure)
            return;
        sought = "";
        pick(found.key);
        // Without taking the keyboard from the box for a password.
        panel.light();
    }

    function pick(value: string) {
        const network = networks.list.find(one => one.key === value);
        agreed = network ? Rules.lockOf(network) : "";
        panel.chosen = value;
    }

    Networks { id: networks; looking: win.visible; onListChanged: win.seek() }

    panel {
        label: networks.hasWifi ? qsTr("Wi-Fi") : ""
        on: networks.wifiOn && networks.wifiFree
        switchable: networks.wifiFree
        lines: networks.wired.concat(networks.hasWifi && !networks.wifiFree
            ? [{ name: "", detail: qsTr("A switch or key of the computer has Wi-Fi off.") }] : [])
        items: networks.wifiOn ? networks.list.map(network => ({ name: win.names[network.key], value: network.key,
            detail: Rules.detail(network), marked: network.connected })) : []
        empty: !networks.present ? qsTr("NetworkManager does not answer.")
            : !networks.hasWifi ? qsTr("This computer has no Wi-Fi.")
            : panel.on ? qsTr("Looking for networks...") : qsTr("Wi-Fi is off.")
        wrong: win.trouble !== "" && win.trouble !== "password"
        words: [win.trouble !== "password" ? win.trouble : "", win.offer.words].filter(text => text !== "").join(" ")
        asked: win.offer.asked
        secret: true
        actions: win.offer.actions
        onSwitched: on => networks.setWifi(on)
        onPicked: value => {
            // Whoever picks one has no use for another that is still looked for.
            win.sought = "";
            win.pick(value);
        }
        onActed: id => {
            if (id === "connect")
                networks.connect(panel.chosen, panel.asked !== "" ? panel.entry : "");
            else
                networks[id](panel.chosen);
        }
    }
}
