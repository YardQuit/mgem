// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower

/*! What the computer has to tell in the menu bar. A text is empty when there is nothing to tell. */
Scope {
    id: status

    readonly property string clock: {
        const locale = Qt.locale();
        return time.date.toLocaleString(locale, "ddd d MMM") + "  "
            + time.date.toLocaleTimeString(locale, Locale.ShortFormat);
    }
    readonly property string volume: !sound ? "" : sound.muted ? qsTr("Mute")
        : qsTr("Vol %1%").arg(Math.round(sound.volume * 100))
    readonly property string battery: !cell?.isLaptopBattery ? ""
        : (cell.state === UPowerDeviceState.Charging ? qsTr("Chg %1%") : qsTr("Bat %1%"))
            .arg(Math.round(cell.percentage * 100))

    /*! Whether Homeport, which the Drives window shows, is installed. */
    property bool hasHomeport: false

    readonly property PwNodeAudio sound: Pipewire.defaultAudioSink?.ready ? Pipewire.defaultAudioSink.audio : null
    readonly property UPowerDevice cell: UPower.displayDevice

    function toggleMute() {
        if (sound)
            sound.muted = !sound.muted;
    }

    /*! Makes it louder by so many steps of 5 percent, or softer. */
    function changeVolume(steps: real) {
        if (sound)
            sound.volume = Math.max(0, Math.min(1, sound.volume + steps * 0.05));
    }

    Process {
        command: ["sh", "-c", "command -v homeport"]
        running: true
        onExited: code => status.hasHomeport = code === 0
    }

    SystemClock { id: time; precision: SystemClock.Minutes }
    PwObjectTracker { objects: [Pipewire.defaultAudioSink] }
}
