// SPDX-License-Identifier: GPL-3.0-or-later
#include "Drawing.hpp"
#include "Measures.hpp"

#include <cairo/cairo.h>
#include <pango/pangocairo.h>

#include <map>
#include <memory>
#include <numbers>
#include <tuple>

using Surface = std::unique_ptr<cairo_surface_t, decltype(&cairo_surface_destroy)>;
using Pen = std::unique_ptr<cairo_t, decltype(&cairo_destroy)>;

static std::map<std::tuple<Drawing::Mark, uint32_t, double>, SP<Render::ITexture>> marks;
static std::map<std::tuple<std::string, uint32_t, double>, Drawing::Pattern> patterns;

static Surface sheet(int width, int height) {
    return {cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height), cairo_surface_destroy};
}

static Pen penOn(const Surface& surface, const CHyprColor& ink) {
    Pen pen{cairo_create(surface.get()), cairo_destroy};
    cairo_set_source_rgba(pen.get(), ink.r, ink.g, ink.b, ink.a);
    return pen;
}

static SP<Render::ITexture> texture(const Surface& surface) {
    if (cairo_surface_status(surface.get()) != CAIRO_STATUS_SUCCESS)
        return nullptr;
    cairo_surface_flush(surface.get());
    return g_pHyprRenderer->createTexture(surface.get());
}

static void stroke(cairo_t* pen, std::initializer_list<std::array<double, 4>> lines) {
    for (const auto& [x1, y1, x2, y2] : lines) {
        cairo_move_to(pen, x1, y1);
        cairo_line_to(pen, x2, y2);
    }
    cairo_stroke(pen);
}

/// Draws a box with round corners. Its line is a whole number of pixels, inside the box.
static Surface fullBox(const CHyprColor& ink, double scale) {
    const Measures::Pixels PIXELS{scale};
    const double           SIDE = PIXELS.of(10), HALF = PIXELS.line() / 2.0, ROUND = std::max(0.0, 2 * scale - HALF);
    auto                   surface = sheet(SIDE, SIDE);
    const auto             PEN     = penOn(surface, ink);
    const double           NEAR = HALF + ROUND, FAR = SIDE - HALF - ROUND, QUARTER = std::numbers::pi / 2;
    cairo_set_line_width(PEN.get(), PIXELS.line());
    cairo_arc(PEN.get(), FAR, NEAR, ROUND, -QUARTER, 0);
    cairo_arc(PEN.get(), FAR, FAR, ROUND, 0, QUARTER);
    cairo_arc(PEN.get(), NEAR, FAR, ROUND, QUARTER, 2 * QUARTER);
    cairo_arc(PEN.get(), NEAR, NEAR, ROUND, 2 * QUARTER, 3 * QUARTER);
    cairo_close_path(PEN.get());
    cairo_stroke(PEN.get());
    return surface;
}

SP<Render::ITexture> Drawing::mark(Mark mark, const CHyprColor& ink, double scale) {
    auto& kept = marks[{mark, ink.getAsHex(), scale}];
    if (kept)
        return kept;
    if (mark == Mark::Full)
        return kept = texture(fullBox(ink, scale));

    const int  SIDE    = Measures::Pixels{scale}.of(12);
    const auto SURFACE = sheet(SIDE, SIDE);
    const auto PEN     = penOn(SURFACE, ink);
    cairo_scale(PEN.get(), SIDE / 12.0, SIDE / 12.0);
    cairo_set_line_width(PEN.get(), 1);
    cairo_set_line_cap(PEN.get(), CAIRO_LINE_CAP_ROUND);
    if (mark == Mark::Close)
        stroke(PEN.get(), {{2.25, 2.25, 9.75, 9.75}, {9.75, 2.25, 2.25, 9.75}});
    else
        stroke(PEN.get(), {{9.33, 4, 4, 9.33}, {9.33, 6.67, 6.67, 9.33}});
    return kept = texture(SURFACE);
}

