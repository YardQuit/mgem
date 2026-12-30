// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Hyprland
import Mgem.Settings

/*!
    Saves the widths that the windows of a strip have as a new layout, after asking for its name. The strip then uses
    it.
*/
Scope {
    id: save

    required property Settings settings
    required property StripWidths strips

    /*! It was not done, with the reason. */
    signal failed(problem: string)

    /*! Begins with the strip on a workspace, by its name. */
    function ask(workspace: string) {
        strips.read(workspace);
    }

    Connections {
        target: save.strips
        function onTold(workspace: string, widths: var) {
            if (!widths) {
                save.failed(qsTr("No windows stand in a strip on this workspace."));
            } else if (save.settings.values.stripLayouts.length >= StripLayouts.most) {
                save.failed(qsTr("There are %1 layouts, which is the most. Delete one first.").arg(StripLayouts.most));
            } else {
                question.workspace = workspace;
                question.widths = widths;
                question.ask(StripLayouts.freeName(save.settings.values, qsTr("Layout"), 1));
            }
        }
    }

    NameQuestion {
        id: question
        property string workspace
        property var widths: []

        title: qsTr("Save this layout")
        layouts: save.settings.values
        words: qsTr("A name for the layout %1:").arg(widths.join("/") + "%")
        answer: qsTr("Save")
        onNamed: name => {
            const failure = save.settings.save(values => Object.assign(StripLayouts.added(values, name, widths),
                StripLayouts.using(values, workspace, name)));
            if (failure)
                save.failed(failure);
        }
    }
}
