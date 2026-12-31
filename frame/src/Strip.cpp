// SPDX-License-Identifier: GPL-3.0-or-later
#include "Strip.hpp"
#include "Frame.hpp"

#include <hyprland/src/layout/algorithm/Algorithm.hpp>
#include <hyprland/src/layout/algorithm/tiled/scrolling/ScrollingAlgorithm.hpp>
#include <hyprland/src/layout/space/Space.hpp>
#include <hyprland/src/layout/target/Target.hpp>

#include <algorithm>
#include <cmath>
#include <lua.hpp>
#include <numeric>
#include <optional>
#include <unordered_set>

using Layout::Tiled::CScrollingAlgorithm;
using Layout::Tiled::SScrollingData;
using Layout::Tiled::SScrollingTargetData;

/// One window of a strip as it is wished: its address, as Lua has it, and its part of the height of its column.
struct Row {
    std::string          address;
    std::optional<float> height;
};
/// A column as it is wished: its part of the width of the screen, and its windows from top to bottom.
struct Column {
    std::optional<float> width;
    std::vector<Row>     rows;
};

/// Returns what the strip has of the window with an address, or nullptr. For a window in a stack that is the stack.
static SP<SScrollingTargetData> dataOf(const std::string& address) {
    const auto WINDOW    = windowAt(address);
    const auto TARGET    = WINDOW ? WINDOW->layoutTarget() : nullptr;
    const auto SPACE     = TARGET ? TARGET->space() : nullptr;
    const auto ALGORITHM = SPACE ? SPACE->algorithm() : nullptr;
    const auto STRIP     = ALGORITHM ? dynamic_cast<CScrollingAlgorithm*>(ALGORITHM->tiledAlgo().get()) : nullptr;
    return STRIP ? STRIP->dataFor(TARGET) : nullptr;
}

/// Returns the windows of some columns as a strip has them, or nothing unless each window of it is there once.
static std::vector<std::vector<SP<SScrollingTargetData>>> found(const std::vector<Column>& columns,
                                                                const SScrollingData&      strip) {
    std::vector<std::vector<SP<SScrollingTargetData>>> all;
    std::unordered_set<SScrollingTargetData*>          seen;
    for (const auto& column : columns) {
        auto& windows = all.emplace_back();
        for (const auto& row : column.rows) {
            const auto DATA   = dataOf(row.address);
            const auto COLUMN = DATA ? DATA->column.lock() : nullptr;
            if (!COLUMN || COLUMN->scrollingData.lock().get() != &strip || !seen.insert(DATA.get()).second)
                return {};
            windows.push_back(DATA);
        }
        if (windows.empty())
            return {};
    }
    size_t count = 0;
    for (const auto& column : strip.columns)
        count += column->targetDatas.size();
    return count == seen.size() ? all : std::vector<std::vector<SP<SScrollingTargetData>>>{};
}

static bool arrange(const std::vector<Column>& columns, const std::string& seen, bool stay) {
    const auto SEEN  = dataOf(seen);
    const auto FROM  = SEEN ? SEEN->column.lock() : nullptr;
    const auto STRIP = FROM ? FROM->scrollingData.lock() : nullptr;
    if (!STRIP)
        return false;
    const auto WINDOWS = found(columns, *STRIP);
    if (WINDOWS.empty())
        return false;

    // What is not wished stays, so it is read before anything moves.
    std::vector<float>              widths;
    std::vector<std::vector<float>> heights;
    for (size_t at = 0; at < WINDOWS.size(); ++at) {
        widths.push_back(columns[at].width.value_or(WINDOWS[at][0]->column->getColumnWidth()));
        auto& parts = heights.emplace_back();
        for (size_t row = 0; row < WINDOWS[at].size(); ++row) {
            const auto& WINDOW = WINDOWS[at][row];
            parts.push_back(columns[at].rows[row].height.value_or(WINDOW->column->getTargetSize(WINDOW)));
        }
        const float WHOLE = std::accumulate(parts.begin(), parts.end(), 0.F);
        for (auto& part : parts)
            part /= WHOLE;
    }

    const double OFFSET = STRIP->controller->getOffset();
    const bool   STANDS = std::ranges::equal(STRIP->columns, WINDOWS, [](const auto& column, const auto& windows) {
        return column->targetDatas == windows;
    });
    if (!STANDS) {
        for (const auto& windows : WINDOWS) {
            const auto MADE = STRIP->add(std::optional<float>{});
            for (const auto& data : windows) {
                const auto OLD  = data->column.lock();
                const bool LAST = OLD->lastFocusedTarget.lock() == data;
                // This takes a column that has become empty away.
                OLD->remove(data->target.lock());
                MADE->add(data);
                if (LAST || data == SEEN)
                    MADE->lastFocusedTarget = data;
            }
        }
    }
    for (size_t at = 0; at < WINDOWS.size(); ++at) {
        const auto& COLUMN = STRIP->columns[at];
        COLUMN->setColumnWidth(widths[at]);
        for (size_t row = 0; row < heights[at].size(); ++row)
            COLUMN->setTargetSize(row, heights[at][row]);
    }
    STRIP->controller->setOffset(stay ? OFFSET : 0);
    STRIP->fitCol(SEEN->column.lock());
    STRIP->recalculate();
    return true;
}

/// Returns the number at the top of Lua's stack, a part of the screen, and takes it off. Hyprland makes no window
/// smaller than \p least.
static std::optional<float> takePart(lua_State* lua, double least) {
    const auto PART = lua_type(lua, -1) == LUA_TNUMBER ? lua_tonumber(lua, -1) : -1;
    lua_pop(lua, 1);
    return std::isfinite(PART) && PART >= least && PART <= 1 ? std::optional<float>{PART} : std::nullopt;
}

/// What Lua calls. Its own errors would leave the function without tidying up, so what does not fit is passed over.
static int arrangeStrip(lua_State* lua) {
    std::vector<Column> columns;
    for (int at = 1; lua_istable(lua, 1) && lua_rawgeti(lua, 1, at) == LUA_TTABLE; ++at) {
        lua_pushliteral(lua, "width");
        lua_rawget(lua, -2);
        Column column{takePart(lua, 0.05), {}};
        for (int row = 1; lua_rawgeti(lua, -1, row) == LUA_TTABLE; ++row) {
            const bool NAMED = lua_rawgeti(lua, -1, 1) == LUA_TSTRING;
            const std::string ADDRESS = NAMED ? lua_tostring(lua, -1) : "";
            lua_pop(lua, 1);
            lua_rawgeti(lua, -1, 2);
            column.rows.push_back({ADDRESS, takePart(lua, 0.1)});
            lua_pop(lua, 1);
        }
        // What ended the rows, and the column.
        lua_pop(lua, 2);
        columns.push_back(column);
    }
    const char* const SEEN = lua_type(lua, 2) == LUA_TSTRING ? lua_tostring(lua, 2) : "";
    lua_pushboolean(lua, arrange(columns, SEEN, lua_toboolean(lua, 3)));
    return 1;
}

void Strip::start() {
    HyprlandAPI::addLuaFunction(g_state->handle, "mgem_frame", "arrange_strip", arrangeStrip);
}
