// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

/*! Where the computer's power comes from, and how it weighs speed against using less of it. */
Scope {
    id: power

    /*! Whether the profiles are wanted. The service for them is not asked before. */
    property bool whole: false

    /*! Whether it runs on its battery. A name that begins with "on" is taken for that of a handler. */
    readonly property bool unplugged: UPower.onBattery
    /*!
        The battery of a laptop, or null: its charge in \c percent, whether it is \c charging,
        and the \c seconds until it is full or empty, 0 while that is not known.
    */
    readonly property var battery: {
        const cell = UPower.displayDevice;
        if (!cell?.isLaptopBattery)
            return null;
        const charging = cell.state === UPowerDeviceState.Charging;
        return {
            percent: Math.round(cell.percentage * 100),
            charging: charging,
            seconds: charging ? cell.timeToFull : cell.timeToEmpty
        };
    }

    /*! The profiles there are, of "saver", "balanced" and "performance". Empty without a service for them. */
    readonly property var profiles: !service.found ? []
        : PowerProfiles.hasPerformanceProfile ? ["saver", "balanced", "performance"] : ["saver", "balanced"]
    /*! The profile in use, or empty. */
    readonly property string profile: !service.found ? "" : names[PowerProfiles.profile] ?? ""

    readonly property var names: ({
        [PowerProfile.PowerSaver]: "saver",
        [PowerProfile.Balanced]: "balanced",
        [PowerProfile.Performance]: "performance"
    })

    /*! Changes to another of the \l profiles. */
    function use(name: string) {
        if (profiles.includes(name))
            PowerProfiles.profile = Number(Object.keys(names).find(key => names[key] === name));
    }

    // Quickshell says "balanced" also where there is no such service.
    Process {
        id: service
        property bool found: false
        command: ["busctl", "--system", "get-property", "org.freedesktop.UPower.PowerProfiles",
            "/org/freedesktop/UPower/PowerProfiles", "org.freedesktop.UPower.PowerProfiles", "ActiveProfile"]
        running: power.whole
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onExited: code => found = code === 0
    }
}
