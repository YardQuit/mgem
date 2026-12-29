// SPDX-License-Identifier: GPL-3.0-or-later
#include "Grid.hpp"

#include <QSGMaterialShader>
#include <algorithm>
#include <cstring>

namespace {

constexpr std::array<uint8_t, 4> nothing{};
// Of the accents one cell can have. A program can print any number.
constexpr size_t mostCodepoints = 32;

std::array<uint8_t, 4> solid(GhosttyColorRgb colour) {
    return {colour.r, colour.g, colour.b, 255};
}

std::array<uint8_t, 4> solid(const QColor& colour) {
    return {uint8_t(colour.red()), uint8_t(colour.green()), uint8_t(colour.blue()), 255};
}

// Icons of the fonts for programmers, in the planes that Unicode leaves to others. All count as one cell wide.
bool isIcon(char32_t sign) {
    return (sign >= 0xe000 && sign <= 0xf8ff) || (sign >= 0xf0000 && sign <= 0x10fffd);
}

std::array<uint8_t, 4> between(const std::array<uint8_t, 4>& first, const std::array<uint8_t, 4>& second) {
    std::array<uint8_t, 4> found;
    std::ranges::transform(first, second, found.begin(), [](int a, int b) { return uint8_t((a + b) / 2); });
    return found;
}

} // namespace

/** What one cell shows. */
struct Grid::Cell {
    Glyphs::Letter letter;
    uint8_t style = 0;
    bool wide = false, spacer = false, struck = false, overlined = false;
    Glyphs::Line line = Glyphs::Line::None;
    Colour ink{}, paper{}, lineInk{};
};

class Grid::Shader : public QSGMaterialShader {
public:
    Shader() {
        setShaderFileName(VertexStage, QStringLiteral(":/mgem/terminal/grid.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/mgem/terminal/grid.frag.qsb"));
    }

    bool updateUniformData(RenderState& state, QSGMaterial*, QSGMaterial*) override {
        if (state.isMatrixDirty()) {
            const QMatrix4x4 matrix = state.combinedMatrix();
            std::memcpy(state.uniformData()->data(), matrix.constData(), 64);
        }
        if (state.isOpacityDirty()) {
            const float opacity = state.opacity();
            std::memcpy(state.uniformData()->data() + 64, &opacity, 4);
        }
        return state.isMatrixDirty() || state.isOpacityDirty();
    }

    void updateSampledImage(RenderState& state, int, QSGTexture** texture, QSGMaterial* material,
        QSGMaterial*) override;
};

class Grid::Material : public QSGMaterial {
public:
    Material() { setFlag(Blending); }
    QSGMaterialType* type() const override {
        static QSGMaterialType type;
        return &type;
    }
    QSGMaterialShader* createShader(QSGRendererInterface::RenderMode) const override { return new Shader; }
    int compare(const QSGMaterial* other) const override {
        const auto* that = static_cast<const Material*>(other);
        return texture == that->texture ? 0 : texture < that->texture ? -1 : 1;
    }

    QSGTexture* texture = nullptr;
};

void Grid::Shader::updateSampledImage(RenderState& state, int, QSGTexture** texture, QSGMaterial* material,
    QSGMaterial*) {
    *texture = static_cast<Material*>(material)->texture;
    (*texture)->commitTextureOperations(state.rhi(), state.resourceUpdateBatch());
}

/** Rectangles that are drawn together: a row of cells, or the cursor. */
class Grid::Quads : public QSGGeometryNode {
public:
    explicit Quads(Material* material) : geometry(attributes(), 0, 0) {
        geometry.setDrawingMode(QSGGeometry::DrawTriangles);
        setGeometry(&geometry);
        setMaterial(material);
        fill({});
    }

    void fill(const std::vector<Vertex>& vertices) {
        // The renderer forgets a node without geometry, also when it gets some later. So there is always a
        // rectangle, if need be one without a size.
        const int count = std::max(1, int(vertices.size() / 4));
        if (geometry.vertexCount() != count * 4) {
            geometry.allocate(count * 4, count * 6);
            quint16* index = geometry.indexDataAsUShort();
            for (int quad = 0; quad < count; ++quad)
                for (const int corner : {0, 1, 2, 2, 1, 3})
                    *index++ = quint16(quad * 4 + corner);
        }
        auto* target = static_cast<Vertex*>(geometry.vertexData());
        if (vertices.empty())
            std::fill_n(target, 4, Vertex{});
        std::ranges::copy(vertices, target);
        markDirty(DirtyGeometry);
    }

private:
    static const QSGGeometry::AttributeSet& attributes() {
        static const QSGGeometry::Attribute each[] = {
            QSGGeometry::Attribute::create(0, 2, QSGGeometry::FloatType, true),
            QSGGeometry::Attribute::create(1, 2, QSGGeometry::FloatType),
            QSGGeometry::Attribute::create(2, 4, QSGGeometry::UnsignedByteType),
            QSGGeometry::Attribute::create(3, 4, QSGGeometry::UnsignedByteType)};
        static const QSGGeometry::AttributeSet set = {4, sizeof(Vertex), each};
        return set;
    }

