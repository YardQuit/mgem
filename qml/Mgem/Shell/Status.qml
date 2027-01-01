// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Bluetooth
import Mgem.Network
import Mgem.Power
import Mgem.Programs
import Mgem.Region
import Mgem.Settings
import Mgem.Sound
import Mgem.Vpn

/*! What the computer has to tell in the menu bar. A text is empty when there is nothing to tell. */
Scope {
    id: status

    /*! The settings, as Look.settings returns them. */
    required property var values

    readonly property string clock: Format.clock(time.date, values)
    /*! How loud the output is, in percent. Empty when it is muted, which \l volumeIcon shows. */
    readonly property string volume: !output || output.muted ? "" : qsTr("%1%").arg(Math.round(output.volume))
    /*! The icon that stands before it, or empty without an output. */
    readonly property string volumeIcon: !output ? "" : output.muted ? "audio-volume-muted"
        : output.volume > 50 ? "audio-volume-high" : "audio-volume-low"
    readonly property string battery: !power.battery ? ""
        : (power.battery.charging ? qsTr("Chg %1%") : qsTr("Bat %1%")).arg(power.battery.percent)

    /*! Says that a VPN is up. */
    readonly property string vpn: tunnels.up ? qsTr("VPN") : ""

    /*! Whether the computer is on its way to sleep. */
    property bool sleeping: false

    /*! Bluetooth, as BluetoothStatus has it. */
    readonly property alias bluetooth: radio

    /*! The network, as NetworkStatus has it. */
    readonly property alias network: online

    /*! The programs that look after the computer, as Tools has them. */
    readonly property alias tools: looking.items

    readonly property var output: sound.output

    /*! Sets the \c volume or \c muted of the output. */
    function changeOutput(changes: var) {
        if (output)
            sound.change(output.id, changes);
    }

    function toggleMute() {
        changeOutput({ muted: !output?.muted });
    }

    /*! Makes it louder by so many steps of the wheel, or softer. */
    function changeVolume(steps: real) {
        changeOutput({ volume: (output?.volume ?? 0) + steps * values.volumeStep });
    }

    SystemClock {
        id: time
        precision: Format.everySecond(status.values) ? SystemClock.Seconds : SystemClock.Minutes
    }
    Sound { id: sound }
    Power { id: power }
    BluetoothStatus { id: radio; wanted: !Look.hides(status.values, "bluetooth"); sleeping: status.sleeping }
    Tools { id: looking }
    // Quickshell looks for NetworkManager once, when it is first asked, so it is not asked before that is there.
    NetworkStatus { id: online; wanted: !Look.hides(status.values, "network") && tunnels.there }
    VpnWatch {
        id: tunnels
        awaited: !Look.hides(status.values, "network")
        wanted: !Look.hides(status.values, "vpn")
        following: online.following
        onChanged: online.read()
    }
}
