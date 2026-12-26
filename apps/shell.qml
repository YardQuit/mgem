//@ pragma AppId mgem-shell
// SPDX-License-Identifier: GPL-3.0-or-later
// The part of MGEM that runs as long as the session. bin/mgem-shell starts it, and
// bin/mgem asks it for things.
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Hyprland
import Mgem.Programs
import Mgem.Settings

ShellRoot {
    Settings { id: settings }

    HyprlandLook {
        values: settings.values
        colours: settings.colours
    }

    ProgramsLook {
        values: settings.values
        colours: settings.colours
    }

    Modes { id: modes }

    // Each function returns "ok", or why it cannot be done.
    IpcHandler {
        target: "mode"

        function get(): string {
            return modes.current;
        }

        function set(name: string): string {
            if (!ModeRules.isMode(name))
                return `There is no mode "${name}".`;
            modes.set(name);
            return "ok";
        }

        function toggleTitles(): string {
            const setting = ModeRules.titleSetting(modes.current);
            if (setting === "")
                return "Windows on a desktop always have title bars.";
            return settings.save({ [setting]: !settings.values[setting] }) || "ok";
        }
    }

    IpcHandler {
        target: "settings"

        function setTheme(id: string): string {
            return Look.isThemeId(id) ? settings.save({ theme: id }) || "ok" : "That is no name of a theme.";
        }

        function setDark(dark: bool): string {
            return settings.save({ dark: dark }) || "ok";
        }
    }
}
