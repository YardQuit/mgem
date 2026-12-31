// SPDX-License-Identifier: GPL-3.0-or-later
#include "Requests.hpp"
#include "Frame.hpp"

#include <algorithm>
#include <lua.hpp>

/// Whether the window stays on its workspace when its program names a screen for the full screen. Without this Hyprland
/// takes it to the workspace in view there, even if that screen is its own.
static Desktop::Rule::CWindowRuleEffectContainer::storageType s_staysRule = 0;

static void follow(const PHLWINDOW& window) {
    const auto& RULES = *window->m_ruleApplicator;
    const auto  RULE  = RULES.m_otherProps.props.find(s_staysRule);
    const bool  STAYS = RULE != RULES.m_otherProps.props.end() && truthy(RULE->second->effect);
    auto        kept  = window->fullscreenPolicy().requestSuppression();
    // A person's own rule about it holds too.
    kept.fullscreenOutput = STAYS || std::ranges::contains(RULES.static_.suppressEvent, "fullscreenoutput");
    window->fullscreenPolicy().setRequestSuppression(kept);
}

/// What Lua calls as hl.plugin.mgem_frame.left_fullscreen(address), when the program in the window with this address has
/// left the full screen that it had within its frame. Some ask for full size right after, since Hyprland tells all
/// that they have it. It passes over one such wish where a window leaves the whole screen, and now does so here too.
static int leftFullscreen(lua_State* lua) {
    if (const auto WINDOW = lua_type(lua, 1) == LUA_TSTRING ? windowAt(lua_tostring(lua, 1)) : nullptr)
        WINDOW->fullscreenPolicy().expectMaximizeEcho();
    return 0;
}

void Requests::start() {
    s_staysRule = Desktop::Rule::windowEffects()->registerEffect("mgem_frame:stays");
    g_state->listeners.push_back(Event::bus()->m_events.window.updateRules.listen([](PHLWINDOW window) { follow(window); }));
    HyprlandAPI::addLuaFunction(g_state->handle, "mgem_frame", "left_fullscreen", leftFullscreen);
}

void Requests::stop() {
    Desktop::Rule::windowEffects()->unregisterEffect(s_staysRule);
}
