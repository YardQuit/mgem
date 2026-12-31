// SPDX-License-Identifier: GPL-3.0-or-later
//
// Began as hyprbars, whose licence is in LICENSE.hyprbars.
#include "Frame.hpp"
#include "Decorations.hpp"
#include "Drawing.hpp"

#include <format>

using Measures::Box;
using Measures::Form;
using Measures::Pixels;

/// Draws boxes and textures of one frame, each only where `clip` allows.
class Brush {
  public:
    /// `window` is the one that the frame is around, and is as dim.
    Brush(Render::CRenderContext& ctx, float alpha, const PHLWINDOW& window)
        : m_ctx(ctx), m_alpha(alpha), m_light(1 - window->presentation().dimPercent()) {
        ctx.m_data.currentWindow = window; // Hyprland dims textures by it.
    }
    ~Brush() { m_ctx.m_data.currentWindow.reset(); }
    Brush(const Brush&) = delete;

    void box(const Box& box, CHyprColor colour, int round = 0, float power = 2) { this->box(box, colour, round, power, CRegion{toCBox(box)}); }

    void box(const Box& box, CHyprColor colour, int round, float power, const Box& clip) {
        this->box(box, colour, round, power, CRegion{toCBox(clip)});
    }

    void box(const Box& box, CHyprColor colour, int round, float power, const CRegion& clip) {
        const CRegion REGION = region(clip);
        if (box.empty() || REGION.empty())
            return;
        colour = CHyprColor{static_cast<float>(colour.r * m_light), static_cast<float>(colour.g * m_light),
                            static_cast<float>(colour.b * m_light), static_cast<float>(colour.a * m_alpha)};
        Render::GL::g_pHyprOpenGL->renderRect(m_ctx, toCBox(box), colour, {.damage = &REGION, .round = round, .roundingPower = power});
    }

    /// Draws a texture in its own size, in the middle of a box.
    void centred(const SP<Render::ITexture>& texture, const Box& in) {
        if (!texture || !texture->ok())
            return;
        const int W = texture->m_size.x, H = texture->m_size.y;
        // Letters can be higher than the box they are in the middle of.
        const Box AT{in.x + static_cast<int>(std::round((in.w - W) / 2.0)), in.y + static_cast<int>(std::round((in.h - H) / 2.0)), W, H};
        stretched(texture, AT, CRegion{toCBox(AT)});
    }

    /// Lays a texture in its own size side by side, from the left end of a box as high as it is.
    void repeated(const SP<Render::ITexture>& texture, const Box& box) {
        const CRegion REGION = region(CRegion{toCBox(box)});
        if (!texture || !texture->ok() || texture->m_size.x < 1 || box.empty() || REGION.empty())
            return;
        const Vector2D END{box.w / texture->m_size.x, 1.0};
        Render::GL::g_pHyprOpenGL->renderTexture(m_ctx, texture, toCBox(box),
                                                 {.damage = &REGION, .a = m_alpha, .allowCustomUV = true,
                                                  .wrapX = WRAP_REPEAT, .primarySurfaceUVTopLeft = Vector2D{0.0, 0.0},
                                                  .primarySurfaceUVBottomRight = END});
    }

    void stretched(const SP<Render::ITexture>& texture, const Box& box, const CRegion& clip) {
        const CRegion REGION = region(clip);
        if (box.empty() || REGION.empty())
            return;
        Render::GL::g_pHyprOpenGL->renderTexture(m_ctx, texture, toCBox(box), {.damage = &REGION, .a = m_alpha});
    }

  private:
    static CBox toCBox(const Box& box) {
        return {static_cast<double>(box.x), static_cast<double>(box.y), static_cast<double>(box.w), static_cast<double>(box.h)};
    }
    CRegion region(const CRegion& clip) const { return m_ctx.m_data.damage.copy().intersect(clip); }

    Render::CRenderContext& m_ctx;
    float                   m_alpha, m_light;
};

namespace {

/// The turn of a frame in what Hyprland draws, under its window.
class FrameElement : public IPassElement {
  public:
    FrameElement(SP<Frame> frame, float alpha, const Render::SWindowRenderPresentation& presentation)
        : m_frame(std::move(frame)), m_alpha(alpha), m_presentation(presentation) {}

