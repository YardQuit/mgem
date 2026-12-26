// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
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
    readonly property string battery: !cell?.isLaptopBattery ? ""
        : (cell.state === UPowerDeviceState.Charging ? qsTr("Chg %1%") : qsTr("Bat %1%"))
            .arg(Math.round(cell.percentage * 100))

    /*! Whether Homeport, which the Drives window shows, is installed. */
    property bool hasHomeport: false

    readonly property var output: sound.output
    readonly property UPowerDevice cell: UPower.displayDevice

    function toggleMute() {
        if (output)
            sound.change(output.id, { muted: !output.muted });
    }

    /*! Makes it louder by so many steps of 5 percent, or softer. */
    function changeVolume(steps: real) {
        if (output)
            sound.change(output.id, { volume: output.volume + steps * 5 });
    }

    Process {
        command: ["sh", "-c", "command -v homeport"]
        running: true
        onExited: code => status.hasHomeport = code === 0
    }

    SystemClock { id: time; precision: SystemClock.Minutes }
    Sound { id: sound }
}