    QSGGeometry geometry;
};

Grid::Grid(QQuickWindow* window) : window(window), material(new Material), cursor(new Quads(material.get())),
    colours(GHOSTTY_INIT_SIZED(GhosttyRenderStateColors)) {
    if (ghostty_render_state_new(nullptr, &state) != GHOSTTY_SUCCESS
        || ghostty_render_state_row_iterator_new(nullptr, &iterator) != GHOSTTY_SUCCESS
        || ghostty_render_state_row_cells_new(nullptr, &cells) != GHOSTTY_SUCCESS)
        qFatal("no memory for a terminal");
    cursor->setFlag(OwnedByParent);
    appendChildNode(cursor);
}

Grid::~Grid() {
    // They use the material, which would go first.
    while (firstChild())
        delete firstChild();
    ghostty_render_state_row_cells_free(cells);
    ghostty_render_state_row_iterator_free(iterator);
    ghostty_render_state_free(state);
}

bool Grid::update(Emulator& emulator, const Look& wanted, const Writing& writing) {
    if (!emulator.update(state))
        return false;

    GhosttyRenderStateDirty dirty = GHOSTTY_RENDER_STATE_DIRTY_FULL;
    ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_DIRTY, &dirty);
    ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLORS, &colours);
    uint16_t count = 0;
    ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROWS, &count);

    bool all = dirty == GHOSTTY_RENDER_STATE_DIRTY_FULL || wanted != look || count != rows.size();
    look = wanted;
    glyphs.setFont(look.font);
    while (rows.size() < count) {
        rows.push_back(new Quads(material.get()));
        rows.back()->setFlag(OwnedByParent);
        insertChildNodeBefore(rows.back(), cursor);
    }
    while (rows.size() > count) {
        removeChildNode(rows.back());
        delete rows.back();
        rows.pop_back();
    }

    // A screen with more kinds of letters than the image holds starts it again while it is drawn. The second time
    // the letters are those of this screen alone; should they still be too many, some are wrong.
    for (int tries = 0; tries < 2; ++tries) {
        generation = glyphs.generation();
        ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &iterator);
        uint16_t y = 0;
        if (all) {
            for (y = 0; ghostty_render_state_row_iterator_next(iterator); ++y)
                drawRow(y);
        } else {
            while (ghostty_render_state_row_iterator_next_dirty(iterator, &y))
                drawRow(y);
        }
        drawCursor(writing);
        if (generation == glyphs.generation())
            break;
        all = true;
    }
    ghostty_render_state_clean(state);

    if (glyphs.takeChanged()) {
        texture.reset(window->createTextureFromImage(glyphs.image()));
        texture->setFiltering(QSGTexture::Nearest);
        material->texture = texture.get();
        for (auto* row : rows)
            row->markDirty(DirtyMaterial);
        cursor->markDirty(DirtyMaterial);
    }
    return true;
}