    std::vector<UP<IPassElement>> draw(Render::CRenderContext& ctx) override {
        m_frame->render(ctx, m_alpha, m_presentation);
        return {};
    }
    bool                needsLiveBlur(Render::CRenderContext&) override { return false; }
    bool                needsPrecomputeBlur(Render::CRenderContext&) override { return false; }
    std::optional<CBox> boundingBox(Render::CRenderContext& ctx) override {
        return m_frame->place(m_presentation, ctx.m_data.pMonitor.lock()).expand(1);
    }
    const char*      passName() override { return "MgemFrameElement"; }
    ePassElementType type() override { return EK_CUSTOM; }

  private:
    SP<Frame>                         m_frame;
    float                             m_alpha;
    Render::SWindowRenderPresentation m_presentation;
};

CHyprColor colour(const SP<Config::Values::CColorValue>& value) {
    return CHyprColor{static_cast<uint64_t>(value->value())};
}

CHyprColor colour(const Titles::Colour& of) {
    if (of.kind == Titles::Colour::Kind::Own)
        return CHyprColor{0xff000000ull | of.rgb};
    return colour(of.kind == Titles::Colour::Kind::Ink ? g_state->ink : g_state->paper);
}

/// Returns a colour faded into the one behind it, for a part of a coloured stack that is not in use.
CHyprColor faded(const CHyprColor& of, const CHyprColor& behind) {
    static constexpr double SHARE = 0.25;
    const auto              MIX   = [](double from, double to) { return static_cast<float>(from + (to - from) * SHARE); };
    return CHyprColor{MIX(of.r, behind.r), MIX(of.g, behind.g), MIX(of.b, behind.b), static_cast<float>(of.a)};
}

/// Returns the picture of a window if it is all there is to see in it: not cropped, not smaller
/// than the window, and with no other surface on top. Otherwise nullptr.
SP<Render::ITexture> wholePicture(const PHLWINDOW& window) {
    const auto SURFACE = window->backend().surface();
    const auto VIEW    = SURFACE ? Desktop::View::CWLSurface::fromResource(SURFACE) : nullptr;
    if (!VIEW || VIEW->small() || SURFACE->m_current.viewport.hasSource || !SURFACE->m_subsurfaces.empty())
        return nullptr;
    const auto TEXTURE = SURFACE->m_current.texture;
    return TEXTURE && TEXTURE->ok() ? TEXTURE : nullptr;
}

/// Returns the window that is seen where a window is: the one in front of its stack, or itself.
PHLWINDOW shownFor(const PHLWINDOW& window) {
    const Stack STACK{window};
    return STACK.windows.empty() ? window : STACK.windows[STACK.front];
}

Box pixelsOf(CBox box, double scale) {
    box.scale(scale).round();
    return {static_cast<int>(box.x), static_cast<int>(box.y), static_cast<int>(box.w), static_cast<int>(box.h)};
}

}

Stack::Stack(const PHLWINDOW& window) {
    const auto GROUP = window ? window->grouping().group() : nullptr;
    if (!GROUP)
        return;
    // Hyprland can be in the middle of changing the group, or of closing a window in it.
    const auto& MEMBERS = GROUP->windows();
    for (size_t index = 0; index < MEMBERS.size(); ++index) {
        const auto MEMBER = MEMBERS[index].lock();
        if (!validMapped(MEMBER))
            continue;
        if (index == GROUP->getCurrentIdx())
            front = windows.size();
        windows.push_back(MEMBER);
    }
}

TitleStyle::TitleStyle(const char* name, const char* description, const char* usual)
    : m_setting(makeShared<Config::Values::CStringValue>(name, description, usual)), m_usual(usual), m_text(usual),
      m_style(Titles::styleFrom(usual).value()) {}

const Titles::Style& TitleStyle::style() {
    if (const auto SET = m_setting->value(); SET != m_set) {
        m_set            = SET;
        const auto STYLE = Titles::styleFrom(SET);
        m_text           = STYLE ? SET : m_usual;
        m_style          = STYLE ? *STYLE : Titles::styleFrom(m_usual).value();
    }
    return m_style;
}

SP<Frame> frameOf(const PHLWINDOW& window) {
    for (const auto& frame : g_state->frames) {
        if (const auto FRAME = frame.lock(); FRAME && FRAME->window() == window)
            return FRAME;
    }
    return nullptr;
}