const Drawing::Pattern& Drawing::pattern(const std::string& text, const Titles::Style& style, const CHyprColor& pen,
                                         double scale) {
    const auto [KEPT, NEW] = patterns.try_emplace({text, pen.getAsHex(), scale});
    if (!NEW)
        return KEPT->second;
    const auto PATTERN = Titles::patternOf(style, {scale});
    KEPT->second.lines = PATTERN.lines;
    if (PATTERN.tile.empty())
        return KEPT->second;

    const auto SURFACE = sheet(PATTERN.tileWidth, PATTERN.tileHeight);
    const auto PEN     = penOn(SURFACE, pen);
    for (const auto& box : PATTERN.tile)
        cairo_rectangle(PEN.get(), box.x, box.y, box.w, box.h);
    cairo_fill(PEN.get());
    KEPT->second.tile = texture(SURFACE);
    return KEPT->second;
}

void Drawing::forget() {
    marks.clear();
    patterns.clear();
}

SP<Render::ITexture> Drawing::name(const std::string& text, const std::string& font, double size, bool strong,
                                   const CHyprColor& ink, int room) {
    // Longer than any title that fits, and short enough that laying it out takes no time.
    static constexpr size_t MOST = 1024;
    room = std::min(room, 4096); // Every graphics card takes a picture of this width.
    if (text.empty() || room < 1)
        return nullptr;

    const std::unique_ptr<char, decltype(&g_free)> VALID{g_utf8_make_valid(text.data(), std::min(text.size(), MOST)), g_free};
    const std::unique_ptr<PangoContext, decltype(&g_object_unref)> CONTEXT{
        pango_font_map_create_context(pango_cairo_font_map_get_default()), g_object_unref};
    // Letters stand where the font says, also between two pixels, as Qt has them.
    const std::unique_ptr<cairo_font_options_t, decltype(&cairo_font_options_destroy)> OPTIONS{cairo_font_options_create(), cairo_font_options_destroy};
    cairo_font_options_set_hint_metrics(OPTIONS.get(), CAIRO_HINT_METRICS_OFF);
    cairo_font_options_set_antialias(OPTIONS.get(), CAIRO_ANTIALIAS_GRAY);
    pango_cairo_context_set_font_options(CONTEXT.get(), OPTIONS.get());
    pango_context_set_round_glyph_positions(CONTEXT.get(), false);

    const std::unique_ptr<PangoLayout, decltype(&g_object_unref)> LAYOUT{pango_layout_new(CONTEXT.get()), g_object_unref};
    const std::unique_ptr<PangoFontDescription, decltype(&pango_font_description_free)> FONT{
        pango_font_description_new(), pango_font_description_free};

    pango_font_description_set_family(FONT.get(), font.c_str());
    pango_font_description_set_absolute_size(FONT.get(), size * PANGO_SCALE);
    pango_font_description_set_weight(FONT.get(), strong ? PANGO_WEIGHT_SEMIBOLD : PANGO_WEIGHT_NORMAL);
    pango_layout_set_font_description(LAYOUT.get(), FONT.get());
    pango_layout_set_single_paragraph_mode(LAYOUT.get(), true);
    pango_layout_set_text(LAYOUT.get(), VALID.get(), -1);

    const auto MEASURE = [&](int& width, int& height) {
        pango_layout_get_size(LAYOUT.get(), &width, &height);
        width  = PANGO_PIXELS_CEIL(width);
        height = PANGO_PIXELS_CEIL(height);
    };
    int width = 0, height = 0;
    MEASURE(width, height);
    if (width > room) {
        pango_layout_set_ellipsize(LAYOUT.get(), PANGO_ELLIPSIZE_MIDDLE);
        pango_layout_set_width(LAYOUT.get(), room * PANGO_SCALE);
        MEASURE(width, height);
        width = std::min(width, room);
    }
    if (width < 1 || height < 1)
        return nullptr;

    const auto SURFACE = sheet(width, height);
    const auto PEN     = penOn(SURFACE, ink);
    pango_cairo_show_layout(PEN.get(), LAYOUT.get());
    return texture(SURFACE);
}
