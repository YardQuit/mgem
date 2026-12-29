// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io
import "NameRules.js" as Rules

/*! Changes the name of the computer, through systemd. An administrator's password may be asked for. */
Process {
    id: naming

    readonly property bool busy: running
    /*! Why the last change did not happen, or empty. */
    property string trouble

    /*! The change has come to its end, with \l trouble or without. */
    signal answered

    /*! Gives the computer this name, unless it is none or something is on its way. */
    function set(name: string) {
        if (busy || !Rules.isValid(name))
            return;
        trouble = "";
        // This is the name in use too, from then on. The "pretty" one, for people, stays as it is.
        exec(["hostnamectl", "--static", "set-hostname", name]);
    }

    // It would wait 25 seconds only, and a person may be looking for the password. Its errors are read in English.
    environment: ({ LC_ALL: "C.UTF-8", SYSTEMD_BUS_TIMEOUT: "300" })
    stderr: StdioCollector { id: errors }
    onExited: code => {
        trouble = code === 0 ? "" : Rules.reason(errors.text);
        answered();
    }
}