PHLWINDOW windowAt(const std::string& address) {
    for (const auto& window : Desktop::windowState()->windows()) {
        if (validMapped(window) && std::format("0x{:x}", reinterpret_cast<uintptr_t>(window.get())) == address)
            return window;
    }
    return nullptr;
}

Frame::Frame(PHLWINDOW window) : IHyprWindowDecoration(window), m_ours(!drawsOwnOverX11(window)) {}

const std::string* Frame::ruled(Desktop::Rule::CWindowRuleEffectContainer::storageType rule) const {
    const auto& RULES = window()->m_ruleApplicator->m_otherProps.props;
    const auto  RULE  = RULES.find(rule);
    return RULE == RULES.end() ? nullptr : &RULE->second->effect;
}

bool Frame::wanted() const {
    const auto WINDOW = window();
    if (!validMapped(WINDOW) || !WINDOW->m_ruleApplicator->decorate().valueOrDefault())
        return false;
    // A stack has its title also over windows that draw their own.
    if (WINDOW->grouping().group())
        return true;
    const auto* ALWAYS = ruled(g_state->alwaysRule);
    return m_ours && ((ALWAYS && truthy(*ALWAYS)) || leavesFrameToUs(WINDOW));
}

Form Frame::wantedForm() const {
    const auto WINDOW = window();
    if (!wanted() || Fullscreen::controller()->getFullscreenModes(WINDOW).internal == Fullscreen::FSMODE_FULLSCREEN)
        return Form::None;

    if (const auto* RULE = ruled(g_state->formRule)) {
        if (const auto FORM = Measures::formFrom(*RULE))
            return WINDOW->grouping().group() && *FORM == Form::None ? Form::Ruler : *FORM;
    }
    return WINDOW->isFloating() ? Form::Accessory : Form::Thin;
}

SDecorationPositioningInfo Frame::getPositioningInfo() {
    SDecorationPositioningInfo info;
    info.policy   = DECORATION_POSITION_STICKY;
    info.edges    = DECORATION_EDGE_TOP | DECORATION_EDGE_BOTTOM | DECORATION_EDGE_LEFT | DECORATION_EDGE_RIGHT;
    info.priority = 10005; // Hyprland's line has 10000 and goes around the frame.
    info.reserved = true;
    info.desiredExtents = {{0, Measures::titleHeight(m_form, m_fontSize)}, {0, Measures::edgeHeight(m_form)}};
    return info;
}

void Frame::refresh() {
    // One that closes leaves its stack first.
    if (!validMapped(window()))
        return;
    const Form FORM = wantedForm();
    const int  SIZE = g_state->fontSize->value();
    if (FORM == m_form && SIZE == m_fontSize)
        return;
    damageEntire();
    m_form     = FORM;
    m_fontSize = SIZE;
    g_pDecorationPositioner->repositionDeco(this);
    damageEntire();
}

CBox Frame::place(const Render::SWindowRenderPresentation& presentation, const PHLMONITOR& monitor) const {
    const auto WINDOW = window();
    if (!WINDOW || !monitor)
        return {};
    CBox box = WINDOW->getWindowMainSurfaceBox();
    box.translate(presentation.workspaceOffset + presentation.floatingOffset - monitor->m_position);
    box.addExtents({{0, Measures::titleHeight(m_form, m_fontSize)}, {0, Measures::edgeHeight(m_form)}});
    return box;
}

Measures::Parts Frame::parts(const Render::SWindowRenderPresentation& presentation, const PHLMONITOR& monitor, Box& outer,
                             Box& inner) const {
    const CBox PLACE = place(presentation, monitor);
    CBox       contents = PLACE;
    contents.y += Measures::titleHeight(m_form, m_fontSize);
    contents.h -= Measures::titleHeight(m_form, m_fontSize) + Measures::edgeHeight(m_form);
    outer = pixelsOf(PLACE, monitor->m_scale);
    inner = pixelsOf(contents, monitor->m_scale);
    return Measures::partsOf(m_form, outer, inner, {monitor->m_scale});
}

