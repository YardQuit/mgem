// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit
import "NetworkRules.js" as Rules

/*! The networks of the computer: cable and Wi-Fi. A change is made at once. */
ListWindow {
    id: win

    readonly property var chosen: networks.list.find(network => network.key === panel.chosen) ?? null
    readonly property string trouble: networks.troubles[panel.chosen] ?? ""
    /*! The security that the network had when it was chosen: a stranger can take its name. */
    property string agreed: ""
    readonly property var offer: Rules.offer(chosen, trouble === "password", panel.entry, agreed)

    title: qsTr("Network")

    Networks { id: networks; looking: win.visible }

    panel {
        label: networks.hasWifi ? qsTr("Wi-Fi") : ""
        on: networks.wifiOn && networks.wifiFree
        switchable: networks.wifiFree
        lines: networks.wired.concat(networks.hasWifi && !networks.wifiFree
            ? [{ name: "", detail: qsTr("A switch or key of the computer has Wi-Fi off.") }] : [])
        items: networks.wifiOn ? networks.list.map(network => ({ name: network.shown, value: network.key,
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
            const network = networks.list.find(one => one.key === value);
            win.agreed = network ? Rules.lockOf(network) : "";
            panel.chosen = value;
        }
        onActed: id => {
            if (id === "connect")
                networks.connect(panel.chosen, panel.asked !== "" ? panel.entry : "");
            else
                networks[id](panel.chosen);
        }
    }
}
