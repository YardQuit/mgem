// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Launcher
import Mgem.Settings

/*!
    Saves how the windows of a strip stand as a new layout, after asking for its name, and with the other answer their
    programs too, those that are known by the class of a window. The strip then uses it.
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
                question.programs = classes.map(one => save.programs.idOf(one));
                question.ask(StripLayouts.freeName(save.settings.values, qsTr("Layout"), 1));
            }
        }
    }

    LayoutName {
        id: question
        property string workspace
        property var layout: ({ widths: [] })
        property var programs: []

        title: qsTr("Save this layout")
        layouts: save.settings.values
        words: qsTr("A name for the layout %1:").arg(StripLayouts.described(layout))
        answer: qsTr("Save")
        other: programs.some(one => one !== "") ? qsTr("Save with programs") : ""
        onNamed: (name, withPrograms) => {
            const failure = save.settings.save(values => Object.assign(
                StripLayouts.added(values, name, withPrograms ? StripLayouts.filled(layout, programs) : layout),
                StripLayouts.using(values, workspace, name)));
            if (failure)
                save.failed(failure);
        }
    }
}
