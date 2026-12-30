// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

/// Widths of the windows in a strip. Hyprland's own messages change only the column of the window in use, so the
/// keyboard would go from window to window, and nothing could be done where it is held by a menu or the lock.
namespace Strip {

/// Gives Hyprland's Lua the function hl.plugin.mgem_frame.lay_strip(widths, seen, stay). `widths` has a width for the
/// column of each window that is to get another, as a part of the screen, by the address of the window. The strip then
/// shows the window with the address `seen`: from its start, or with `stay` from where it is. No other window gets the
/// keyboard and no other workspace comes into view. Returns whether `seen` stands in a strip; if not, nothing is done.
void start();

}
