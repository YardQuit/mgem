// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell

/*!
    Where the person's settings are, and what MGEM makes from them. In a session that has the usual settings, which
    bin/mgem-session starts after two that failed, both are an empty folder that goes with it. So nothing that is
    changed there reaches the person's own files.
*/
QtObject {
    /*! The folder of this session alone, or empty. */
    readonly property string usual: Quickshell.env("MGEM_USUAL") || ""
    /*! The one with settings.json, shortcuts.json and screens.json. */
    readonly property string config: usual || (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/mgem"
    /*! The one with the files made from them. */
    readonly property string state: usual || (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/mgem"
    /*! The one with what the person has made or kept. Also used with the usual settings, as none of it is one. */
    readonly property string data: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/mgem"
    /*! The one with the themes of the person's own. */
    readonly property string themes: usual || data + "/themes"
}
