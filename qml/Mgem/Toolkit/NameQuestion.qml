// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*! Asks for a name, and again as long as it is one that cannot be. */
Question {
    id: question

    /*! What is asked. */
    property string words
    /*! Returns why a name cannot be, as a sentence, or an empty text. The name has no blanks around it. */
    property var refuses: name => ""

    /*! A name was given that can be, and perhaps the \a other answer with it. */
    signal named(name: string, other: bool)

    // What was wrong with the name that was typed.
    property string problem

    /*! Shows the question with a \a name to begin with. */
    function ask(name: string) {
        problem = "";
        askFor(name, name.length);
    }

    /*! Shows the question again with the \a name that was typed, and \a why it was not taken. */
    function again(name: string, why: string) {
        problem = why;
        // Not while the answer is still being given.
        Qt.callLater(() => askFor(name, name.length));
    }

    typing: true
    text: (problem ? problem + "\n\n" : "") + words
    onAnswered: take(false)
    onOthered: take(true)

    function take(other: bool) {
        const name = entry.trim();
        problem = refuses(name);
        if (problem === "")
            named(name, other);
        else
            again(name, problem);
    }
}
