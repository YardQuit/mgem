// SPDX-License-Identifier: GPL-3.0-or-later
//
// mgem-frame puts MGEM's window frame on the windows of other programs. Its settings are under
// plugin.mgem_frame, and the window rule "mgem_frame:form" gives a window its form: none, full,
// slim, thin or accessory. A program that draws its own frame gets none, unless the window rule
// "mgem_frame:always" is true for it. With the rule "mgem_frame:stays" a window stays where it is when its program asks
// for full screen on a screen that it names.
//
// The windows of a stack, a group of Hyprland's, share one title whoever draws their own. With the
// form none it is a low strip with a line for each. stacks.lua has it put a window in a stack behind the one in front.
//
// It also gives the windows of a strip their widths, and all windows what makes them stand out from each other, for
// modes.lua.
//
// Began as hyprbars, whose licence is in LICENSE.hyprbars.
#include "Depth.hpp"
#include "Drawing.hpp"
#include "Frame.hpp"
#include "Mouse.hpp"
#include "Requests.hpp"
#include "Stacks.hpp"
#include "Strip.hpp"

#include <lua.hpp>

static void addFrame(const PHLWINDOW& window) {
    if (!validMapped(window) || frameOf(window))
        return;
    auto frame = makeShared<Frame>(window);
    g_state->frames.emplace_back(frame);
    const WP<Frame> KEPT = frame;
    HyprlandAPI::addWindowDecoration(g_state->handle, window, std::move(frame));
    if (KEPT)
        KEPT->refresh();
    // After the frame, whose room it is around.
    auto depth = makeShared<Depth>(window);
    g_state->depths.emplace_back(depth);
    HyprlandAPI::addWindowDecoration(g_state->handle, window, std::move(depth));
}

/// Has the frame of a window look again at what concerns it.
static void refresh(const PHLWINDOW& window) {
    if (const auto FRAME = window ? frameOf(window) : nullptr)
        FRAME->refresh();
}

static void damage(const PHLWINDOW& window) {
    if (const auto FRAME = window ? frameOf(window) : nullptr)
        FRAME->damageEntire();
}

/// What Lua calls as hl.plugin.mgem_frame.draws(address): whether the window with this address gets its frame from
/// here, and not from its program. For the size of a window with its frame.
static int draws(lua_State* lua) {
    const auto WINDOW = lua_type(lua, 1) == LUA_TSTRING ? windowAt(lua_tostring(lua, 1)) : nullptr;
    const auto FRAME  = WINDOW ? frameOf(WINDOW) : nullptr;
    lua_pushboolean(lua, FRAME && FRAME->wanted());
    return 1;
}

/// What Lua calls as hl.plugin.mgem_frame.around(address): how much there is around what the program draws, of the frame
/// and Hyprland's line together: at the left, above, at the right and below, in units of length. Shadows do not count.
static int around(lua_State* lua) {
    const auto WINDOW  = lua_type(lua, 1) == LUA_TSTRING ? windowAt(lua_tostring(lua, 1)) : nullptr;
    const auto EXTENTS = WINDOW ? WINDOW->getFullWindowReservedArea() : SBoxExtents{};
    for (const double side : {EXTENTS.topLeft.x, EXTENTS.topLeft.y, EXTENTS.bottomRight.x, EXTENTS.bottomRight.y})
        lua_pushnumber(lua, side);
    return 4;
}

