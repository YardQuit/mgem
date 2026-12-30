// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Quickshell
import Mgem.Files
import Mgem.Settings
import Mgem.System
import "NoticeRules.js" as Rules

/*!
    What programs have to tell, in mgem-shell. mgem-keep-notices, a process of its own, takes the notices from the
    programs, checks and keeps them. This passes on what the person has chosen and what it says.
*/
Scope {
    id: keeper

    /*! The settings, as Look.settings returns them. */
    required property var values
    /*! Whether programs send their notices here. Another program can do this in place of MGEM. */
    property bool serving: false
    /*! How many are not read. */
    property int unread: 0
    /*! The newest of these, as NoticeRules.notice returns them. */
    property var latest: []

    /*!
        A \a notice \a comes on the screen, or, without that, is like this now if it is there. One that is \a passing is
        kept nowhere else.
    */
    signal shown(notice: var, comes: bool, passing: bool)
    /*! The one with this \a id is not to be on the screen any longer. */
    signal gone(id: real)

    readonly property string rules: JSON.stringify({ do: "rules", quiet: values.notDisturbed,
        programs: values.notices })
    onRulesChanged: service.item?.ask(JSON.parse(rules))

    /*! Asks for something, by what keeper.go knows. A \a notice, if it is about one, is meant as it is here. */
    function ask(what: string, notice: var, action = 0) {
        service.item?.ask(Rules.wishFor(what, notice, action));
    }

    function take(told: var) {
        if (told.serving !== undefined)
            serving = told.serving;
        else if (told.unread !== undefined) {
            unread = told.unread;
            latest = told.latest;
        } else if (told.show)
            shown(told.show, told.comes, told.passing);
        else if (told.gone !== undefined)
            told.gone.forEach(id => gone(id));
    }

    AppNames {}

    LazyLoader {
        id: service
        // After three crashes in a row all that shows what other programs say is left out.
        active: Quickshell.env("MGEM_SHELL_PLAIN") !== "1"

        Helper {
            purpose: "notices"
            // Quickshell kills what it has started when it ends itself. The shell between them takes that, and the
            // helper sees its input end and writes down what came last.
            command: ["sh", "-c", '"$@"; exit $?', "sh", "/usr/libexec/mgem-keep-notices",
                (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/mgem/notices.json",
                NoticeLook.folder, Listing.pathOf(Qt.resolvedUrl("../Pictures/icons.py").toString())]
            onStarted: ask(JSON.parse(keeper.rules))
            onTold: line => keeper.take(Rules.told(line))
            onEnded: {
                keeper.serving = false;
                keeper.unread = 0;
                keeper.latest = [];
            }
        }
    }
}
