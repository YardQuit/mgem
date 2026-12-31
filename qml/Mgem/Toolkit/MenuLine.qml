// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    A choice of a menu whose lines are worked out as it is shown, such as one in which a menu takes the place of
    another. \l told says what it is: its \c text, whether it is \c checked, \c off, a \c line, has \c more or
    \c stays, leads \c back, what it does, \c run, and what its own menu does, \c ask.
*/
MenuItem {
    property var told: null

    text: told?.text ?? ""
    keys: told?.keys ?? ""
    checked: told?.checked ?? false
    enabled: told !== null && !told.off
    line: told?.line ?? false
    more: told?.more ?? false
    back: told?.back ?? false
    stays: told?.stays ?? false
    onTriggered: told?.run?.()
    onMoreRequested: told?.ask?.()
}
