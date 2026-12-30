// SPDX-License-Identifier: GPL-3.0-or-later
#include "Glyphs.hpp"
#include "Signs.hpp"

#include <QGlyphRun>
#include <QPainter>
#include <QPainterPath>
#include <QRawFont>
#include <QTextLayout>
#include <algorithm>
#include <cmath>

namespace {

constexpr int firstSide = 1024, largestSide = 4096;

// How far Qt Quick moves the outline of a letter outwards, in pixels, as qsgdistancefieldutil.cpp does for a font of this
// size: its letters come from pictures of 54 pixels, and smaller ones than 16 are made a little stronger.
qreal thickening(qreal size) {
    const qreal scale = size / 54, small = 1 - (std::clamp(scale, 0.15, 0.3) - 0.15) / 0.15;
    return 0.065 * small * 10 * scale;
}

// How many pixels are covered by how much, from 0 to 255.
using Counts = std::array<int, 256>;

// Counts the pixels of what `draw` paints in white.
template <typename Draw> Counts counted(QSize room, const Draw& draw) {
    QImage picture(room, QImage::Format_ARGB32_Premultiplied);
    picture.fill(Qt::transparent);
    QPainter painter(&picture);
    painter.setRenderHint(QPainter::Antialiasing);
    painter.setPen(Qt::white);
    draw(painter);
    painter.end();
    Counts found{};
    for (int y = 0; y < picture.height(); ++y) {
        const auto* pixels = reinterpret_cast<const QRgb*>(picture.constScanLine(y));
        for (int x = 0; x < picture.width(); ++x)
            ++found[qAlpha(pixels[x])];
    }
    return found;
}

// How many whole pixels that makes, when the half covered ones are drawn with their share to this power.
qreal ink(const Counts& count, qreal power) {
    qreal sum = 0;
    for (int covered = 1; covered < 256; ++covered)
        sum += count[covered] * std::pow(covered / 255.0, power);
    return sum;
}

} // namespace

CellFont::CellFont(const QString& family, qreal wanted, qreal ratio)
    : font(family), size(std::max(1.0, wanted * ratio)) {
    font.setPixelSize(qRound(size));
    font.setStyleHint(QFont::Monospace);
    // Grey edges and stems on whole lines of pixels, but not on whole columns: as Fedora has it for all programs.
    font.setStyleStrategy(QFont::StyleStrategy(QFont::PreferAntialias | QFont::NoSubpixelAntialias));
    font.setHintingPreference(QFont::PreferVerticalHinting);
    QRawFont exact = QRawFont::fromFont(font);
    exact.setPixelSize(size);
    const auto advances = exact.advancesForGlyphIndexes(exact.glyphIndexesForString(QStringLiteral("M")));
    cell = {std::max(1, qRound(advances.value(0).x())),
        std::max(1, int(std::ceil(exact.ascent() + exact.descent() + std::max(0.0, exact.leading()))))};
    baseline = qRound(exact.ascent());
    line = std::max(1, int(std::ceil(exact.lineThickness())));
    underline = std::min(baseline + std::max(1, qRound(exact.underlinePosition())), cell.height() - line);
}

void Glyphs::setFont(const CellFont& font) {
    if (font == look)
        return;
    look = font;
    strengths = {};
    pictures = {};
    restart();
}

void Glyphs::restart() {
    if (pictures.isNull()) {
        pictures = QImage(firstSide, firstSide, QImage::Format_RGBA8888_Premultiplied);
    }
    pictures.fill(Qt::transparent);
    known.clear();
    composed.clear();
    lines.fill({});
    ascii.fill({});
    // The first cell is the white one.
    QPainter(&pictures).fillRect(QRect({}, look.cell), Qt::white);
    next = {look.cell.width(), 0};
    changed = true;
    full = false;
    ++started;
}

void Glyphs::begin(std::chrono::steady_clock::time_point until, bool somethingNew) {
    end = until;
    late = 0;
    spent = false;
    if (somethingNew) {
        mayRestart = true;
        full = false;
    }
}

// Returns room for a picture. When the image is full it is made larger, or started again if it may be.
std::optional<QPoint> Glyphs::place(int cells) {
    const int width = cells * look.cell.width(), height = look.cell.height();
    if (next.x() + width > pictures.width())
        next = {0, next.y() + height};
    if (next.y() + height > pictures.height()) {
        if (pictures.height() < largestSide) {
            // Only downwards, so that all keep their places.
            pictures = pictures.copy(0, 0, pictures.width(), pictures.height() * 2);
        } else if (std::exchange(mayRestart, false)) {
            restart();
        } else {
            full = true;
            return {};
        }
    }
    const QPoint found = next;
    next.rx() += width;
    changed = true;
    return found;
}

