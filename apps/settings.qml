// SPDX-License-Identifier: GPL-3.0-or-later
// Reads and changes the settings for "mgem settings", "get", "set" and "unset", which say what in MGEM_ASK, MGEM_NAME,
// MGEM_VALUE and MGEM_FORM. It needs no screen and no session. bin/mgem has one of these at a time change the file.
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Settings

ShellRoot {
    Settings { id: settings }

    // Once the settings have been read.
    Component.onCompleted: Qt.callLater(answer)

    function answer() {
        const asked = name => Quickshell.env(name) ?? "";
        // Nothing is answered from a file that is there and is not read.
        const found = settings.barred
            ? { out: [], errors: [Listing.spelled(settings.refusal("", {}))], failed: true, changes: null }
            : Command.answer({ command: asked("MGEM_ASK"), name: asked("MGEM_NAME"), value: asked("MGEM_VALUE"),
                form: asked("MGEM_FORM") }, settings.snapshot());
        const problem = found.changes ? settings.save(found.changes) : "";
        if (problem !== "")
            found.errors.push(Listing.spelled(problem));
        for (const line of found.out)
            console.info("mgem-out " + line);
        for (const line of found.errors)
            console.info("mgem-err " + line);
        console.info(`mgem-done ${found.failed || problem !== "" ? 1 : 0}`);
        Qt.quit();
    }
}
