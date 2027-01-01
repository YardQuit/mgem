// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import Mgem.Notices
import Mgem.Vpn
import "NetworkMenuRules.js" as Rules

/*!
    The network for the menu bar: its sign, and for the menu what there is and what can be done. While no menu is open
    it only hears what NetworkManager tells. What fails of what was asked for here is told in a notice.
*/
Scope {
    id: status

    /*! Whether the bar has the network at all. */
    property bool wanted: true
    /*! Whether a menu shows it: networks around are looked for then, and VPNs and addresses are read. */
    property bool looking: false

    /*! Whether there is NetworkManager. */
    readonly property bool present: wanted && (networks?.present ?? false)
    /*! The sign in the bar, as NetworkMenuRules.sign returns it, and empty when there is none. */
    readonly property string sign: !present ? "" : Rules.sign({
        cable: networks.wired.some(card => card.managed && card.connected),
        strength: networks.list.reduce((most, one) => one.connected ? Math.max(most, one.strength) : most, -1),
        connecting: networks.connecting, portal: networks.portal,
        hasWifi: networks.hasWifi, wifiOn: networks.wifiOn && networks.wifiFree
    })
    /*! What NetworkMenuRules.lines needs to know, but for what the menu holds itself. Null while no menu is open. */
    readonly property var facts: !present || !looking ? null : ({
        hasWifi: networks.hasWifi, wifiOn: networks.wifiOn, wifiFree: networks.wifiFree, list: networks.list,
        troubles: networks.troubles, links: networks.list.filter(one => one.connected),
        cables: networks.wired.filter(card => card.managed), vpns: status.vpns, addresses: status.addresses,
        portal: networks.portal, loginPage: status.loginPage, copied: status.copied
    })
    /*! Something about connections or addresses is to be heard of, from VpnWatch. */
    readonly property bool following: looking

    readonly property var networks: made.item

    // The VPNs, kept from the time before, so that an opening menu has them at once.
    property var vpns: []
    // The VPNs that are being brought up or down, by uuid the state that each is to reach: the helper stays until
    // they all have. And whether the helper is there.
    property var joining: ({})
    property bool asking: false
    // The names of what was asked to connect from here, by their keys, until it is connected or has failed: only
    // such a failure is told.
    property var asked: ({})
    property var addresses: ({ cards: {}, order: [] })
    property bool loginPage: false
    property string copied
    // Whether networks are still looked for. Without it one that is not known is gone before it can be connected.
    property bool scanning

    onLookingChanged: {
        if (looking) {
            copied = "";
            asking = true;
            scanning = true;
            read();
        } else {
            // After what was chosen, which closes the menu first.
            Qt.callLater(release);
        }
    }

    function release() {
        scanning = looking;
        if (!looking && Object.keys(joining).length === 0)
            asking = false;
    }
    onJoiningChanged: release()

    /*! Reads the addresses anew, for when something has changed. */
    function read() {
        if (!looking)
            return;
        // Set while it runs, this has it run once more afterwards.
        ip.running = true;
        if (networks?.portal)
            uri.running = true;
    }

    function notice(title: string, text: string) {
        Quickshell.execDetached(NoticeRules.sending(title, text,
            title === "VPN" ? "network-vpn" : "network-workgroup"));
    }

    function forget(key: string) {
        const rest = Object.assign({}, asked);
        delete rest[key];
        asked = rest;
    }

    function nameOf(key: string): string {
        return networks.wired.find(card => card.key === key)?.name ?? "";
    }

    function vpnName(uuid: string): string {
        return vpns.find(vpn => vpn.uuid === uuid)?.shown ?? "";
    }

    // The windows that take over, with what was chosen. It is an argument and is read by no shell.
    function open(program: string, chosen: string) {
        Quickshell.execDetached(chosen === "" ? [program] : [program, chosen]);
    }

    /*! Does what a line of the menu says in its \c does. */
    function act(does: var) {
        const key = does.key ?? "", uuid = does.uuid ?? "";
        if (does.what === "connect") {
            // A Wi-Fi network is told of by what its line said.
            asked = Object.assign({}, asked, { [key]: does.name ?? nameOf(key) });
            networks.connect(key, "");
        } else if (does.what === "disconnect") {
            forget(key);
            networks.disconnect(key);
        } else if (does.what === "choose") {
            open("mgem-network", key);
        } else if (does.what === "network") {
            open("mgem-network", "");
        } else if (does.what === "radio") {
            networks.setWifi(does.on);
        } else if (does.what === "vpnUp" || does.what === "vpnDown") {
            vpn(uuid, does.what === "vpnUp");
        } else if (does.what === "vpnChoose") {
            open("mgem-vpn", uuid);
        } else if (does.what === "vpnWindow") {
            open("mgem-vpn", "");
        } else if (does.what === "copy") {
            Quickshell.clipboardText = does.text;
            copied = does.text;
        } else if (does.what === "login") {
            Quickshell.execDetached(["gio", "open", Rules.loginAddress]);
        }
    }

    function vpn(uuid: string, up: bool) {
        asking = true;
        joining = Object.assign({}, joining, { [uuid]: up ? "up" : "down" });
        patience.restart();
        helper.item.ask(up ? "connect" : "disconnect", { uuid: uuid }, answer => {
            if (!answer.problem)
                return;
            notice("VPN", Rules.told(vpnName(uuid), VpnRules.refusal(answer, Listing.shown)));
            joining = Rules.onTheWay(joining, vpns, uuid);
        });
    }

    // Longer than NetworkManager waits for a server.
    Timer { id: patience; interval: 90000; onTriggered: status.joining = ({}) }

    LazyLoader {
        id: made
        active: status.wanted
        Networks {
            looking: status.scanning
            onFailed: key => {
                if (!(key in status.asked))
                    return;
                const trouble = troubles[key];
                status.notice(qsTr("Network"), Rules.told(status.asked[key],
                    trouble === "password" ? qsTr("The password was not accepted.") : trouble));
                status.forget(key);
            }
            onJoined: key => status.forget(key)
            onPortalChanged: status.read()
        }
    }

    LazyLoader {
        id: helper
        active: status.asking
        Vpns {
            onListChanged: {
                if (!known)
                    return;
                status.vpns = list;
                status.joining = Rules.onTheWay(status.joining, list, "");
            }
            onFailed: (uuid, reason) => {
                status.notice("VPN", Rules.told(status.vpnName(uuid), VpnRules.failure(reason)));
                status.joining = Rules.onTheWay(status.joining, list, uuid);
            }
            // The window is where passwords are typed. It asks for itself.
            onQuestionChanged: {
                if (!question)
                    return;
                const uuid = question.uuid;
                ask("answer", { text: null }, () => {});
                status.joining = Rules.onTheWay(status.joining, list, uuid);
                status.open("mgem-vpn", uuid);
            }
        }
    }

    // A fixed command, with nothing from outside in it.
    Process {
        id: ip
        command: ["timeout", "10", "sh", "-c",
            "ip -j address show; ip -j route show default; ip -j -6 route show default"]
        stdout: StdioCollector { onStreamFinished: status.addresses = Rules.addresses(text) }
    }

    Process {
        id: uri
        command: ["timeout", "10", "busctl", "--system", "get-property", "org.freedesktop.NetworkManager",
            "/org/freedesktop/NetworkManager", "org.freedesktop.NetworkManager", "ConnectivityCheckUri"]
        stdout: StdioCollector {
            onStreamFinished: status.loginPage = Rules.offersLogin(text)
        }
    }
}