Spot Frame::spotAt(const Vector2D& where) const {
    const auto WINDOW  = window();
    const auto MONITOR = WINDOW ? WINDOW->m_monitor.lock() : nullptr;
    if (m_form == Form::None || !MONITOR || !validMapped(WINDOW))
        return {};
    Box         outer, inner;
    const auto  PARTS = parts(WINDOW->presentation().renderPresentation(), MONITOR, outer, inner);
    const auto  AT    = (where - MONITOR->m_position) * MONITOR->m_scale;
    if (PARTS.sizer.contains(AT.x, AT.y)) return {Part::Sizer, WINDOW};
    if (!PARTS.title.contains(AT.x, AT.y)) return {};
    const Stack STACK{WINDOW};
    if (STACK.windows.empty()) {
        if (PARTS.closeBox.contains(AT.x, AT.y)) return {Part::Close, WINDOW};
        return {PARTS.fullBox.contains(AT.x, AT.y) ? Part::Full : Part::Title, WINDOW};
    }
    const Pixels PIXELS{MONITOR->m_scale};
    const int    LINE   = PIXELS.line();
    const auto   SHARED = Measures::stackPartsOf(m_form, PARTS.title, STACK.windows.size(), STACK.front, PIXELS);
    for (size_t index = 0; index < SHARED.tabs.size(); ++index) {
        const auto& TAB = SHARED.tabs[index];
        if (TAB.closeBox.contains(AT.x, AT.y)) return {Part::Close, STACK.windows[index]};
        // The line at its right and the one below belong to it.
        if (AT.x >= TAB.box.x && AT.x < TAB.box.x + TAB.box.w + LINE) return {Part::Title, STACK.windows[index]};
    }
    return {SHARED.fullBox.contains(AT.x, AT.y) ? Part::Full : Part::Title, STACK.windows[STACK.front]};
}

void Frame::press(const Spot& spot) {
    if (spot == m_pressed)
        return;
    m_pressed = spot;
    damageEntire();
}

void Frame::damageEntire() {
    const auto WINDOW = shownFor(window());
    if (!validMapped(WINDOW) || m_form == Form::None)
        return;
    const auto PRESENTATION = WINDOW->presentation().renderPresentation();
    CBox       box          = WINDOW->getWindowMainSurfaceBox();
    box.translate(PRESENTATION.workspaceOffset + PRESENTATION.floatingOffset);
    const double TITLE = Measures::titleHeight(m_form, m_fontSize), EDGE = Measures::edgeHeight(m_form);
    // The corners of the contents are drawn here as well, so they are taken along.
    const double CORNER = WINDOW->presentation().rounding();
    g_pHyprRenderer->damageBox(CBox{box.x, box.y - TITLE, box.w, TITLE + CORNER}.expand(1));
    if (EDGE > 0)
        g_pHyprRenderer->damageBox(CBox{box.x, box.y + box.h - CORNER, box.w, EDGE + CORNER}.expand(1));
}

void Frame::draw(Render::CRenderContext& ctx, PHLMONITOR, const float& alpha, const Render::SWindowRenderPresentation& presentation) {
    // A program can say later than at its first picture who draws the frame. No event tells, and
    // to ask can take long when a program has made very many decorations.
    const auto NOW = Time::steadyNow();
    if (!m_later && NOW - m_asked > std::chrono::milliseconds(250)) {
        m_asked = NOW;
        if (wantedForm() != m_form) {
            // The window can go before the turn of this comes, and the plugin with it.
            m_later = g_pEventLoopManager->doLaterLock([frame = WP<Frame>{dynamicPointerCast<Frame>(self())}] {
                const auto FRAME = frame.lock();
                if (!FRAME || !g_state)
                    return;
                FRAME->m_later.reset();
                FRAME->refresh();
            });
        }
    }
    if (m_form != Form::None)
        Render::IHyprRenderer::addPassElement(ctx, makeUnique<FrameElement>(dynamicPointerCast<Frame>(self()), alpha, presentation));
}

