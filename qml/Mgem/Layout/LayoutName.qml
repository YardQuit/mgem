// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Files
import Mgem.Settings
import Mgem.Toolkit

/*! Asks for the name of a layout, and again as long as it is one that cannot be. */
NameQuestion {
    /*! The settings, whose layouts have names already. */
    required property var layouts

    refuses: name => StripLayouts.named(layouts, name) ? qsTr("There is a layout \"%1\" already.").arg(Listing.shown(name))
        : StripLayouts.isName(name) ? ""
        : qsTr("A name has up to 60 letters, some of them to be seen, and does not begin with a dash.")
}
