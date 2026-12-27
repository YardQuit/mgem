// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Power
import Mgem.Programs
import Mgem.Sound

/*! What the computer has to tell in the menu bar. A text is empty when there is nothing to tell. */
Scope {
    id: status

    readonly property string clock: {
        const locale = Qt.locale();
        return time.date.toLocaleString(locale, "ddd d MMM") + "  "
            + time.date.toLocaleTimeString(locale, Locale.ShortFormat);
    }
    readonly property string volume: !output ? "" : output.muted ? qsTr("Mute")
        : qsTr("Vol %1%").arg(Math.round(output.volume))
    readonly property string battery: !power.battery ? ""
        : (power.battery.charging ? qsTr("Chg %1%") : qsTr("Bat %1%")).arg(power.battery.percent)

    /*! The programs that look after the computer, as Tools has them. */
    readonly property alias tools: looking.items

    readonly property var output: sound.output

    /*! By how many percent a step of the wheel changes the volume. */
    property int volumeStep: 2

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
        changeOutput({ volume: (output?.volume ?? 0) + steps * volumeStep });
    }

    SystemClock { id: time; precision: SystemClock.Minutes }
    Sound { id: sound }
    Power { id: power }
    Tools { id: looking }
}
