// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Keys
import "PromptRules.js" as Rules

/*! What the Control Panel shows in place of its pages while the prompt is put on another computer, or taken away. */
ComputerSteps {
    id: steps

    /*! Whether it is to be taken away. */
    property bool remove: false

    title: qsTr("Control Panel")
    ask: (request, then) => keeper.ask(request, then)
    busy: keeper.busy
    errand: ({ prompt: remove ? "remove" : "put" })
    says: Rules.steps(remove)
    onActed: {
        stop();
        gone();
    }
    Component.onCompleted: begin()

    Keeper { id: keeper; script: "ssh.py" }
}
