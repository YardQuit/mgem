// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QKeyEvent>
#include <ghostty/vt.h>

/** Fills in the library's key event with a key of Qt. The text has to last as long as the event is used. */
void describeKey(GhosttyKeyEvent event, const QKeyEvent& key, QByteArray& text);
