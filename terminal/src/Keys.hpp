// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QKeyEvent>
#include <ghostty/vt.h>

/**
 * Fills in the library's key event with a key of Qt. Plain is the sign it gives without Shift, or 0 when that is not
 * known. The text has to last as long as the event is used.
 */
void describeKey(GhosttyKeyEvent event, const QKeyEvent& key, char32_t plain, QByteArray& text);

/** Returns the modifiers as the library has them. */
GhosttyMods toMods(Qt::KeyboardModifiers held);