void Frame::drawName(Brush& brush, const Box& middle, const CHyprColor& ink, const CHyprColor& paper, bool strong, int pad,
                     double scale) {
    const Pixels PIXELS{scale};
    const auto   WINDOW = window();
    const int    ROOM   = Measures::nameRoom(middle, PIXELS, pad);
    // A picture of the screen blacks out the contents of such a window, but not what is around it.
    const bool   SECRET = WINDOW->m_ruleApplicator->noScreenShare().valueOrDefault();
    const auto   TEXT   = SECRET ? std::string{} : WINDOW->metadata().title();
    if (!m_name.made || m_name.text != TEXT || m_name.ink != ink || m_name.strong != strong || m_name.room != ROOM || m_name.scale != scale)
        m_name = {TEXT, ink, strong, ROOM, scale, true, Drawing::name(TEXT, g_state->font->value(), m_fontSize * scale, strong, ink, ROOM)};
    if (!m_name.texture)
        return;
    const int WIDTH = m_name.texture->m_size.x;
    const Box NAME  = Measures::nameBox(middle, WIDTH, PIXELS, pad);
    brush.box(NAME, paper);
    brush.centred(m_name.texture, {NAME.x + PIXELS.of(pad), NAME.y, WIDTH, NAME.h});
}

void Frame::drawMark(Brush& brush, const Box& box, const Spot& spot, Drawing::Mark mark, const CHyprColor& ink, const CHyprColor& paper,
                     double scale) const {
    if (box.empty())
        return;
    const Pixels PIXELS{scale};
    const bool   PRESSED = spot == m_pressed;
    const int    MARGIN  = PIXELS.of(box.w > PIXELS.of(20) ? 4 : 1);
    if (PRESSED)
        brush.box({box.x + MARGIN, box.y + MARGIN, box.w - 2 * MARGIN, box.h - 2 * MARGIN}, ink, PIXELS.of(4));
    brush.centred(Drawing::mark(mark, PRESSED ? paper : ink, scale), box);
}

void Frame::drawTabs(Brush& brush, const Stack& stack, const Box& outer, const Box& title, int round, float power, bool focused,
                     double scale) {
    const auto  PARTS = Measures::stackPartsOf(m_form, title, stack.windows.size(), stack.front, {scale});
    const int   LINE  = Pixels{scale}.line();
    const auto  PAPER = colour(g_state->paper), INK = colour(g_state->ink), DIM = colour(g_state->dim);
    for (size_t index = 0; index < PARTS.tabs.size(); ++index) {
        const auto& TAB      = PARTS.tabs[index];
        const bool  IN_FRONT = static_cast<int>(index) == stack.front;
        const Fill& FILL = IN_FRONT ? g_state->stackActive : g_state->stackOther;
        const bool  OWN  = colour(FILL.back).a > 0;
        if (m_form == Form::Ruler) {
            const auto LINE_COLOUR = !OWN ? (focused ? INK : DIM) : focused || IN_FRONT ? colour(FILL.back) : faded(colour(FILL.back), PAPER);
            brush.box(TAB.middle, LINE_COLOUR);
            continue;
        }
        const bool STYLED = IN_FRONT && focused;
        auto       back = PAPER, front = INK;
        if (OWN) {
            back  = colour(FILL.back);
            front = colour(FILL.ink);
        } else if (STYLED) {
            back  = colour(titleStyle().style().back);
            front = colour(titleStyle().style().front);
        }
        // The first has the round corner of the window.
        if (OWN || STYLED)
            brush.box(outer, back, round, power, TAB.box);
        // On a colour of one's own the pattern is drawn as the name is, so that it is seen.
        if (STYLED)
            drawPattern(brush, TAB.middle, OWN ? front : colour(titleStyle().style().pen), scale);
        const auto NAME = focused || IN_FRONT ? front : OWN ? faded(front, back) : DIM;
        // A window that is just opening has no frame yet.
        if (const auto FRAME = frameOf(stack.windows[index]))
            FRAME->drawName(brush, TAB.middle, NAME, back, IN_FRONT, IN_FRONT ? TAB.pad : 0, scale);
        drawMark(brush, TAB.closeBox, {Part::Close, stack.windows[index]}, Drawing::Mark::Close, front, back, scale);
        brush.box({TAB.box.x + TAB.box.w, TAB.box.y, LINE, TAB.box.h}, INK);
    }
    drawMark(brush, PARTS.fullBox, {Part::Full, stack.windows[stack.front]}, Drawing::Mark::Full, INK, PAPER, scale);
}

TitleStyle& Frame::titleStyle() const {
    return *(Measures::floats(m_form) ? g_state->title : g_state->tiledTitle);
}

