// SPDX-License-Identifier: GPL-3.0-or-later
//
// Began as hyprbars, whose licence is in LICENSE.hyprbars.
#include "Frame.hpp"
#include "Decorations.hpp"
#include "Drawing.hpp"

using Measures::Box;
using Measures::Form;
using Measures::Pixels;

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

/// Draws boxes and textures of one frame, each only where `clip` allows.
class Brush {
  public:
    Brush(Render::CRenderContext& ctx, float alpha) : m_ctx(ctx), m_alpha(alpha) {}

    void box(const Box& box, CHyprColor colour, int round = 0, float power = 2) { this->box(box, colour, round, power, CRegion{toCBox(box)}); }

    void box(const Box& box, CHyprColor colour, int round, float power, const Box& clip) {
        this->box(box, colour, round, power, CRegion{toCBox(clip)});
    }

    void box(const Box& box, CHyprColor colour, int round, float power, const CRegion& clip) {
        const CRegion REGION = region(clip);
        if (box.empty() || REGION.empty())
            return;
        colour.a *= m_alpha;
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
    float                   m_alpha;
};

CHyprColor colour(const SP<Config::Values::CColorValue>& value) {
    return CHyprColor{static_cast<uint64_t>(value->value())};
}

CHyprColor colour(const Titles::Colour& of) {
    if (of.kind == Titles::Colour::Kind::Own)
        return CHyprColor{0xff000000ull | of.rgb};
    return colour(of.kind == Titles::Colour::Kind::Ink ? g_state->ink : g_state->paper);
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

Box pixelsOf(CBox box, double scale) {
    box.scale(scale).round();
    return {static_cast<int>(box.x), static_cast<int>(box.y), static_cast<int>(box.w), static_cast<int>(box.h)};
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

Frame::Frame(PHLWINDOW window) : IHyprWindowDecoration(window), m_ours(!drawsOwnOverX11(window)) {}

const std::string* Frame::ruled(Desktop::Rule::CWindowRuleEffectContainer::storageType rule) const {
    const auto& RULES = window()->m_ruleApplicator->m_otherProps.props;
    const auto  RULE  = RULES.find(rule);
    return RULE == RULES.end() ? nullptr : &RULE->second->effect;
}

Form Frame::wantedForm() const {
    const auto WINDOW = window();
    if (!validMapped(WINDOW) || !WINDOW->m_ruleApplicator->decorate().valueOrDefault() || !m_ours)
        return Form::None;
    const auto* ALWAYS = ruled(g_state->alwaysRule);
    if ((!(ALWAYS && truthy(*ALWAYS)) && !leavesFrameToUs(WINDOW))
        || Fullscreen::controller()->getFullscreenModes(WINDOW).internal == Fullscreen::FSMODE_FULLSCREEN)
        return Form::None;

    if (const auto* RULE = ruled(g_state->formRule)) {
        if (const auto FORM = Measures::formFrom(*RULE))
            return *FORM;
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

Part Frame::partAt(const Vector2D& where) const {
    const auto WINDOW  = window();
    const auto MONITOR = WINDOW ? WINDOW->m_monitor.lock() : nullptr;
    if (m_form == Form::None || !MONITOR || !validMapped(WINDOW))
        return Part::None;
    Box        outer, inner;
    const auto PARTS = parts(WINDOW->presentation().renderPresentation(), MONITOR, outer, inner);
    const auto AT    = (where - MONITOR->m_position) * MONITOR->m_scale;
    if (PARTS.closeBox.contains(AT.x, AT.y)) return Part::Close;
    if (PARTS.fullBox.contains(AT.x, AT.y)) return Part::Full;
    if (PARTS.sizer.contains(AT.x, AT.y)) return Part::Sizer;
    if (PARTS.title.contains(AT.x, AT.y)) return Part::Title;
    return Part::None;
}

void Frame::press(Part part) {
    if (part == m_pressed)
        return;
    m_pressed = part;
    damageEntire();
}

void Frame::damageEntire() {
    const auto WINDOW = window();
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
    if (!m_waiting && NOW - m_asked > std::chrono::milliseconds(250)) {
        m_asked = NOW;
        if (wantedForm() != m_form) {
            m_waiting = true;
            // The window can go before the turn of this comes, and the plugin with it.
            g_pEventLoopManager->doLater([frame = WP<Frame>{dynamicPointerCast<Frame>(self())}] {
                const auto FRAME = frame.lock();
                if (!FRAME || !g_state)
                    return;
                FRAME->m_waiting = false;
                FRAME->refresh();
            });
        }
    }
    if (m_form != Form::None)
        Render::IHyprRenderer::addPassElement(ctx, makeUnique<FrameElement>(dynamicPointerCast<Frame>(self()), alpha, presentation));
}

void Frame::updateName(const std::string& text, const CHyprColor& ink, bool strong, int room, double scale) {
    if (m_name.made && m_name.text == text && m_name.ink == ink && m_name.strong == strong && m_name.room == room
        && m_name.scale == scale)
        return;
    m_name = {text, ink, strong, room, scale, true, Drawing::name(text, g_state->font->value(), m_fontSize * scale, strong, ink, room)};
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
    TitleStyle&  title    = *(Measures::floats(m_form) ? g_state->title : g_state->tiledTitle);
    const auto&  STYLE    = title.style();
    const auto   PAPER = colour(g_state->paper), INK = colour(g_state->ink), DIM = colour(g_state->dim);
    const auto   BACK = FOCUSED ? colour(STYLE.back) : PAPER, FRONT = FOCUSED ? colour(STYLE.front) : INK;
    const int    ROUND = std::round(WINDOW->presentation().rounding() * SCALE);
    const float  POWER = WINDOW->presentation().roundingPower();

    Brush        brush{ctx, alpha};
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

    if (FOCUSED) {
        const auto  PEN     = colour(STYLE.pen);
        const auto& PATTERN = Drawing::pattern(title.text(), STYLE, PEN, SCALE);
        brush.repeated(PATTERN.tile, PARTS.middle);
        for (const auto& line : PATTERN.lines)
            brush.box({PARTS.middle.x, PARTS.middle.y + line.y, PARTS.middle.w, line.h}, PEN);
    }

    // A picture of the screen blacks out the contents of such a window, but not what is around it.
    const bool SECRET = WINDOW->m_ruleApplicator->noScreenShare().valueOrDefault();
    updateName(SECRET ? "" : WINDOW->metadata().title(), FOCUSED ? FRONT : DIM, FOCUSED, Measures::nameRoom(PARTS.middle, PIXELS), SCALE);
    if (m_name.texture) {
        const Box NAME = Measures::nameBox(PARTS.middle, m_name.texture->m_size.x, PIXELS);
        brush.box(NAME, BACK);
        brush.centred(m_name.texture, {NAME.x + PIXELS.of(12), NAME.y, static_cast<int>(m_name.texture->m_size.x), NAME.h});
    }

    const auto MARK = [&](const Box& box, Part part, Drawing::Mark mark, const CHyprColor& ink, const CHyprColor& paper) {
        if (box.empty())
            return;
        const bool PRESSED = part == m_pressed;
        const int  MARGIN  = PIXELS.of(box.w > PIXELS.of(20) ? 4 : 1);
        if (PRESSED)
            brush.box({box.x + MARGIN, box.y + MARGIN, box.w - 2 * MARGIN, box.h - 2 * MARGIN}, ink, PIXELS.of(4));
        brush.centred(Drawing::mark(mark, PRESSED ? paper : ink, SCALE), box);
    };
    MARK(PARTS.closeBox, Part::Close, Drawing::Mark::Close, FRONT, BACK);
    MARK(PARTS.fullBox, Part::Full, Drawing::Mark::Full, FRONT, BACK);
    MARK(PARTS.sizer, Part::Sizer, Drawing::Mark::Size, INK, PAPER);

    brush.box({PARTS.title.x, PARTS.title.y + PARTS.title.h - LINE, PARTS.title.w, LINE}, INK);
    if (!PARTS.edge.empty())
        brush.box({PARTS.edge.x, PARTS.edge.y, PARTS.edge.w, LINE}, INK);
}
