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
import Mgem.Shell

ShellRoot {
    Settings { id: config }

    HyprlandLook {
        values: config.values
        colours: config.colours
    }

    ProgramsLook {
        values: config.values
        colours: config.colours
    }

    Modes { id: workspaceModes }

    MenuBars {
        settings: config
        modes: workspaceModes
        onAboutRequested: about.visible = true
        onLogoutRequested: logout.visible = true
    }

    Variants {
        model: Quickshell.screens

        DesktopWindow {
            required property ShellScreen modelData
            screen: modelData
            settings: config
            onTold: (title, text) => {
                message.title = title;
                message.text = text;
                message.visible = true;
            }
        }
    }

    Question {
        id: message
        cancellable: false
    }

    Question {
        id: about
        title: qsTr("About MGEM")
        text: qsTr("MGEM, the Modern Graphics Environment Manager.\n\n"
            + "Free software under the GNU General Public License, version 3 or later.")
        cancellable: false
    }

    Question {
        id: logout
        title: qsTr("Log out")
        text: qsTr("Log out now? Programs are closed, and what is not saved in them is lost.")
        answer: qsTr("Log out")
        onAnswered: workspaceModes.logOut()
    }

    // Each function returns "ok", or why it cannot be done.
    IpcHandler {
        target: "mode"

        function get(): string {
            return workspaceModes.current;
        }

        function set(name: string): string {
            if (!ModeRules.isMode(name))
                return `There is no mode "${name}".`;
            workspaceModes.set(name, workspaceModes.workspace);
            return "ok";
        }

        function toggleTitles(): string {
            const setting = ModeRules.titleSetting(workspaceModes.current);
            if (setting === "")
                return "Windows on a desktop always have title bars.";
            return config.save({ [setting]: !config.values[setting] }) || "ok";
        }
    }

    IpcHandler {
        target: "settings"

        function setTheme(id: string): string {
            return Look.isThemeId(id) ? config.save({ theme: id }) || "ok" : "That is no name of a theme.";
        }

        function setDark(dark: bool): string {
            return config.save({ dark: dark }) || "ok";
        }

        // An empty path stands for no wallpaper.
        function setWallpaper(path: string): string {
            return config.save({ wallpaper: path }) || "ok";
        }

        function setWallpaperToned(toned: bool): string {
            return config.save({ wallpaperToned: toned }) || "ok";
        }
    }
}