Grid::Cell Grid::readCell(int x, bool selected) {
    Cell cell;
    const auto get = [&](GhosttyRenderStateRowCellsData what, void* place) {
        return ghostty_render_state_row_cells_get(cells, what, place) == GHOSTTY_SUCCESS;
    };
    ghostty_render_state_row_cells_select(cells, uint16_t(x));

    GhosttyCell raw{};
    GhosttyCellWide width = GHOSTTY_CELL_WIDE_NARROW;
    get(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw);
    ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &width);
    cell.wide = width == GHOSTTY_CELL_WIDE_WIDE;
    cell.spacer = width == GHOSTTY_CELL_WIDE_SPACER_TAIL;

    uint32_t codepoints[mostCodepoints];
    GhosttyCodepointBuffer text{codepoints, mostCodepoints, 0};
    get(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_BUF, &text);
    if (text.len > 0)
        cell.letter.first = codepoints[0];
    if (text.len > 1)
        cell.letter.whole = QString::fromUcs4(reinterpret_cast<const char32_t*>(codepoints),
            qsizetype(std::min(text.len, mostCodepoints)));

    GhosttyColorRgb ink = colours.foreground, paper = colours.background;
    bool painted = get(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &paper);
    GhosttyStyle style{};
    bool styled = false;
    get(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_HAS_STYLING, &styled);
    if (styled) {
        get(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &ink);
        get(GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style);
        if (style.flags & GHOSTTY_STYLE_FLAG_INVERSE) {
            std::swap(ink, paper);
            painted = true;
        }
    }
    cell.ink = solid(ink);
    cell.paper = solid(paper);
    if (style.flags & GHOSTTY_STYLE_FLAG_FAINT)
        cell.ink = between(cell.ink, cell.paper);
    if (style.flags & GHOSTTY_STYLE_FLAG_INVISIBLE)
        cell.letter = {};
    if (selected) {
        cell.ink = solid(look.background);
        cell.paper = solid(look.foreground);
        painted = true;
    }
    cell.style = (style.flags & GHOSTTY_STYLE_FLAG_BOLD ? Glyphs::Bold : 0)
        | (style.flags & GHOSTTY_STYLE_FLAG_ITALIC ? Glyphs::Italic : 0);
    cell.struck = style.flags & GHOSTTY_STYLE_FLAG_STRIKETHROUGH;
    cell.overlined = style.flags & GHOSTTY_STYLE_FLAG_OVERLINE;
    cell.line = Glyphs::Line(std::min(GHOSTTY_STYLE_UNDERLINE(style), int(Glyphs::Line::Dashed)));
    cell.lineInk = style.underline_color.tag == GHOSTTY_STYLE_COLOR_RGB ? solid(style.underline_color.value.rgb)
        : style.underline_color.tag == GHOSTTY_STYLE_COLOR_PALETTE
            ? solid(colours.palette[style.underline_color.value.palette])
        : cell.ink;
    // A cell without a letter or a colour of its own is the background, which is drawn already.
    if (!painted && cell.letter.empty())
        cell.paper = nothing;
    return cell;
}

void Grid::drawRow(int y) {
    if (y >= int(rows.size()))
        return;
    vertices.clear();
    ghostty_render_state_row_get(iterator, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &cells);
    auto selection = GHOSTTY_INIT_SIZED(GhosttyRenderStateRowSelection);
    const bool selected = ghostty_render_state_row_get(iterator, GHOSTTY_RENDER_STATE_ROW_DATA_SELECTION, &selection)
        == GHOSTTY_SUCCESS;
    uint16_t columns = 0;
    ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLS, &columns);
    const auto read = [&](int x) {
        return x < columns ? readCell(x, selected && x >= selection.start_x && x <= selection.end_x) : Cell();
    };
    Cell cell = read(0);
    for (int x = 0; x < columns; ++x) {
        Cell next = read(x + 1);
        if (addCell(x, y, cell, next.paper, x + 1 < columns && next.letter.empty()))
            next.paper = nothing;
        cell = std::move(next);
    }
    rows[size_t(y)]->fill(vertices);
}

void Grid::drawCursor(const Writing& writing) {
    vertices.clear();
    auto found = GHOSTTY_INIT_SIZED(GhosttyRenderStateCursor);
    ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_CURSOR, &found);
    if (found.viewport_has_value) {
        const int x = found.viewport_x - (found.wide_tail ? 1 : 0), y = found.viewport_y;
        if (!writing.unfinished.isEmpty()) {
            drawUnfinished(writing.unfinished, x, y);
        } else if (found.visible && (writing.shown || !found.blinking || !writing.active)) {
            ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &iterator);
            for (int row = 0; row <= y && ghostty_render_state_row_iterator_next(iterator);)
                ++row;
            ghostty_render_state_row_get(iterator, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &cells);
            drawCursorShape(writing.active ? found.visual_style : GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW, x, y,
                readCell(x, false));
        }
    }
    cursor->fill(vertices);
}

