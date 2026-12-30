// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QFont>
#include <QHash>
#include <QImage>
#include <QPoint>
#include <array>
#include <chrono>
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

    /** What one cell shows: a letter, and the whole of it when more belongs to it, such as accents. */
    struct Letter {
        char32_t first = 0;
        QString whole;

        bool empty() const { return first == 0 || first == U' '; }
        bool operator==(const Letter&) const = default;
    };

    /** How many cells a letter may take. An icon takes the second only when it does not fit in one. */
    enum class Room : uint8_t { One, Icon, Two };

    struct Glyph {
        /** The top left corner in the image, of as many cells as it takes. */
        QPoint at;
        uint8_t cells = 1;
        bool coloured = false;
    };

    /** Starts again with another font. */
    void setFont(const CellFont& font);
    const CellFont& font() const { return look; }

    /**
     * Begins a picture of the screen. Letters are drawn until a time, but always at least one. A full image is
     * started again at most once until there is something new on the screen.
     */
    void begin(std::chrono::steady_clock::time_point until, bool somethingNew);
    /** Counts the letters that there was no time for. They can be had in the next picture. */
    int postponed() const { return late; }

    /** Returns the picture of a letter, or nothing when there is no time or no room for it. */
    std::optional<Glyph> letter(const Letter& letter, uint8_t style, Room room);
    /** Returns the picture of a line under a cell, or nothing when there is no room for it. */
    std::optional<Glyph> underline(Line line);
    /** Returns a place in the image that is all white. */
    QPoint white() const { return {look.cell.width() / 2, look.cell.height() / 2}; }

    const QImage& image() const { return pictures; }
    /** Whether the image has changed since this was last asked. */
    bool takeChanged() { return std::exchange(changed, false); }
    /** Counts how often the image was started again, after which no place in it is valid. */
    int generation() const { return started; }

private:
    void restart();
    QImage draw(const Letter& letter, uint8_t style, Room room) const;
    std::optional<QPoint> place(int cells);
    // How strong a pixel is drawn, by how much of it the letter covers.
    using Strength = std::array<uint8_t, 256>;
    const Strength& strength(uint8_t style) const;

    CellFont look;
    QImage pictures;
    // By their code point, and by all of them for those with several; style and room are in the upper bits.
    QHash<quint64, Glyph> known;
    QHash<std::pair<QString, quint64>, Glyph> composed;
    std::array<std::optional<Glyph>, 6> lines;
    // Most text is plain ASCII, for which nothing is looked up.
    std::array<std::optional<Glyph>, 128 * 4> ascii;
    // For each style, worked out when its first letter is drawn.
    mutable std::array<std::optional<Strength>, 4> strengths;
    QPoint next;
    bool changed = false;
    int started = 0;
    std::chrono::steady_clock::time_point end;
    bool spent = false;
    int late = 0;
    // Whether a full image may be started again, and whether it is full and may not.
    bool mayRestart = true, full = false;
};
