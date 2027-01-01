// SPDX-License-Identifier: GPL-3.0-or-later
// What the Firewall window knows, without the window, for tests/system.sh later. Each of its functions is called by
// "quickshell ipc". The Firewall itself is no public part of its module, so system.sh gives it a copy where it is.
import Quickshell
import Quickshell.Io
import Mgem.Firewall

ShellRoot {
    Firewall { id: firewall }

    IpcHandler {
        target: "firewall"

        function allow(value: string): void { firewall.allow(value, true); }
        function usual(zone: string): void { firewall.setUsual(zone); }
        function network(zone: string): void { firewall.setZone(zone, firewall.network); }
        function read(): void { firewall.read(); }
        function later(): void { firewall.readLater(); }
        function clear(): void { firewall.trouble = ""; }

        /* The zone, whether it is known what holds after a restart, and what is said of http. Or that it is busy. */
        function state(): string {
            return firewall.busy || firewall.items.length === 0 ? "busy" : [firewall.zone, firewall.laterKnown,
                firewall.items.find(item => item.name === "http").detail].join("|");
        }
        function trouble(): string { return firewall.trouble; }
    }
}
