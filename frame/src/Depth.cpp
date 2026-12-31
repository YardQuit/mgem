// SPDX-License-Identifier: GPL-3.0-or-later
#include "Depth.hpp"
#include "Frame.hpp"
#include "Opened.hpp"

#include <hyprland/src/render/decorations/CHyprBorderDecoration.hpp>
#include <hyprland/src/render/decorations/CHyprDropShadowDecoration.hpp>
#include <hyprland/src/workspace/HLWorkspace.hpp>

#include <algorithm>
#include <cmath>
#include <lua.hpp>
#include <map>

OPEN(ShadowColour, CHyprDropShadowDecoration, m_gradient);
OPEN(BorderColour, CHyprBorderDecoration, m_gradient);

namespace {

/// The strengths of a workspace, from 0 to 1, and the width of the gap.
struct Strengths {
    float shadow = 0, others = 0, behind = 0;
    int   gap = 0;
};

/// By the name of the workspace. The one without a name is for those that are not here.
std::map<std::string, Strengths> s_strengths;
/// The window rule "mgem_frame:asks": a window that belongs to another waits for an answer. MGEM's own cannot say so.
Desktop::Rule::CWindowRuleEffectContainer::storageType s_asksRule = 0;
bool s_trueColours = false; ///< Whether nothing is dimmed for now, as a picture of the screen is taken.

/// Returns what holds on the workspace of a window, or nullptr as long as Lua has said nothing.
const Strengths* strengthsFor(const PHLWINDOW& window) {
    auto found = window->m_workspace ? s_strengths.find(window->m_workspace->addressableName()) : s_strengths.end();
    if (found == s_strengths.end())
        found = s_strengths.find("");
    return found == s_strengths.end() ? nullptr : &found->second;
}

bool asks(const PHLWINDOW& window) {
    const auto& RULES = window->m_ruleApplicator->m_otherProps.props;
    const auto  RULE  = RULES.find(s_asksRule);
    return window->backend().traits().modal || (RULE != RULES.end() && truthy(RULE->second->effect));
}

/// Returns the window that another belongs to, if that waits for an answer or not as `asking` says.
PHLWINDOW ownerOf(const PHLWINDOW& window, bool asking) {
    return validMapped(window) && asks(window) == asking ? window->backend().parent() : nullptr;
}

/// Returns the windows that another one asks something about.
std::vector<PHLWINDOW> askedAbout() {
    std::vector<PHLWINDOW> found;
    for (const auto& window : Desktop::windowState()->windows()) {
        if (auto owner = ownerOf(window, true))
            found.push_back(std::move(owner));
    }
    return found;
}

/// Whether a window is in use: it has the keyboard, or had it last on a workspace that is in view, as on another screen
/// or while a menu is open. The window that a palette belongs to is in use with it.
bool isInUse(const PHLWINDOW& window) {
    const auto WITH = [&](PHLWINDOW used) {
        // A program can have made a ring of its windows.
        for (int step = 0; used && step < 8; ++step) {
            if (used == window)
                return true;
            used = ownerOf(used, false);
        }
        return false;
    };
    const auto& WORKSPACE = window->m_workspace;
    return WITH(Desktop::focusState()->window())
        || (WORKSPACE && WORKSPACE->visible() && WITH(WORKSPACE->getLastFocusedWindow()));
}

Config::CGradientValueData shaded(Config::CGradientValueData colours, float light) {
    for (auto& colour : colours.m_colors)
        colour = CHyprColor{static_cast<float>(colour.r) * light, static_cast<float>(colour.g) * light,
                            static_cast<float>(colour.b) * light, static_cast<float>(colour.a)};
    colours.updateColorsOk();
    return colours;
}

/// Has all windows looked at once what happens now is over.
void soon() {
    if (g_state->depthsLater)
        return;
    g_state->depthsLater = g_pEventLoopManager->doLaterLock([] {
        // What went just before this can have taken the plugin out.
        if (!g_state)
            return;
        g_state->depthsLater.reset();
        const auto ASKED = askedAbout();
        for (const auto& depth : std::vector{g_state->depths}) {
            if (depth)
                depth->follow(ASKED);
        }
    });
}

/// What Lua calls as hl.plugin.mgem_frame.depth(workspace, shadow, others, behind, gap): the strength of the shadows on
/// the workspace with this name, that of the dimming of windows that are not in use and of the window that a dialog
/// belongs to, all in percent, and the width of the black gap. With "" it is for all other workspaces. The windows have
/// it with the rules of the workspace, which modes.lua sets after this.
int depth(lua_State* lua) {
    if (lua_type(lua, 1) != LUA_TSTRING)
        return 0;
    const auto NUMBER = [lua](int at, double most) {
        const double GIVEN = lua_tonumber(lua, at);
        return std::isfinite(GIVEN) ? std::clamp(GIVEN, 0.0, most) : 0.0;
    };
    const auto SHARE = [&](int at) { return static_cast<float>(NUMBER(at, 100) / 100); };
    s_strengths[lua_tostring(lua, 1)] = {SHARE(2), SHARE(3), SHARE(4), static_cast<int>(NUMBER(5, 32))};
    return 0;
}

/// What Lua calls as hl.plugin.mgem_frame.true_colours(on): whether nothing is dimmed for now, for a picture of the
/// screen. All windows have changed when it returns, so the next picture that is drawn has them as they are to be.
int trueColours(lua_State* lua) {
    s_trueColours = lua_toboolean(lua, 1);
    for (const auto& depth : std::vector{g_state->depths}) {
        if (depth)
            depth->updateState();
    }
    return 0;
}

/// The turn of a gap in what Hyprland draws, over the shadow and under the frame.
class GapElement : public IPassElement {
  public:
    GapElement(SP<Depth> depth, float alpha, const Render::SWindowRenderPresentation& presentation)
        : m_depth(std::move(depth)), m_alpha(alpha), m_presentation(presentation) {}

