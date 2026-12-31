// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

/// How the windows of a strip stand. Hyprland's own messages change only the column of the window in use, one step at a
/// time, so the keyboard would go from window to window, programs would be told of sizes that they do not keep, and
/// nothing could be done where the keyboard is held by a menu or the lock.
namespace Strip {

/// Gives Hyprland's Lua the function hl.plugin.mgem_frame.arrange_strip(columns, seen, stay). `columns` lists all of a
/// strip from left to right, each with its `width`, as a part of the screen, and its windows from top to bottom, each a
/// list of its address and its part of the height: { { width = 0.4, { "0x1", 0.6 }, { "0x2", 0.4 } } }. A width or a
/// height that is left out stays as it is. The strip then shows the window with the address `seen`: from its start, or
/// with `stay` from where it is. No other window gets the keyboard and no other workspace comes into view. Returns
/// whether it was done. It is not where `seen` stands in no strip, or where `columns` do not have each window of it
/// once.
void start();

}
