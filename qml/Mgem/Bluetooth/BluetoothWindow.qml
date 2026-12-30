// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit
import "PairingRules.js" as Rules

/*! The Bluetooth devices of the computer and those around it. A change is made at once. */
ListWindow {
    id: win

    readonly property var chosen: pairs.list.find(device => device.key === panel.chosen) ?? null
    readonly property bool pairing: pairs.pairing !== "" && pairs.pairing === panel.chosen
    readonly property var question: pairing ? pairs.question : null

    readonly property var stop: ({ id: "stop", name: qsTr("Stop") })
    // The device says when it asks, and a click that was on its way must not be the answer.
    readonly property bool sudden: settle.running
    onQuestionChanged: if (question) settle.restart()
    Timer { id: settle; interval: 1000 }

    /*! The words and buttons for the chosen device. The name of it is above them, never among the numbers. */
    readonly property var offer: {
        if (question?.kind === "confirm")
            return { words: qsTr("%1 - does the device show the same number?").arg(question.code),
                actions: [{ id: "no", name: qsTr("No") }, { id: "yes", name: qsTr("Yes"), primary: true, off: sudden }] };
        if (question?.kind === "show")
            return { words: qsTr("%1 - type this on the device, and then Return.").arg(question.code), actions: [stop] };
        if (question)
            return { words: question.kind === "pin" ? qsTr("Type the code of the device. Often it is 0000 or in its manual.")
                    : qsTr("Type the number that the device shows."), asked: qsTr("Code"),
                actions: [stop, { id: "code", name: qsTr("Pair"), primary: true, off: !Rules.fits(question.kind, panel.entry) }] };
        if (pairing)
            return { words: qsTr("Pairing..."), actions: [stop] };
        if (!chosen)
            return { words: pairs.on ? qsTr("A new device has to be put in pairing mode first.") : "", actions: [] };
        const forget = { id: "forget", name: qsTr("Forget") };
        const disconnect = { id: "disconnect", name: qsTr("Disconnect") };
        if (chosen.paired)
            return { words: "", actions: [forget, chosen.connected ? disconnect
                : { id: "connect", name: qsTr("Connect"), primary: true, off: chosen.changing }] };
        return { words: chosen.address + ". " + Rules.warning(chosen), actions: (chosen.connected ? [disconnect] : [])
            .concat({ id: "pair", name: qsTr("Pair"), primary: true, off: pairs.pairing !== "" }) };
    }

    title: qsTr("Bluetooth")

    Pairs { id: pairs; looking: win.visible }

    panel {
        label: pairs.present ? qsTr("Bluetooth") : ""
        on: pairs.on
        switchable: !pairs.blocked
        lines: pairs.blocked ? [{ name: "", detail: qsTr("A switch or key of the computer has it off.") }] : []
        items: pairs.on ? pairs.list.map(device => ({ name: device.name, value: device.key,
            detail: Rules.detail(device), marked: device.connected && device.paired })) : []
        empty: !pairs.present ? qsTr("This computer has no Bluetooth.")
            : pairs.on ? qsTr("Looking for devices...") : qsTr("Bluetooth is off.")
        wrong: pairs.trouble !== ""
        words: [pairs.trouble, win.offer.words].filter(text => text !== "").join(" ")
        asked: win.offer.asked ?? ""
        actions: win.offer.actions
        onSwitched: on => pairs.setOn(on)
        onPicked: value => {
            // While one is being paired the window is about that one.
            if (pairs.pairing !== "")
                return;
            pairs.trouble = "";
            panel.chosen = value;
        }
        onActed: id => {
            if (id === "yes" || id === "no")
                pairs.answer(id);
            else if (id === "code")
                pairs.answer(panel.entry);
            else if (id === "stop")
                pairs.stop();
            else
                pairs[id](panel.chosen);
        }
    }
}
