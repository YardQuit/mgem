// SPDX-License-Identifier: GPL-3.0-or-later
import QtCore
import QtQuick
import Quickshell
import Quickshell.Io
import Mgem.Files
import "ProgramRules.js" as ProgramRules

/*!
    The pictures of programs, which are read in a sandbox by a helper: their .desktop files can name anything. A picture
    that was read before is there again soon after the start.
*/
Scope {
    id: pictures

    /*! The icons to have pictures of, each by its name in the icon theme or its whole path. */
    property var wanted: []
    /*!
        The addresses of the pictures, as a Map by the name or path of the icon. One that is not read yet or cannot be
        is left out.
    */
    property var found: new Map()

    readonly property string folder: Listing.pathOf(
        StandardPaths.writableLocation(StandardPaths.GenericCacheLocation).toString()) + "/mgem/programs"

    onWantedChanged: {
        helper.running = false;
        if (wanted.length > 0)
            helper.running = true;
    }

    Process {
        id: helper

        // What this one was asked for, and what it has told since that was last shown.
        property var asked: []
        property var told: new Map()

        function show() {
            pictures.found = new Map([...pictures.found, ...told]);
            told = new Map();
        }

        command: ["/usr/bin/python3", "-I", "-X", "utf8",
            Listing.pathOf(Qt.resolvedUrl("../Pictures/icons.py").toString()), pictures.folder, "all"]
        stdinEnabled: true
        onStarted: {
            asked = pictures.wanted;
            write(JSON.stringify(asked) + "\n");
        }
        stdout: SplitParser {
            onRead: line => {
                const [place, name] = ProgramRules.pictureIn(line);
                if (!name || !helper.asked[place])
                    return;
                helper.told.set(helper.asked[place], Listing.uriOf(pictures.folder + "/" + name));
                // Many come at once.
                Qt.callLater(helper.show);
            }
        }
        stderr: SplitParser { onRead: line => console.warn("Pictures of programs: " + line.slice(0, 500)) }
    }
}
