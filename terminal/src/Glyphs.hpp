// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QFont>
#include <QHash>
#include <QImage>
#include <QPoint>
#include <array>
#include <optional>
#include <utility>

/** A font at the size it has on a screen, and the cell it needs there. All in the screen's own pixels. */
struct CellFont {
    CellFont() = default;
    /** Takes the size of the font in units of the window, and how many pixels of the screen one unit is. */
    CellFont(const QString& family, qreal size, qreal ratio);

    QFont font;
    /** The size of the font, of which QFont keeps only whole pixels. */
    qreal size = 1;
    QSize cell{1, 1};
    int baseline = 0;
    /** Where the underline is, and how thick lines are. */
    int underline = 0, line = 1;

    bool operator==(const CellFont&) const = default;
};

/**
 * The letters of a font as pictures, each drawn once and kept side by side in one image. Letters are white, for
 * the graphics card to colour; what has colours of its own keeps them.
 */
class Glyphs {
public:
    enum Style : uint8_t { Bold = 1, Italic = 2 };
    enum class Line : uint8_t { None, Single, Double, Curly, Dotted, Dashed };

    struct Glyph {
        /** The top left corner in the image. It is as large as one cell, or as two. */
        QPoint at;
        bool coloured = false;
    };

    /** Starts again with another font. */
    void setFont(const CellFont& font);
    const CellFont& font() const { return look; }

    /** Returns the picture of what one cell shows, letter and accents, drawn over one cell or two. */
    Glyph letter(const QString& text, uint8_t style, bool wide);
    /** Returns the picture of a line under a cell. */
    Glyph underline(Line line);
    /** Returns a place in the image that is all white. */
    QPoint white() const { return {look.cell.width() / 2, look.cell.height() / 2}; }

    const QImage& image() const { return pictures; }
    /** Whether the image has changed since this was last asked. */
    bool takeChanged() { return std::exchange(changed, false); }
    /** Counts how often the image was started again, after which no place in it is valid. */
    int generation() const { return started; }

private:
    using Key = std::pair<QString, uint8_t>;

    void restart();
    QPoint place(int cells);

    CellFont look;
    QImage pictures;
    QHash<Key, Glyph> known;
    // Most text is plain ASCII, for which no string is made or looked up.
    std::array<std::optional<Glyph>, 128 * 4> ascii;
    QPoint next;
    bool changed = false;
    int started = 0;
};
