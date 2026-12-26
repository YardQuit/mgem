// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import Mgem.Toolkit

/*! A thin line between two groups of settings on a page. */
Rectangle {
    required property Page page
    width: page.width
    height: page.pixels.line
    color: Theme.ink
    opacity: 0.25
}