// Hinting puts strokes on whole pixels, which makes them stronger or weaker than their outlines are, by a sixth in
// small sizes. Qt Quick draws the outlines. So the half covered pixels at the edges are made as much weaker or
// stronger as gives common letters the ink of their outlines; whole pixels stay whole, and the letters sharp.
const Glyphs::Strength& Glyphs::strength(uint8_t style) const {
    auto& found = strengths[style];
    if (found)
        return *found;
    QFont font = look.font;
    font.setBold(style & Bold);
    font.setItalic(style & Italic);
    QRawFont hinted = QRawFont::fromFont(font);
    hinted.setPixelSize(look.size);
    font.setHintingPreference(QFont::PreferNoHinting);
    QRawFont exact = QRawFont::fromFont(font);
    exact.setPixelSize(look.size);

    const auto letters = hinted.glyphIndexesForString(QStringLiteral("abcdefghijklmnopqrstuvwxyzABCDEHLMNORST0123456789"));
    const int side = 2 * look.cell.height();
    const QSize room(side * int(letters.size()), side);
    QList<QPointF> places;
    for (int index = 0; index < letters.size(); ++index)
        places.append(QPointF(index * side + look.cell.width() / 2, look.baseline * 1.25));

    const Counts drawn = counted(room, [&](QPainter& painter) {
        QGlyphRun run;
        run.setRawFont(hinted);
        run.setGlyphIndexes(letters);
        run.setPositions(places);
        painter.drawGlyphRun({}, run);
    });
    const Counts outlined = counted(room, [&](QPainter& painter) {
        const qreal wider = 2 * thickening(look.size);
        painter.setPen(wider > 0 ? QPen(Qt::white, wider) : QPen(Qt::NoPen));
        painter.setBrush(Qt::white);
        for (int index = 0; index < letters.size(); ++index) {
            QPainterPath outline = exact.pathForGlyph(letters[index]).translated(places[index]);
            outline.setFillRule(Qt::WindingFill);
            painter.drawPath(outline);
        }
    });

    const qreal wanted = ink(outlined, 1);
    qreal low = 0.5, high = 2.5;
    for (int step = 0; step < 12; ++step) {
        const qreal middle = (low + high) / 2;
        (ink(drawn, middle) > wanted ? low : high) = middle;
    }
    found.emplace();
    for (int covered = 0; covered < 256; ++covered)
        (*found)[covered] = uint8_t(std::lround(255 * std::pow(covered / 255.0, low)));
    return *found;
}

// Draws a letter by itself: with an image as large as its cells, nothing gets into its neighbours.
QImage Glyphs::draw(const Letter& letter, uint8_t style, Room room) const {
    const auto blank = [&](int cells) {
        QImage picture(QSize(cells * look.cell.width(), look.cell.height()), QImage::Format_ARGB32_Premultiplied);
        picture.fill(Qt::transparent);
        return picture;
    };
    if (letter.whole.isEmpty()) {
        QImage picture = blank(1);
        QPainter painter(&picture);
        if (drawSign(painter, letter.first, look.cell, look.line))
            return picture;
    }

    QFont font = look.font;
    font.setBold(style & Bold);
    font.setItalic(style & Italic);
    QTextLayout layout(letter.whole.isEmpty() ? QString::fromUcs4(&letter.first, 1) : letter.whole, font);
    layout.beginLayout();
    const QTextLine line = layout.createLine();
    layout.endLayout();

    // The layout was made with whole pixels; its fonts are drawn at the size meant.
    const qreal exact = look.size / font.pixelSize(), width = line.horizontalAdvance() * exact;
    const int cell = look.cell.width();
    QImage picture = blank(room == Room::Two || (room == Room::Icon && width > cell + 1) ? 2 : 1);
    // Letters of another font, such as pictures of faces, can be wider than their cells. Narrower ones, as Chinese
    // ones are, stand in the middle of theirs.
    const qreal scale = width > picture.width() + 1 ? picture.width() / width : 1;
    const qreal left = room == Room::Two ? std::max(0.0, std::round((picture.width() - width * scale) / 2)) : 0;
    QPainter painter(&picture);
    painter.setPen(Qt::white);
    for (QGlyphRun run : layout.glyphRuns()) {
        QRawFont raw = run.rawFont();
        raw.setPixelSize(raw.pixelSize() * exact * scale);
        run.setRawFont(raw);
        auto places = run.positions();
        for (auto& place : places)
            place = QPointF(place.x(), place.y() - line.ascent()) * exact * scale;
        run.setPositions(places);
        painter.drawGlyphRun(QPointF(left, look.baseline), run);
    }
    painter.end();
    const auto& strong = strength(style);
    for (int y = 0; y < picture.height(); ++y) {
        auto* pixels = reinterpret_cast<QRgb*>(picture.scanLine(y));
        for (int x = 0; x < picture.width(); ++x)
            // What has colours of its own is no letter of this font.
            if (const int covered = qAlpha(pixels[x]); pixels[x] == qRgba(covered, covered, covered, covered))
                pixels[x] = strong[covered] * 0x01010101u;
    }
    return picture;
}

