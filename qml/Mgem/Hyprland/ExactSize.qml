// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Mgem.Settings

/*! Gives a window an exact size in the pixels of the screen, as hyprland/sizes.lua does it, and tells what it got. */
Scope {
    id: exact

    /*! Whether something is being done, and nothing else can be asked for. */
    readonly property bool busy: ask.running || settling.running

    /*!
        What was \a found of the window, as sizes.of in hyprland/sizes.lua has it, or null when there is none. After
        \l give, \a said tells in words what came of the size, and \a done whether the window has it.
    */
    signal told(found: var, said: string, done: bool)

    property string window
    property bool framed
    property var wished: null

    /*! Looks at a window, by its address, or with an empty one at that in use. */
    function look(address: string, withFrame: bool) {
        begin(address, withFrame, null);
        read();
    }

    /*! Gives the window a \a size, a list of width and height, of its contents or with its frame. */
    function give(address: string, size: var, withFrame: bool) {
        begin(address, withFrame, size);
        run(`mgem.sizes.set(${named()}, ${size[0]}, ${size[1]}, ${withFrame})`);
    }

    /*! Puts the window back to where it was before it got a size. */
    function back(address: string, withFrame: bool) {
        begin(address, withFrame, null);
        run(`mgem.sizes.back(${named()})`);
    }

    function begin(address: string, withFrame: bool, size: var) {
        window = address;
        framed = withFrame;
        wished = size;
    }

    /*! Returns the title of the window with this address. */
    function titleOf(address: string): string {
        return Hyprland.toplevels.values.find(window => "0x" + window.address === address)?.title ?? "";
    }

    // The window as Lua is told of it.
    function named(): string {
        return /^0x[0-9a-f]+$/.test(window) ? `"address:${window}"` : "nil";
    }

    function read() {
        run(`mgem.sizes.of(${[named(), framed].concat(wished ?? []).join(", ")})`);
    }

    function run(code: string) {
        ask.command = ["hyprctl", "repl", "return " + code];
        ask.running = true;
    }

    // Says what came of the size that was wished for.
    function outcome(found: var): string {
        const got = WindowSizes.spoken([found.width, found.height]), asked = WindowSizes.spoken(wished);
        const parts = [];
        if (found.width !== found.nearest[0] || found.height !== found.nearest[1])
            parts.push(qsTr("The program does not take %1. The window is %2 now.").arg(asked).arg(got));
        else if (got !== asked)
            parts.push(qsTr("At a scale of %1 no window is %2. The nearest is %3, which it is now.")
                .arg(Number(found.scale.toFixed(2))).arg(asked).arg(got));
        else
            parts.push((framed ? qsTr("The window is %1 with its frame now.") : qsTr("The content is %1 now.")).arg(got));
        return parts.concat(beyond(found) || []).join(" ");
    }

    /*! Returns a sentence when what was \a found of a window is too large for the screen, or an empty text. */
    function beyond(found: var): string {
        if (found.width <= found.most[0] && found.height <= found.most[1])
            return "";
        const unseen = qsTr("The screen has room for %1, so a part of it is not seen.")
            .arg(WindowSizes.spoken(found.most));
        // Hyprland draws no more of a window for a recording than its screen has pixels.
        return found.width <= found.screen[0] && found.height <= found.screen[1] ? unseen
            : unseen + " " + qsTr("In a recording of the window it is black there.");
    }

    Process {
        id: ask
        stdout: StdioCollector { id: answer }
        onExited: {
            // What changes a window answers with its address. The program then needs a moment.
            const address = /^0x[0-9a-f]+$/m.exec(answer.text)?.[0];
            if (address) {
                exact.window = address;
                settling.start();
                return;
            }
            let found = null;
            try {
                found = JSON.parse(answer.text);
            } catch (error) {
                console.warn("Hyprland does not tell the size of a window: " + answer.text.trim());
            }
            const wished = exact.wished;
            exact.told(found, found && wished ? exact.outcome(found) : "",
                found !== null && wished !== null && found.width === wished[0] && found.height === wished[1]);
        }
    }

    Timer { id: settling; interval: 500; onTriggered: exact.read() }
}
