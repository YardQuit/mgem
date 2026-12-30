// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit

/*! Asks for the name of a layout, and again as long as it is one that cannot be. */
Question {
    id: question

    /*! The settings, whose layouts have names already. */
    required property var layouts
    /*! What is asked. */
    property string words

    /*! A name was given, which no layout has. */
    signal named(name: string)

    // What was wrong with the name that was typed.
    property string problem

    /*! Shows the question with a \a name to begin with. */
    function ask(name: string) {
        problem = "";
        askFor(name, name.length);
    }

    typing: true
    text: (problem ? problem + "\n\n" : "") + words
    onAnswered: {
        const name = entry.trim();
        problem = StripLayouts.named(layouts, name) ? qsTr("There is a layout \"%1\" already.").arg(Listing.shown(name))
            : StripLayouts.isName(name) ? ""
            : qsTr("A name has up to 60 letters, some of them to be seen, and does not begin with a dash.");
        if (problem === "")
            named(name);
        else
            Qt.callLater(() => askFor(name, name.length));
    }
}
