// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "Listing.js" as Listing

/*! Opens files in the programs the system has for them, but starts no programs. */
Scope {
    id: root

    /*! The item is a folder, to be shown by whoever asked. */
    signal folderOpened(uri: string)
    /*! The item was not opened. \a reason is a sentence. */
    signal refused(reason: string)
    /*! The system did not open the file, perhaps since it knows no program for it. */
    signal failed(uri: string)

    /*! Opens an item, as Listing.parse returns it. */
    function open(item: var) {
        if (item.folder)
            folderOpened(item.uri);
        else if (item.type === "inode/symlink")
            refused("What this link points to is gone.");
        else if (!item.readable)
            refused("You have no permission to read this file.");
        else if (Listing.isProgram(item.type, item.executable))
            refuseProgram();
        else
            checker.createObject(root, { uri: item.uri });
    }

    function refuseProgram() {
        refused("This file may be a program. Programs are not started from here.");
    }

    // The name may say one thing and the contents another. The system opens a file
    // by its contents, so those are looked at first.
    Component {
        id: checker

        Process {
            id: check
            required property string uri
            property int left: 2

            function part() {
                if (--left > 0)
                    return;
                if (Listing.mayOpen(answer.text))
                    opener.createObject(root, { uri: uri });
                else
                    root.refuseProgram();
                destroy();
            }

            command: Listing.checkCommand(uri)
            running: true
            stdout: StdioCollector { id: answer; onStreamFinished: check.part() }
            onExited: part()
        }
    }

    Component {
        id: opener

        Process {
            id: opening
            required property string uri
            command: Listing.openCommand(uri)
            running: true
            onExited: code => {
                if (code !== 0)
                    root.failed(uri);
                opening.destroy();
            }
        }
    }
}
