// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

// What stacks.lua cannot do by itself with the windows of a stack.
namespace Stacks {
    /// Adds what Lua calls. Needs g_state and its handle.
    void start();
}