static void listen() {
    auto& events = Event::bus()->m_events;
    auto& kept   = g_state->listeners;
    kept.push_back(events.window.open.listen([](PHLWINDOW window) { addFrame(window); }));
    kept.push_back(events.window.destroy.listen([](PHLWINDOWREF) {
        std::erase_if(g_state->frames, [](const auto& frame) { return frame.expired(); });
        std::erase_if(g_state->depths, [](const auto& depth) { return depth.expired(); });
    }));
    kept.push_back(events.window.updateRules.listen([](PHLWINDOW window) {
        refresh(window);
        damage(window); // Whether the name may be seen is a rule too.
    }));
    kept.push_back(events.window.floating.listen([](PHLWINDOW window) { refresh(window); }));
    kept.push_back(events.window.fullscreen.listen([](PHLWINDOW window) { refresh(window); }));
    kept.push_back(events.window.title.listen([](PHLWINDOW window) { damage(window); }));
    kept.push_back(events.window.active.listen([before = PHLWINDOWREF{}](PHLWINDOW window, Desktop::eFocusReason) mutable {
        damage(before.lock());
        damage(window);
        before = window;
    }));
    kept.push_back(events.config.reloaded.listen([] {
        Drawing::forget();
        for (const auto& frame : g_state->frames) {
            if (!frame)
                continue;
            frame->forgetName();
            frame->refresh();
            frame->damageEntire();
        }
    }));
}

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    // It reads Hyprland's memory by the layout of the headers it was built with.
    if (std::string{__hyprland_api_get_hash()} != __hyprland_api_get_client_hash())
        throw std::runtime_error("mgem-frame was built for another version of Hyprland");

    g_state           = makeUnique<Shared>();
    g_state->handle   = handle;
    g_state->formRule = Desktop::Rule::windowEffects()->registerEffect("mgem_frame:form");
    g_state->alwaysRule = Desktop::Rule::windowEffects()->registerEffect("mgem_frame:always");

    using namespace Config::Values;
    g_state->paper    = makeShared<CColorValue>("plugin:mgem_frame:paper", "Background of the frame", 0xfffafafa);
    g_state->ink      = makeShared<CColorValue>("plugin:mgem_frame:ink", "Lines, marks and the name", 0xff000000);
    g_state->dim      = makeShared<CColorValue>("plugin:mgem_frame:dim", "The name of a window that is not in use", 0xff737373);
    const auto FILL = [](const char* name, const char* inkName, const char* description) {
        return Fill{makeShared<CColorValue>(name, description, 0x00000000),
                    makeShared<CColorValue>(inkName, "What is drawn on it", 0x00000000)};
    };
    g_state->stackActive = FILL("plugin:mgem_frame:stack_active", "plugin:mgem_frame:stack_active_ink",
                                "Title of a stack, the part of the window in front; clear for the usual look");
    g_state->stackOther  = FILL("plugin:mgem_frame:stack_other", "plugin:mgem_frame:stack_other_ink",
                                "The same, the parts of the other windows");
    g_state->font     = makeShared<CStringValue>("plugin:mgem_frame:font", "Font of the name", "Cascadia Mono NF");
    g_state->fontSize = makeShared<CIntValue>("plugin:mgem_frame:font_size", "Size of the name", 14, SIntValueOptions{.min = 6, .max = 64});
    // The usual ones are "lines" and "ink" of qml/Mgem/Toolkit/Titles.js, which says what the text means.
    g_state->title = makeUnique<TitleStyle>("plugin:mgem_frame:title",
                                            "Style of the active window's title, where windows float",
                                            "paper ink ink: line 0 0, line 4 0, line 8 0, line 12 0");
    g_state->tiledTitle = makeUnique<TitleStyle>("plugin:mgem_frame:tiled_title", "The same where windows are laid out",
                                                 "ink paper ink:");
    for (const SP<IValue>& value : std::initializer_list<SP<IValue>>{
             g_state->paper, g_state->ink, g_state->dim, g_state->font, g_state->fontSize,
             g_state->stackActive.back, g_state->stackActive.ink, g_state->stackOther.back, g_state->stackOther.ink,
             g_state->title->setting(), g_state->tiledTitle->setting()})
        HyprlandAPI::addConfigValueV2(handle, value);

    listen();
    Mouse::start();
    Requests::start();
    Stacks::start();
    Strip::start();
    Depth::start();
    HyprlandAPI::addLuaFunction(handle, "mgem_frame", "draws", draws);
    HyprlandAPI::addLuaFunction(handle, "mgem_frame", "around", around);
    for (const auto& window : Desktop::windowState()->windows())
        addFrame(window);
    return {"mgem-frame", "MGEM's window frame on other programs", "MGEM", "0.1"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    Mouse::stop();
    Requests::stop();
    Depth::stop();
    g_state->listeners.clear();
    g_pHyprRenderer->context().m_pass.removeAllOfType("MgemFrameElement");
    g_pHyprRenderer->context().m_pass.removeAllOfType("MgemGapElement");
    // Taken off here and not left to Hyprland, since they read g_state while they go.
    for (const auto& frame : std::vector{g_state->frames}) {
        if (frame)
            HyprlandAPI::removeWindowDecoration(g_state->handle, frame.get());
    }
    for (const auto& depth : std::vector{g_state->depths}) {
        if (depth)
            HyprlandAPI::removeWindowDecoration(g_state->handle, depth.get());
    }
    Drawing::forget();
    Desktop::Rule::windowEffects()->unregisterEffect(g_state->formRule);
    Desktop::Rule::windowEffects()->unregisterEffect(g_state->alwaysRule);
    g_state.reset();
}