    std::vector<UP<IPassElement>> draw(Render::CRenderContext& ctx) override {
        m_depth->render(ctx, m_alpha, m_presentation);
        return {};
    }
    bool                needsLiveBlur(Render::CRenderContext&) override { return false; }
    bool                needsPrecomputeBlur(Render::CRenderContext&) override { return false; }
    std::optional<CBox> boundingBox(Render::CRenderContext& ctx) override {
        return m_depth->place(m_presentation, ctx.m_data.pMonitor.lock()).expand(1);
    }
    const char*      passName() override { return "MgemGapElement"; }
    ePassElementType type() override { return EK_CUSTOM; }

  private:
    SP<Depth>                         m_depth;
    float                             m_alpha;
    Render::SWindowRenderPresentation m_presentation;
};

/// Returns a window with its frame and Hyprland's line, in units of length on the monitor.
CBox framed(const PHLWINDOW& window, const Render::SWindowRenderPresentation& presentation, const PHLMONITOR& monitor) {
    return g_pDecorationPositioner->getBoxWithIncludedDecos(window).translate(
        presentation.workspaceOffset + presentation.floatingOffset - monitor->m_position);
}

}

Depth::Depth(PHLWINDOW window) : IHyprWindowDecoration(window) {}

void Depth::start() {
    s_strengths.clear();
    s_trueColours = false;
    s_asksRule    = Desktop::Rule::windowEffects()->registerEffect("mgem_frame:asks");
    HyprlandAPI::addLuaFunction(g_state->handle, "mgem_frame", "depth", ::depth);
    HyprlandAPI::addLuaFunction(g_state->handle, "mgem_frame", "true_colours", trueColours);

    // Which window is in use can change how a third is to look. When one comes, goes or floats, and when a workspace, a
    // rule or a dialog changes, Hyprland has the windows update themselves.
    g_state->listeners.push_back(
        Event::bus()->m_events.window.active.listen([](PHLWINDOW, Desktop::eFocusReason) { soon(); }));
}

void Depth::stop() {
    Desktop::Rule::windowEffects()->unregisterEffect(s_asksRule);
}

Depth::Look Depth::wanted(const std::vector<PHLWINDOW>& asked) const {
    const auto  WINDOW    = window();
    const auto* STRENGTHS = validMapped(WINDOW) ? strengthsFor(WINDOW) : nullptr;
    if (!STRENGTHS)
        return m_look;
    Look look{.shadow = STRENGTHS->shadow};
    // The menus of X11 are windows too.
    if (WINDOW->backend().traits().suggestsNoBorder)
        return look;
    // Windows in full screen and films have a rule for the first. A film whose program says nothing of what it shows
    // still keeps the screen lit.
    if (!s_trueColours && !WINDOW->m_ruleApplicator->noDim().valueOrDefault()
        && !g_pInputManager->isWindowInhibiting(WINDOW, false)) {
        if (STRENGTHS->behind > 0 && std::ranges::contains(asked, WINDOW))
            look.dim = STRENGTHS->behind;
        else if (!isInUse(WINDOW))
            look.dim = STRENGTHS->others;
    }
    if (WINDOW->isFloating() && WINDOW->m_ruleApplicator->decorate().valueOrDefault())
        look.gap = STRENGTHS->gap;
    return look;
}

void Depth::updateState() {
    apply(wanted(askedAbout()));
}

void Depth::follow(const std::vector<PHLWINDOW>& asked) {
    if (const Look LOOK = wanted(asked); LOOK != m_look)
        apply(LOOK);
}

