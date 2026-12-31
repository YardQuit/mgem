// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Settings
import "Palettes.js" as Palettes

/*! The colours that the person has kept, in palettes, for all programs that show them. */
Item {
    id: kept

    /*! The palettes, as Palettes.js has them. */
    property var palettes: Palettes.read(file.text()).palettes

    /*!
        Changes the palettes and saves them: \a change returns the new ones from those it is given, as another program
        can have saved some a moment ago. Returns why it cannot, or an empty text.
    */
    function save(change: var): string {
        file.reload();
        const found = Palettes.read(file.text());
        if (found.broken)
            return qsTr("%1 has a mistake in it and is left as it is.").arg(file.path);
        file.problem = "";
        file.setText(Palettes.written(change(found.palettes)));
        file.reload();
        palettes = Palettes.read(file.text()).palettes;
        return file.problem;
    }

    Folders { id: folders }

    WatchedFile {
        id: file
        property string problem
        place: folders.data + "/colours.json"
        onChanged: kept.palettes = Palettes.read(text()).palettes
        onSaveFailed: problem = qsTr("The colours could not be saved.")
    }
}
