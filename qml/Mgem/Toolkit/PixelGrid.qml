// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

/*!
    Places lines and edges on whole screen pixels, also where the screen's scale
    is a fraction such as 1.25.
*/
QtObject {
    /*! Screen pixels to one unit of length. */
    property real ratio: 1
    /*! Thickness of a thin line: the most whole pixels that fit in one unit, and at least one. */
    readonly property real line: Math.max(1, Math.floor(ratio)) / ratio

    /*! Returns the length or position nearest to \a value that falls on a whole pixel. */
    function snap(value: real): real {
        return Math.round(value * ratio) / ratio;
    }
}