void Depth::apply(const Look& look) {
    const auto WINDOW = window();
    if (!validMapped(WINDOW) || !strengthsFor(WINDOW))
        return;
    auto& presentation = WINDOW->presentation();
    if (s_trueColours)
        presentation.warpDimPercent(look.dim);
    else
        presentation.setDimPercent(look.dim);

    // Both begin from the colours that Hyprland has for the window. It dims only what the program draws.
    if (const auto SHADOW = dynamicPointerCast<CHyprDropShadowDecoration>(presentation.decoration(DECORATION_SHADOW))) {
        SHADOW->updateState();
        if (!WINDOW->backend().traits().suggestsNoBorder)
            ((*SHADOW).*member(ShadowColour{}))
                .setTarget(Config::CGradientValueData{CHyprColor{0.F, 0.F, 0.F, look.shadow}}, false);
    }
    if (const auto BORDER = dynamicPointerCast<CHyprBorderDecoration>(presentation.decoration(DECORATION_BORDER))) {
        BORDER->updateState();
        auto& colour = (*BORDER).*member(BorderColour{});
        if (look.dim > 0)
            colour.setTarget(shaded(colour.renderState().current, 1 - look.dim), false);
    }

    if (look == m_look)
        return;
    const bool MOVED = look.gap != m_look.gap;
    // A gap that goes is still in the box that is drawn anew.
    if (MOVED)
        g_pHyprRenderer->damageWindow(WINDOW);
    m_look = look;
    if (MOVED)
        g_pDecorationPositioner->repositionDeco(this);
    g_pHyprRenderer->damageWindow(WINDOW);
}

SDecorationPositioningInfo Depth::getPositioningInfo() {
    SDecorationPositioningInfo info;
    info.policy = DECORATION_POSITION_ABSOLUTE;
    info.edges  = DECORATION_EDGE_TOP | DECORATION_EDGE_BOTTOM | DECORATION_EDGE_LEFT | DECORATION_EDGE_RIGHT;
    if (m_look.gap > 0) {
        // From the program's own box on, so what there is of a frame is added.
        const auto     WINDOW = window();
        const Vector2D GAP{static_cast<double>(m_look.gap), static_cast<double>(m_look.gap)};
        const auto     FRAME = WINDOW->getFullWindowReservedArea();
        info.desiredExtents  = {FRAME.topLeft + GAP, FRAME.bottomRight + GAP};
    }
    return info;
}

CBox Depth::place(const Render::SWindowRenderPresentation& presentation, const PHLMONITOR& monitor) const {
    const auto WINDOW = window();
    return validMapped(WINDOW) && monitor ? framed(WINDOW, presentation, monitor).expand(m_look.gap) : CBox{};
}

void Depth::draw(Render::CRenderContext& ctx, PHLMONITOR, const float& alpha,
                 const Render::SWindowRenderPresentation& presentation) {
    // No event tells that a program begins to keep the screen lit, but a film that begins is drawn.
    if (const auto NOW = Time::steadyNow(); NOW - m_asked > std::chrono::milliseconds(250)) {
        m_asked = NOW;
        if (wanted(askedAbout()) != m_look)
            soon();
    }
    if (m_look.gap > 0)
        Render::IHyprRenderer::addPassElement(
            ctx, makeUnique<GapElement>(dynamicPointerCast<Depth>(self()), alpha, presentation));
}

void Depth::render(Render::CRenderContext& ctx, float alpha,
                   const Render::SWindowRenderPresentation& presentation) const {
    const auto WINDOW  = window();
    const auto MONITOR = ctx.m_data.pMonitor.lock();
    if (!validMapped(WINDOW) || !MONITOR)
        return;
    const double SCALE = MONITOR->m_scale;
    const auto   PIXELS = [&](CBox box) { return box.scale(SCALE).round(); };

    // Only over other windows: on the desk it would be a thick line around the window.
    CRegion below;
    bool    passed = false; // Of those that float the ones that come later are over this one.
    for (const auto& other : Desktop::windowState()->windows()) {
        if (other == WINDOW)
            passed = true;
        else if (validMapped(other) && !other->isHidden() && !(passed && other->isFloating()) &&
                 !other->backend().traits().suggestsNoBorder && g_pHyprRenderer->shouldRenderWindow(other, MONITOR))
            below.add(PIXELS(framed(other, other->presentation().renderPresentation(), MONITOR)));
    }

    const CBox   INNER   = framed(WINDOW, presentation, MONITOR);
    const double CORNERS = WINDOW->presentation().rounding();
    const double ROUND   = CORNERS > 0 ? CORNERS + WINDOW->presentation().borderSize() : 0;
    // Nothing is drawn where the window is, which can let through what is under it, but at its round corners.
    // Hyprland can round the line around it to a pixel further in, so the gap goes one under that.
    const CBox   BOX    = PIXELS(INNER).expand(-1);
    const double CORNER = std::ceil(ROUND * SCALE);
    below.subtract(CBox{BOX.x + CORNER, BOX.y, std::max(0.0, BOX.w - 2 * CORNER), BOX.h});
    below.subtract(CBox{BOX.x, BOX.y + CORNER, BOX.w, std::max(0.0, BOX.h - 2 * CORNER)});
    below.intersect(ctx.m_data.damage);
    if (below.empty())
        return;
    Render::GL::g_pHyprOpenGL->renderRect(ctx, PIXELS(INNER.copy().expand(m_look.gap)), CHyprColor{0.F, 0.F, 0.F, alpha},
                                          {.damage        = &below,
                                           .round         = static_cast<int>(std::round((ROUND + m_look.gap) * SCALE)),
                                           .roundingPower = WINDOW->presentation().roundingPower()});
}
