// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell.Io
import "HelperRules.js" as Rules

/*!
    A process that is asked for things and tells of them in lines of JSON. When it ends it is started again. After more
    than five ends in ten minutes that takes ten minutes. One that says more than \l most letters in a second is ended.
*/
Process {
    id: helper

    /*! What it is for, as it stands in the journal, such as "notices". */
    required property string purpose
    property int most: 2000000

    /*! It has said a line. */
    signal told(line: string)
    /*! It has ended, and what it said before no longer holds. */
    signal ended

    // The start of a line that is not whole yet, and how much came since when.
    property string rest
    property int came: 0
    property double since: 0
    // When it has ended.
    property var ends: []

    /*! Asks for something, an object. Nothing is asked of one that does not run. */
    function ask(wish: var) {
        if (running)
            write(JSON.stringify(wish) + "\n");
    }

    /*! Ends it, to be started again, for a reason such as "does not answer". */
    function fail(why: string) {
        console.warn(`The helper for ${purpose} ${why}`);
        rest = "";
        helper.signal(9);
    }

    function hear(data: string) {
        const now = Date.now();
        if (now - since > 1000) {
            since = now;
            came = 0;
        }
        came += data.length;
        const lines = (rest + data).split("\n");
        rest = lines.pop();
        if (came > most || rest.length > most) {
            fail("says too much");
            return;
        }
        for (const line of lines)
            told(line);
    }

    running: true
    stdinEnabled: true
    // As it comes, since a line could be of any length.
    stdout: SplitParser { splitMarker: ""; onRead: data => helper.hear(data) }
    stderr: SplitParser { onRead: line => console.warn(line.slice(0, 500)) }
    onExited: {
        rest = "";
        ended();
        ends = Rules.remembered(ends, Date.now());
        pause.interval = Rules.pauseAfter(ends);
        pause.start();
        if (pause.interval > 1000)
            console.warn(`The helper for ${purpose} stays away for ten minutes`);
    }

    readonly property Timer pause: Timer { onTriggered: helper.running = true }
}
