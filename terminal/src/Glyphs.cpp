// SPDX-License-Identifier: GPL-3.0-or-later
#include "Glyphs.hpp"

#include <QGlyphRun>
#include <QPainter>
#include <QPainterPath>
#include <QRawFont>
#include <QTextLayout>
#include <algorithm>
#include <cmath>

namespace {

constexpr int firstSide = 1024, largestSide = 4096;
constexpr uint8_t wideKey = 0x40, lineKey = 0x80;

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
    pictures = {};
    restart();
}

void Glyphs::restart() {
    if (pictures.isNull()) {
        pictures = QImage(firstSide, firstSide, QImage::Format_RGBA8888_Premultiplied);
    }
    pictures.fill(Qt::transparent);
    known.clear();
    ascii.fill({});
    // The first cell is the white one.
    QPainter(&pictures).fillRect(QRect({}, look.cell), Qt::white);
    next = {look.cell.width(), 0};
    changed = true;
    ++started;
}

// Returns room for a picture. When the image is full it is made larger, or started again.
QPoint Glyphs::place(int cells) {
    const int width = cells * look.cell.width(), height = look.cell.height();
    if (next.x() + width > pictures.width())
        next = {0, next.y() + height};
    if (next.y() + height > pictures.height()) {
        if (pictures.height() < largestSide) {
            // Only downwards, so that all keep their places.
            pictures = pictures.copy(0, 0, pictures.width(), pictures.height() * 2);
        } else {
            restart();
        }
    }
    const QPoint found = next;
    next.rx() += width;
    changed = true;
    return found;
}

Glyphs::Glyph Glyphs::letter(const QString& text, uint8_t style, bool wide) {
    std::optional<Glyph>* simple = text.size() == 1 && text[0].unicode() < 128 && !wide
        ? &ascii[text[0].unicode() * 4 + style] : nullptr;
    if (simple && *simple)
        return **simple;
    const Key key(text, wide ? style | wideKey : style);
    if (!simple)
        if (const auto found = known.constFind(key); found != known.cend())
            return *found;

    const int cells = wide ? 2 : 1;
    const QSize room(cells * look.cell.width(), look.cell.height());
    QFont font = look.font;
    font.setBold(style & Bold);
    font.setItalic(style & Italic);
    QTextLayout layout(text, font);
    layout.beginLayout();
    const QTextLine line = layout.createLine();
    layout.endLayout();

    Glyph made;
    made.at = place(cells);
    // Drawn by itself first: with an image as large as its cell, nothing gets into its neighbours.
    QImage picture(room, QImage::Format_ARGB32_Premultiplied);
    picture.fill(Qt::transparent);
    {
        QPainter painter(&picture);
        painter.setPen(Qt::white);
        // The layout was made with whole pixels; its fonts are drawn at the size meant.
        const qreal exact = look.size / font.pixelSize(), width = line.horizontalAdvance() * exact;
        // Letters of another font, such as pictures of faces, can be wider than their cells.
        const qreal scale = width > room.width() + 1 ? room.width() / width : 1;
        for (QGlyphRun run : layout.glyphRuns()) {
            QRawFont raw = run.rawFont();
            raw.setPixelSize(raw.pixelSize() * exact * scale);
            run.setRawFont(raw);
            auto places = run.positions();
            for (auto& place : places)
                place = QPointF(place.x(), place.y() - line.ascent()) * exact * scale;
            run.setPositions(places);
            painter.drawGlyphRun(QPointF(0, look.baseline), run);
        }
    }
    for (int y = 0; y < room.height() && !made.coloured; ++y) {
        const auto* pixels = reinterpret_cast<const QRgb*>(picture.constScanLine(y));
        made.coloured = std::any_of(pixels, pixels + room.width(), [](QRgb pixel) {
            return qRed(pixel) != qAlpha(pixel) || qGreen(pixel) != qAlpha(pixel) || qBlue(pixel) != qAlpha(pixel);
        });
    }
    QPainter painter(&pictures);
    painter.setCompositionMode(QPainter::CompositionMode_Source);
    painter.drawImage(made.at, picture);

    if (simple)
        *simple = made;
    else
        known.insert(key, made);
    return made;
}

Glyphs::Glyph Glyphs::underline(Line kind) {
    const Key key(QString(), lineKey | uint8_t(kind));
    if (const auto found = known.constFind(key); found != known.cend())
        return *found;
    const Glyph made{place(1), false};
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
        const qreal high = 1.5 * thick, middle = look.cell.height() - high - thick / 2.0;
        QPainterPath wave(QPointF(0, middle));
        wave.quadTo(width * 0.25, middle - 2 * high, width * 0.5, middle);
        wave.quadTo(width * 0.75, middle + 2 * high, width, middle);
        painter.setRenderHint(QPainter::Antialiasing);
        painter.strokePath(wave, QPen(Qt::white, thick));
        break;
    }
    }
    known.insert(key, made);
    return made;
}
