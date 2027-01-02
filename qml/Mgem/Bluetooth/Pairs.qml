// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Mgem.Files
import "PairingRules.js" as Rules

/*! The Bluetooth devices, through BlueZ, as plain values. */
Scope {
    id: pairs

    /*! Whether devices around are looked for. */
    property bool looking: false
    /*! Whether \l list has the paired devices alone, and nothing is made of the others. */
    property bool pairedOnly: false
    /*!
        The paths that BlueZ has, by their names, where Quickshell may still have others; null where it has no others.
    */
    property var only: null

    readonly property var adapter: only === null ? Bluetooth.defaultAdapter
        : [Bluetooth.defaultAdapter].concat(Bluetooth.adapters.values).find(one => one && only[one.dbusPath]) ?? null
    readonly property bool present: adapter !== null
    readonly property bool on: adapter?.enabled ?? false
    /*! Whether Bluetooth is held off by a switch or a key. */
    readonly property bool blocked: adapter?.state === BluetoothAdapterState.Blocked

    /*! The devices, as PairingRules.sorted returns them. */
    readonly property var list: Rules.sorted((adapter?.devices.values ?? []).filter(device =>
        (!pairedOnly || device.paired) && (only === null || only[device.dbusPath] === true)).map(device => ({
        key: device.dbusPath,
        address: device.address,
        icon: device.icon,
        name: Listing.shown(device.name || device.deviceName),
        connected: device.connected,
        paired: device.paired,
        changing: device.dbusPath === pairing || device.state === BluetoothDeviceState.Connecting
            || device.state === BluetoothDeviceState.Disconnecting,
        battery: device.batteryAvailable ? device.battery : -1
    })))

    /*! The \c key of the device that is being paired, or empty. */
    property string pairing
    /*! What it asks, as PairingRules.question returns it, or null. */
    property var question: null
    /*! What went wrong last, as a sentence, or empty. */
    property string trouble

    /*! BlueZ would not switch Bluetooth, which \a sentence says. */
    signal refused(sentence: string)

    function find(key: string): var {
        return adapter?.devices.values.find(device => device.dbusPath === key) ?? null;
    }

    /*! Switches Bluetooth. \l on follows when BlueZ says so; \l refused tells when it will not. */
    function setOn(on: bool) {
        if (!adapter || power.running)
            return;
        trouble = "";
        power.on = on;
        // Quickshell would show the new value at once, and keep it when BlueZ refuses.
        power.command = ["busctl", "--system", "set-property", "org.bluez", adapter.dbusPath,
            "org.bluez.Adapter1", "Powered", "b", String(on)];
        power.running = true;
    }

    function connect(key: string) {
        trouble = "";
        find(key)?.connect();
    }

    /*! Disconnects a device, or gives up connecting it. */
    function disconnect(key: string) {
        const device = find(key);
        if (device?.connected)
            device.disconnect();
        // Quickshell says nothing to BlueZ of one that is not connected yet. The key is the path that BlueZ gave it.
        else if (device)
            Quickshell.execDetached(["busctl", "--system", "call", "org.bluez", key,
                "org.bluez.Device1", "Disconnect"]);
    }

    function forget(key: string) {
        trouble = "";
        find(key)?.forget();
    }

    /*! Pairs with a new device and connects to it. */
    function pair(key: string) {
        const device = find(key);
        if (pairing !== "" || !device)
            return;
        trouble = "";
        pairing = key;
        helper.started = false;
        helper.running = true;
    }

    /*! Gives up pairing. */
    function stop() {
        helper.stopped = helper.running;
        helper.running = false;
    }

    /*! Answers \l question with "yes", "no", or what was typed. */
    function answer(text: string) {
        if (!question || !Rules.fits(question.kind, text))
            return;
        helper.write(question.id + " " + text + "\n");
        question = null;
    }

    // A device cannot be paired well while others are looked for. Nothing is said of it until it has been wanted, so
    // that one which only shows the devices leaves a search by another program alone.
    readonly property bool seeking: looking && on && pairing === ""
    onSeekingChanged: if (adapter) adapter.discovering = seeking
    // Another adapter can take the place of the one that was looking.
    onAdapterChanged: if (adapter && seeking) adapter.discovering = true

    Process {
        id: power
        property bool on: false
        onExited: code => {
            if (code === 0)
                return;
            pairs.trouble = on ? qsTr("Bluetooth could not be turned on.") : qsTr("Bluetooth could not be turned off.");
            pairs.refused(pairs.trouble);
        }
    }

    // It can have been paired in the moment in which it was stopped.
    Timer {
        id: late
        // How often each was looked at, by its key.
        property var left: ({})
        function watch(key: string) {
            left[key] = 20;
            start();
        }
        interval: 300
        repeat: true
        onTriggered: {
            for (const key of Object.keys(left)) {
                const device = pairs.find(key), paired = device?.paired ?? false;
                // Someone may want it after all.
                if (paired && pairs.pairing !== key)
                    device.forget();
                if (paired || pairs.pairing === key || --left[key] <= 0)
                    delete left[key];
            }
            if (Object.keys(left).length === 0)
                stop();
        }
    }

    Process {
        id: helper
        property bool stopped: false
        property int code: 1
        property bool started: false
        command: ["/usr/libexec/mgem-pair", pairs.pairing]
        stdinEnabled: true
        stdout: SplitParser { onRead: line => pairs.question = Rules.question(line) }
        stderr: SplitParser { onRead: line => console.warn(Rules.logged(line)) }
        onStarted: {
            started = true;
            code = 1;
        }
        onExited: code => helper.code = code
        // The program can be missing, and then nothing exits.
        onRunningChanged: {
            if (running)
                return;
            const device = pairs.find(pairs.pairing);
            if (stopped) {
                late.watch(pairs.pairing);
            } else if (code === 0 && device) {
                // So that it may come back by itself later.
                device.trusted = true;
                device.connect();
            } else {
                pairs.trouble = Rules.failure(started);
            }
            stopped = false;
            code = 1;
            pairs.question = null;
            pairs.pairing = "";
        }
    }
}
