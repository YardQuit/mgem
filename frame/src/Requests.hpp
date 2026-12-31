// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

// What a program may get when it asks for full screen by itself, for fullscreen.lua. Hyprland settles this when a
// window opens and has nothing to change it later.
namespace Requests {
    /// Adds the window rule "mgem_frame:stays" and what Lua calls. Needs g_state and its handle.
    void start();
    void stop();
}
