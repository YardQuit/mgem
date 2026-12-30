// SPDX-License-Identifier: GPL-3.0-or-later
#include "Strip.hpp"
#include "Frame.hpp"

#include <hyprland/src/layout/algorithm/Algorithm.hpp>
#include <hyprland/src/layout/algorithm/tiled/scrolling/ScrollingAlgorithm.hpp>
#include <hyprland/src/layout/space/Space.hpp>
#include <hyprland/src/layout/target/Target.hpp>

#include <cmath>
#include <format>
#include <lua.hpp>

using Layout::Tiled::CScrollingAlgorithm;
using Layout::Tiled::SColumnData;

/// Returns the column that the window with an address, as Lua has it, stands in, or nullptr.
static SP<SColumnData> columnOf(const std::string& address) {
    for (const auto& window : Desktop::windowState()->windows()) {
        if (!validMapped(window) || std::format("0x{:x}", reinterpret_cast<uintptr_t>(window.get())) != address)
            continue;
        // For a window in a stack this is the target of the stack.
        const auto TARGET    = window->layoutTarget();
        const auto SPACE     = TARGET ? TARGET->space() : nullptr;
        const auto ALGORITHM = SPACE ? SPACE->algorithm() : nullptr;
        const auto STRIP     = ALGORITHM ? dynamic_cast<CScrollingAlgorithm*>(ALGORITHM->tiledAlgo().get()) : nullptr;
        const auto DATA      = STRIP ? STRIP->dataFor(TARGET) : nullptr;
        return DATA ? DATA->column.lock() : nullptr;
    }
    return nullptr;
}

static bool lay(const std::vector<std::pair<std::string, float>>& widths, const std::string& seen, bool stay) {
    const auto SEEN  = columnOf(seen);
    const auto STRIP = SEEN ? SEEN->scrollingData.lock() : nullptr;
    if (!STRIP)
        return false;
    for (const auto& [address, width] : widths) {
        const auto COLUMN = columnOf(address);
        if (COLUMN && COLUMN->scrollingData.lock() == STRIP)
            COLUMN->setColumnWidth(width);
    }
    if (!stay)
        STRIP->controller->setOffset(0);
    STRIP->fitCol(SEEN);
    STRIP->recalculate();
    return true;
}

/// What Lua calls. Its own errors would leave the function without tidying up, so what does not fit is passed over.
static int layStrip(lua_State* lua) {
    std::vector<std::pair<std::string, float>> widths;
    if (lua_istable(lua, 1)) {
        lua_pushnil(lua);
        while (lua_next(lua, 1)) {
            const auto WIDTH = lua_tonumber(lua, -1);
            // Hyprland makes no column narrower.
            if (lua_type(lua, -2) == LUA_TSTRING && std::isfinite(WIDTH) && WIDTH >= 0.05 && WIDTH <= 1)
                widths.emplace_back(lua_tostring(lua, -2), WIDTH);
            lua_pop(lua, 1);
        }
    }
    const char* const SEEN = lua_type(lua, 2) == LUA_TSTRING ? lua_tostring(lua, 2) : "";
    lua_pushboolean(lua, lay(widths, SEEN, lua_toboolean(lua, 3)));
    return 1;
}

void Strip::start() {
    HyprlandAPI::addLuaFunction(g_state->handle, "mgem_frame", "lay_strip", layStrip);
}