std::optional<Glyphs::Glyph> Glyphs::letter(const Letter& letter, uint8_t style, Room room) {
    const bool simple = letter.whole.isEmpty(), common = simple && letter.first < 128 && room == Room::One;
    const quint64 key = quint64(letter.first) | quint64(style) << 32 | quint64(room) << 40;
    if (common) {
        if (const auto& found = ascii[letter.first * 4 + style])
            return *found;
    } else if (simple) {
        if (const auto found = known.constFind(key); found != known.cend())
            return *found;
    } else if (const auto found = composed.constFind({letter.whole, key}); found != composed.cend()) {
        return *found;
    }

    if (full)
        return {};
    if (spent) {
        ++late;
        return {};
    }
    const QImage picture = draw(letter, style, room);
    Glyph made;
    made.cells = uint8_t(picture.width() / look.cell.width());
    const auto at = place(made.cells);
    if (!at)
        return {};
    made.at = *at;
    for (int y = 0; y < picture.height() && !made.coloured; ++y) {
        const auto* pixels = reinterpret_cast<const QRgb*>(picture.constScanLine(y));
        made.coloured = std::any_of(pixels, pixels + picture.width(), [](QRgb pixel) {
            return qRed(pixel) != qAlpha(pixel) || qGreen(pixel) != qAlpha(pixel) || qBlue(pixel) != qAlpha(pixel);
        });
    }
    QPainter painter(&pictures);
    painter.setCompositionMode(QPainter::CompositionMode_Source);
    painter.drawImage(made.at, picture);

    if (common)
        ascii[letter.first * 4 + style] = made;
    else if (simple)
        known.insert(key, made);
    else
        composed.insert({letter.whole, key}, made);
    // This one is there; the next has to wait.
    spent = std::chrono::steady_clock::now() >= end;
    return made;
}

std::optional<Glyphs::Glyph> Glyphs::underline(Line kind) {
    if (const auto& found = lines[size_t(kind)])
        return found;
    const auto at = place(1);
    if (!at)
        return {};
    const Glyph made{*at};
    const int width = look.cell.width(), thick = look.line;
    QPainter painter(&pictures);
    painter.setClipRect(QRect(made.at, look.cell));
    painter.translate(made.at);
    const auto bar = [&](int x, int y, int length) { painter.fillRect(x, y, length, thick, Qt::white); };
    switch (kind) {
    case Line::None:
        break;
    case Line::Single:
        bar(0, look.underline, width);
        break;
    case Line::Double:
        bar(0, std::min(look.underline, look.cell.height() - 3 * thick), width);
        bar(0, std::min(look.underline, look.cell.height() - 3 * thick) + 2 * thick, width);
        break;
    case Line::Dotted:
        for (int x = 0; x < width; x += 2 * thick)
            bar(x, look.underline, thick);
        break;
    case Line::Dashed:
        bar(0, look.underline, width / 3);
        bar(width - width / 3, look.underline, width / 3);
        break;
    case Line::Curly: {
        const qreal high = std::max(1.0, 0.75 * thick), middle = look.cell.height() - high - thick / 2.0;
        QPainterPath wave(QPointF(0, middle));
        wave.quadTo(width * 0.25, middle - 2 * high, width * 0.5, middle);
        wave.quadTo(width * 0.75, middle + 2 * high, width, middle);
        painter.setRenderHint(QPainter::Antialiasing);
        painter.strokePath(wave, QPen(Qt::white, thick));
        break;
    }
    }
    lines[size_t(kind)] = made;
    return made;
}
