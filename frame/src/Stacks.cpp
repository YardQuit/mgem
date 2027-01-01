// SPDX-License-Identifier: GPL-3.0-or-later
#include "Stacks.hpp"
#include "Frame.hpp"
#include "Opened.hpp"

#include <lua.hpp>

OPEN(FocusWindow, Desktop::CFocusState, m_focusWindow);

/// What Lua calls as hl.plugin.mgem_frame.stack_behind(address, other, place): puts a window in the stack of another,
/// at a place counted from 1, behind the one in front. Hyprland shows a window that it adds, hides the one before, and
/// takes the keyboard from what it hides. A key that is held then stops repeating. So it is not to know meanwhile who
/// has the keyboard. A window that has the keyboard itself hands it on to the one in front. It is kept out of a stack
/// on another workspace then, as the screen would follow. Returns whether it was done: a lock or a rule can keep it out
/// too.
static int stackBehind(lua_State* lua) {
    const auto WINDOW = lua_type(lua, 1) == LUA_TSTRING ? windowAt(lua_tostring(lua, 1)) : nullptr;
    const auto OTHER  = lua_type(lua, 2) == LUA_TSTRING ? windowAt(lua_tostring(lua, 2)) : nullptr;
    const auto GROUP  = OTHER ? OTHER->grouping().group() : nullptr;
    const auto PLACE  = lua_isinteger(lua, 3) ? lua_tointeger(lua, 3) : 0;
    auto&      used   = Desktop::focusState().get()->*member(FocusWindow{});
    const bool FITS   = WINDOW && GROUP && !WINDOW->grouping().group() && !GROUP->denied() && PLACE >= 1 &&
        (used != WINDOW || WINDOW->m_workspace == OTHER->m_workspace) &&
        static_cast<size_t>(PLACE) <= GROUP->size() + 1 && WINDOW->grouping().canBeGroupedInto(GROUP);
    if (FITS) {
        const auto FRONT = GROUP->current();
        const bool KEEPS = used == FRONT;
        if (KEEPS)
            used.reset();
        GROUP->add(WINDOW, PLACE - 1);
        GROUP->setCurrent(FRONT);
        if (KEEPS)
            used = FRONT;
        // It was drawn as one without the keyboard for that moment.
        FRONT->m_ruleApplicator->propertiesChanged(Desktop::Rule::RULE_PROP_FOCUS);
        FRONT->presentation().refreshValues();
    }
    lua_pushboolean(lua, FITS);
    return 1;
}

void Stacks::start() {
    HyprlandAPI::addLuaFunction(g_state->handle, "mgem_frame", "stack_behind", stackBehind);
}