void Frame::drawPattern(Brush& brush, const Box& middle, const CHyprColor& pen, double scale) const {
    const auto& STYLE   = titleStyle().style();
    const auto& PATTERN = Drawing::pattern(titleStyle().text(), STYLE, pen, scale);
    brush.repeated(PATTERN.tile, middle);
    for (const auto& line : PATTERN.lines)
        brush.box({middle.x, middle.y + line.y, middle.w, line.h}, pen);
}

void Frame::render(Render::CRenderContext& ctx, float alpha, const Render::SWindowRenderPresentation& presentation) {
    const auto WINDOW  = window();
    const auto MONITOR = ctx.m_data.pMonitor.lock();
    if (!validMapped(WINDOW) || !MONITOR || m_form == Form::None)
        return;

    Box          outer, inner;
    const auto   PARTS    = parts(presentation, MONITOR, outer, inner);
    const double SCALE    = MONITOR->m_scale;
    const Pixels PIXELS{SCALE};
    const int    LINE     = PIXELS.line();
    const bool   FOCUSED  = WINDOW == Desktop::focusState()->window();
    const Stack  STACK{WINDOW};
    const auto&  STYLE    = titleStyle().style();
    const auto   PAPER = colour(g_state->paper), INK = colour(g_state->ink), DIM = colour(g_state->dim);
    const bool   STYLED = FOCUSED && STACK.windows.empty();
    const auto   BACK = STYLED ? colour(STYLE.back) : PAPER, FRONT = STYLED ? colour(STYLE.front) : INK;
    const int    ROUND = std::round(WINDOW->presentation().rounding() * SCALE);
    const float  POWER = WINDOW->presentation().roundingPower();

    Brush        brush{ctx, alpha, WINDOW};
    brush.box(outer, BACK, ROUND, POWER, PARTS.title);
    brush.box(outer, PAPER, ROUND, POWER, PARTS.edge);

    // Hyprland rounds the contents at all four corners, and here some of them are inside the
    // frame. What it cuts off there is drawn first, from the same picture.
    if (ROUND > 0) {
        const auto TEXTURE = wholePicture(WINDOW);
        for (const auto& [CORNERED, TOP] : {std::pair{!PARTS.title.empty(), inner.y}, std::pair{!PARTS.edge.empty(), inner.y + inner.h - ROUND}}) {
            if (!CORNERED)
                continue;
            CRegion cut;
            for (int row = 0; row < ROUND; ++row) {
                const double FROM_MIDDLE = TOP == inner.y ? ROUND - row - 0.5 : row + 0.5;
                const int    WIDTH = std::ceil(ROUND - std::sqrt(std::max(0.0, ROUND * 1.0 * ROUND - FROM_MIDDLE * FROM_MIDDLE)));
                cut.add(CBox(inner.x, TOP + row, WIDTH, 1)).add(CBox(inner.x + inner.w - WIDTH, TOP + row, WIDTH, 1));
            }
            if (TEXTURE)
                brush.stretched(TEXTURE, inner, cut);
            else
                brush.box(inner, PAPER, 0, 2, cut);
        }
    }

    if (STACK.windows.empty()) {
        if (FOCUSED)
            drawPattern(brush, PARTS.middle, colour(STYLE.pen), SCALE);
        drawName(brush, PARTS.middle, FOCUSED ? FRONT : DIM, BACK, FOCUSED, Measures::NAME_PAD, SCALE);
        drawMark(brush, PARTS.closeBox, {Part::Close, WINDOW}, Drawing::Mark::Close, FRONT, BACK, SCALE);
        drawMark(brush, PARTS.fullBox, {Part::Full, WINDOW}, Drawing::Mark::Full, FRONT, BACK, SCALE);
    } else
        drawTabs(brush, STACK, outer, PARTS.title, ROUND, POWER, FOCUSED, SCALE);
    drawMark(brush, PARTS.sizer, {Part::Sizer, WINDOW}, Drawing::Mark::Size, INK, PAPER, SCALE);

    if (m_form != Form::Ruler)
        brush.box({PARTS.title.x, PARTS.title.y + PARTS.title.h - LINE, PARTS.title.w, LINE}, INK);
    if (!PARTS.edge.empty())
        brush.box({PARTS.edge.x, PARTS.edge.y, PARTS.edge.w, LINE}, INK);
}
