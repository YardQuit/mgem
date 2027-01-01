// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Networking
import Mgem.Files
import "NetworkRules.js" as Rules

/*! The computer's networks, through NetworkManager, as plain values. */
Scope {
    id: networks

    /*! Whether networks around are looked for. */
    property bool looking: false

    /*! Whether NetworkManager is there. */
    readonly property bool present: Networking.backend === NetworkBackendType.NetworkManager
    readonly property var wifi: Networking.devices.values.filter(device => device.type === DeviceType.Wifi)
    readonly property bool hasWifi: wifi.length > 0
    readonly property bool wifiOn: Networking.wifiEnabled
    /*! Whether Wi-Fi can be switched, which a switch on the computer itself can forbid. */
    readonly property bool wifiFree: Networking.wifiHardwareEnabled

    /*! The Wi-Fi networks, as NetworkRules.sorted returns them. */
    readonly property var list: Rules.sorted([].concat(...wifi.map(device => device.networks.values.map(network => ({
        key: keyOf(device, network),
        name: network.name,
        shown: Listing.shown(network.name),
        strength: network.signalStrength,
        lock: lockOf(network.security),
        // Whether the security is known. It arrives after the name.
        sure: network.security !== WifiSecurityType.Unknown,
        saved: network.known ? savedLock(network.nmSettings) : "",
        connected: network.connected,
        known: network.known,
        changing: network.stateChanging
    })))))

    /*! The wired connections, each with a \c name and a \c detail. */
    readonly property var wired: Networking.devices.values.filter(device => device.type === DeviceType.Wired).map(device => ({
        name: qsTr("Cable (%1)").arg(device.name),
        detail: device.connected ? (device.linkSpeed > 0 ? qsTr("Connected, %1 Mb/s").arg(device.linkSpeed) : qsTr("Connected"))
            : device.hasLink ? qsTr("Not connected") : qsTr("No cable")
    }))

    /*! What went wrong, by the key of the network: "password" or another reason, as a sentence. */
    property var troubles: ({})

    function keyOf(device: var, network: var): string {
        return device.name + "/" + network.name;
    }

    function lockOf(security: int): string {
        return [WifiSecurityType.Open, WifiSecurityType.Owe].includes(security) ? "open"
            : [WifiSecurityType.WpaPsk, WifiSecurityType.Wpa2Psk, WifiSecurityType.Sae].includes(security) ? "password" : "other";
    }

    // The lock that the saved network has. Two with one name and different locks are "other".
    function savedLock(saved: var): string {
        const locks = saved.map(settings => {
            const kind = settings.read()["802-11-wireless-security"]?.["key-mgmt"];
            return !kind || kind === "owe" ? "open" : kind === "wpa-psk" || kind === "sae" ? "password" : "other";
        });
        return locks.length === 0 ? "" : locks.every(lock => lock === locks[0]) ? locks[0] : "other";
    }

    function find(key: string): var {
        for (const device of wifi) {
            const found = device.networks.values.filter(network => keyOf(device, network) === key);
            if (found.length > 0)
                return found.find(network => network.connected) ?? found.find(network => network.known) ?? found[0];
        }
        return null;
    }

    function setTrouble(key: string, trouble: string) {
        troubles = Object.assign({}, troubles, { [key]: trouble });
    }

    /*! Switches Wi-Fi. */
    function setWifi(on: bool) {
        Networking.wifiEnabled = on;
    }

    /*! Connects to the network \a key, with a password when there is one. */
    function connect(key: string, password: string) {
        setTrouble(key, "");
        const network = find(key);
        if (password !== "")
            network?.connectWithPsk(password);
        else
            network?.connect();
        watch.began = false;
        watch.rounds = 0;
        watch.key = network ? key : "";
    }

    function disconnect(key: string) {
        watch.key = "";
        const network = find(key);
        // One that is only being connected is stopped at the device.
        if (network?.connected)
            network.disconnect();
        else if (network)
            wifi.find(device => keyOf(device, network) === key)?.disconnect();
    }

    /*! Forgets the network and its password. */
    function forget(key: string) {
        watch.key = "";
        setTrouble(key, "");
        find(key)?.forget();
    }

    // Quickshell tells of some failures only, and not when NetworkManager refuses at once.
    Timer {
        id: watch
        property string key
        property bool began: false
        property int rounds: 0
        running: key !== ""
        interval: 500
        repeat: true
        onTriggered: {
            const network = networks.find(key);
            rounds++;
            if (network?.stateChanging) {
                began = true;
            } else if (network?.connected) {
                key = "";
            } else if (began || rounds > 8) {
                if (!networks.troubles[key])
                    networks.setTrouble(key, qsTr("The connection failed."));
                key = "";
            }
        }
    }

    Instantiator {
        model: networks.wifi
        delegate: Instantiator {
            id: around
            required property var modelData
            readonly property Binding scan: Binding { target: around.modelData; property: "scannerEnabled"; value: networks.looking }
            model: modelData.networks
            delegate: Connections {
                required property var modelData
                target: modelData
                function onConnectionFailed(reason) {
                    networks.setTrouble(networks.keyOf(around.modelData, modelData),
                        reason === ConnectionFailReason.NoSecrets ? "password"
                            : reason === ConnectionFailReason.WifiNetworkLost ? qsTr("The network is gone.")
                            : reason === ConnectionFailReason.WifiAuthTimeout ? qsTr("The network did not answer in time.")
                            : qsTr("The connection failed."));
                }
            }
        }
    }
}