// Draws what is being written over what is there, underlined, with the cursor after it.
void Grid::drawUnfinished(const QString& text, int x, int y) {
    std::vector<Cell> made;
    int width = 0;
    const auto points = text.toUcs4();
    for (qsizetype at = 0; at < points.size();) {
        uint8_t cells = 1;
        const size_t length = std::max<size_t>(1,
            ghostty_unicode_grapheme_width(points.constData() + at, size_t(points.size() - at), &cells));
        Cell cell;
        cell.letter.first = points[at];
        if (length > 1)
            cell.letter.whole = QString::fromUcs4(reinterpret_cast<const char32_t*>(points.constData() + at),
                qsizetype(length));
        cell.wide = cells > 1;
        cell.line = Glyphs::Line::Single;
        cell.ink = cell.lineInk = solid(colours.foreground);
        cell.paper = solid(colours.background);
        width += cell.wide ? 2 : 1;
        made.push_back(std::move(cell));
        at += qsizetype(length);
    }
    // One that does not fit to the right starts earlier.
    uint16_t columns = 0;
    ghostty_render_state_get(state, GHOSTTY_RENDER_STATE_DATA_COLS, &columns);
    x = std::clamp(columns - width - 1, 0, x);
    for (const auto& cell : made) {
        addCell(x, y, cell);
        x += cell.wide ? 2 : 1;
    }
    drawCursorShape(GHOSTTY_CURSOR_STYLE_BAR, x, y, {});
}

void Grid::drawCursorShape(GhosttyCursorStyle shape, int x, int y, Cell cell) {
    const Colour ink = solid(colours.cursor_has_value ? colours.cursor : colours.foreground);
    const int width = look.font.cell.width() * (cell.wide ? 2 : 1), height = look.font.cell.height();
    const int thick = look.font.line;
    if (shape == GHOSTTY_CURSOR_STYLE_BLOCK) {
        cell.paper = ink;
        cell.ink = cell.lineInk = solid(colours.background);
        addCell(x, y, cell);
    } else if (shape == GHOSTTY_CURSOR_STYLE_BAR) {
        addBlock(x, y, {0, 0, std::max(2, thick), height}, ink);
    } else if (shape == GHOSTTY_CURSOR_STYLE_UNDERLINE) {
        addBlock(x, y, {0, height - 2 * thick, width, 2 * thick}, ink);
    } else {
        addBlock(x, y, {0, 0, width, thick}, ink);
        addBlock(x, y, {0, height - thick, width, thick}, ink);
        addBlock(x, y, {0, thick, thick, height - 2 * thick}, ink);
        addBlock(x, y, {width - thick, thick, thick, height - 2 * thick}, ink);
    }
}

void Grid::add(QRectF place, QRectF source, Colour ink, Colour paper) {
    for (const bool bottom : {false, true})
        for (const bool right : {false, true})
            vertices.push_back({float((right ? place.right() : place.left()) / look.ratio),
                float((bottom ? place.bottom() : place.top()) / look.ratio),
                float(right ? source.right() : source.left()),
                float(bottom ? source.bottom() : source.top()), ink, paper});
}

// Beside says whether the cell after this one is empty, so that an icon may use it, on the paper of that cell.
// Returns whether it did.
bool Grid::addCell(int x, int y, const Cell& cell, Colour nextPaper, bool beside) {
    // The second half of a wide letter was drawn with the first.
    if (cell.spacer)
        return false;
    bool spread = false;
    const QSize size = look.font.cell;
    const QRect place(x * size.width(), y * size.height(), size.width() * (cell.wide ? 2 : 1), size.height());
    if (cell.letter.empty()) {
        if (cell.paper != nothing)
            addBlock(x, y, {{}, place.size()}, cell.paper);
    } else {
        const auto room = cell.wide ? Glyphs::Room::Two : beside && isIcon(cell.letter.first) ? Glyphs::Room::Icon
            : Glyphs::Room::One;
        const auto glyph = glyphs.letter(cell.letter, cell.style, room);
        const Colour ink = glyph.coloured ? nothing : cell.ink;
        add(place, QRect(glyph.at, place.size()), ink, cell.paper);
        spread = glyph.cells > (cell.wide ? 2 : 1);
        if (spread)
            add(place.translated(size.width(), 0), QRect(glyph.at + QPoint(size.width(), 0), size), ink, nextPaper);
    }
    if (cell.line != Glyphs::Line::None)
        for (int half = 0; half < (cell.wide ? 2 : 1); ++half)
            add(QRect(place.topLeft() + QPoint(half * size.width(), 0), size),
                QRect(glyphs.underline(cell.line).at, size), cell.lineInk, nothing);
    if (cell.struck)
        addBlock(x, y, {0, look.font.baseline * 2 / 3, place.width(), look.font.line}, cell.ink);
    if (cell.overlined)
        addBlock(x, y, {0, 0, place.width(), look.font.line}, cell.ink);
    return spread;
}

void Grid::addBlock(int x, int y, QRect part, Colour ink) {
    const QSize size = look.font.cell;
    add(part.translated(x * size.width(), y * size.height()), QRectF(glyphs.white(), QSizeF(0, 0)), ink, nothing);
}
