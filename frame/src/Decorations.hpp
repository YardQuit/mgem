// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "Hyprland.hpp"

/// Whether a program leaves the frame of this window to the desktop. One that can only draw its
/// own does not, and must not get a second one. Of X11 it knows only menus and the like.
bool leavesFrameToUs(const PHLWINDOW& window);

/// Whether a program of X11 has said that it draws the frame of this window by itself. Asks the
/// X server and waits for the answer, so it is for once per window and not for each picture.
bool drawsOwnOverX11(const PHLWINDOW& window);
