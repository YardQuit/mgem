// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Settings
import Mgem.Toolkit

/*! Asks for the name of a layout, and again as long as it is one that cannot be. */
NameQuestion {
    /*! The settings, whose layouts have names already. */
    required property var layouts

    refuses: name => StripLayouts.refusal(layouts, name)
}
