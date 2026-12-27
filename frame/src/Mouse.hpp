// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

/// What the mouse does with the frames: close, fill the screen, move and change size.
namespace Mouse {

/// Begins to listen to the mouse. The listeners end with g_state.
void start();

/// Lets go of what is held, before the plugin goes.
void stop();

}
