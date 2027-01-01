// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Settings

/*!
    Saves how the windows of a strip stand as a new layout, after asking for its name, and with the other answer their
    programs too, those that are known by the class of a window. A stack stays one. The strip then uses it.
*/
Scope {
    id: save

    required property Settings settings
    required property StripWidths strips
    required property ProgramList programs

    /*! It was not done, with the reason. */
    signal failed(problem: string)

    /*! Begins with the strip on a workspace, by its name. */
    function ask(workspace: string) {
        strips.read(workspace);
    }

    // Returns what is said of the stacks in a layout, where `programs` has what is known of those in each window.
    function stackWords(layout: var, programs: var): string {
        const stacks = StripLayouts.windowsOf(layout)
            .map((one, window) => ({ name: one.name, stack: programs[window] })).filter(one => one.stack.programs);
        if (stacks.length > 2)
            return qsTr("%1 places are stacks").arg(stacks.length);
        return stacks.map(({ name, stack }) => {
            const front = save.programs.known(stack.programs[stack.front])?.name;
            const words = qsTr("Place %1 is a stack of %2").arg(name).arg(stack.programs.length);
            return front ? qsTr("%1, with %2 in front").arg(words).arg(front) : words;
        }).join(". ");
    }

    Connections {
        target: save.strips
        function onTold(workspace: string, layout: var, classes: var) {
            if (!layout) {
                save.failed(qsTr("No windows stand in a strip on this workspace."));
            } else if (save.settings.values.stripLayouts.length >= StripLayouts.most) {
                save.failed(qsTr("There are %1 layouts, which is the most. Delete one first.").arg(StripLayouts.most));
            } else {
                question.workspace = workspace;
                question.layout = layout;
                question.programs = classes.map(one => !one.programs ? save.programs.idOf(one)
                    : { programs: one.programs.map(name => save.programs.idOf(name)), front: one.front });
                question.stacks = save.stackWords(layout, question.programs);
                question.ask(StripLayouts.freeName(save.settings.values, qsTr("Layout"), 1));
            }
        }
    }

    LayoutName {
        id: question
        property string workspace
        property var layout: ({ widths: [] })
        property var programs: []
        property string stacks

        title: qsTr("Save this layout")
        layouts: save.settings.values
        words: stacks === "" ? qsTr("A name for the layout %1:").arg(StripLayouts.described(layout))
            : qsTr("A name for the layout %1. %2:").arg(StripLayouts.described(layout)).arg(stacks)
        answer: qsTr("Save")
        other: StripLayouts.starts(StripLayouts.filled(layout, programs)) ? qsTr("Save with programs") : ""
        onNamed: (name, withPrograms) => {
            const failure = save.settings.save(values => Object.assign(
                StripLayouts.added(values, name, withPrograms ? StripLayouts.filled(layout, programs) : layout),
                StripLayouts.using(values, workspace, name)));
            if (failure)
                save.failed(failure);
        }
    }
}
