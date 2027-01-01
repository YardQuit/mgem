// SPDX-License-Identifier: GPL-3.0-or-later
//
// H, J, K and L as the arrows, as in vi. Whatever goes by the arrows takes them with arrow(), in one line:
// "const key = ViKeys.arrow(event) || event.key". A PickList that is not searched by typing says "vi: true".
.pragma library

/**
 * Returns the arrow, a Qt.Key value, that a key event of h, j, k or l stands for, or 0 for any other and with Shift,
 * Control or Alt. It is told by the letter that the keyboard layout gives.
 */
function arrow(event) {
    if (event.modifiers & (Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier))
        return 0;
    const arrows = { h: Qt.Key_Left, j: Qt.Key_Down, k: Qt.Key_Up, l: Qt.Key_Right };
    return arrows[event.text.toLowerCase()] ?? 0;
}
