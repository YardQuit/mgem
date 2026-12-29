// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "Measures.hpp"

#include <charconv>
#include <cstdint>
#include <optional>
#include <string_view>
#include <vector>

/// Reads a style for the title of the active window and says which pixels it covers. The styles
/// themselves, and what their text means, are in qml/Mgem/Toolkit/Titles.js, and the numbers come
/// out as there. Nothing here knows Hyprland.
namespace Titles {

/// A colour of the frame, or one of the style's own.
struct Colour {
    enum class Kind { Paper, Ink, Own } kind = Kind::Paper;
    uint32_t rgb = 0; ///< With Kind::Own.
};

/// A part of the pattern: its word, and up to three numbers.
struct Part {
    enum class Kind { Line, Post, Rise, Fall } kind;
    int x = 0, y = 0, height = 0;
};

struct Style {
    Colour            back, front, pen;
    int               across = 0, acrossSteps = 0, down = 0, downSteps = 0;
    std::vector<Part> parts;
};

/// A pattern in pixels, from the upper left corner of the middle of a title.
struct Pattern {
    std::vector<Measures::Box> lines; ///< From side to side; they have no width.
    int                        tileWidth = 0, tileHeight = 0;
    std::vector<Measures::Box> tile;  ///< What is repeated beside itself. None goes over the edge of the tile.
};

/// Takes the text up to `mark` off the front of `rest`, without the spaces around it.
inline std::string_view cut(std::string_view& rest, char mark) {
    const auto END  = rest.find(mark);
    auto       word = rest.substr(0, END);
    rest            = END == rest.npos ? std::string_view{} : rest.substr(END + 1);
    while (word.starts_with(' ')) word.remove_prefix(1);
    while (word.ends_with(' ')) word.remove_suffix(1);
    return word;
}

inline std::optional<Colour> colourFrom(std::string_view word) {
    if (word == "paper") return Colour{Colour::Kind::Paper};
    if (word == "ink") return Colour{Colour::Kind::Ink};
    Colour own{Colour::Kind::Own};
    const auto [END, ERROR] = std::from_chars(word.data(), word.data() + word.size(), own.rgb, 16);
    if (word.size() != 6 || ERROR != std::errc{} || END != word.data() + word.size()) return std::nullopt;
    return own;
}

/// Reads as many numbers from 0 to 64 as `numbers` has room for, and nothing after them.
template <size_t N>
bool readNumbers(std::string_view rest, int (&numbers)[N]) {
    for (int& number : numbers) {
        const auto WORD         = cut(rest, ' ');
        const auto [END, ERROR] = std::from_chars(WORD.data(), WORD.data() + WORD.size(), number);
        if (WORD.empty() || ERROR != std::errc{} || END != WORD.data() + WORD.size()) return false;
        if (number < 0 || number > 64) return false;
    }
    return rest.empty();
}

/// Reads one part of a pattern into the style. Returns whether it is one.
inline bool readPart(std::string_view text, Style& style) {
    const auto WORD = cut(text, ' ');
    int        two[2], three[3];
    if (WORD == "across" || WORD == "down") {
        if (!readNumbers(text, two) || two[0] < 1 || two[1] < 1 || two[0] * two[1] > 64) return false;
        (WORD == "across" ? style.across : style.down)           = two[0];
        (WORD == "across" ? style.acrossSteps : style.downSteps) = two[1];
        return true;
    }
    if (WORD == "line") {
        if (!readNumbers(text, two)) return false;
        style.parts.push_back({Part::Kind::Line, 0, two[0], two[1]});
        return true;
    }
    // The rest is repeated, so how often has to be known by now.
    if (style.across == 0) return false;
    if (WORD == "post") {
        if (!readNumbers(text, three) || three[0] >= style.acrossSteps) return false;
        style.parts.push_back({Part::Kind::Post, three[0], three[1], three[2]});
        return true;
    }
    if ((WORD != "rise" && WORD != "fall") || !text.empty()) return false;
    style.parts.push_back({WORD == "rise" ? Part::Kind::Rise : Part::Kind::Fall});
    return true;
}

/// Returns the style in a text, or nothing if any of it cannot be read. The text is a setting of
/// Hyprland, so it can hold anything.
inline std::optional<Style> styleFrom(std::string_view text) {
    static constexpr size_t LONGEST = 1024, MOST = 32;
    if (text.size() > LONGEST || text.find(':') == text.npos) return std::nullopt;
    auto       colours = cut(text, ':');
    const auto BACK    = colourFrom(cut(colours, ' '));
    const auto FRONT   = colourFrom(cut(colours, ' '));
    const auto PEN     = colourFrom(cut(colours, ' '));
    if (!BACK || !FRONT || !PEN || !colours.empty()) return std::nullopt;
    Style style{.back = *BACK, .front = *FRONT, .pen = *PEN};
    while (!text.empty()) {
        if (!readPart(cut(text, ','), style) || style.parts.size() > MOST) return std::nullopt;
    }
    return style;
}

/// Returns the pattern of a style on a screen with this scale.
inline Pattern patternOf(const Style& style, Measures::Pixels pixels) {
    const int LINE = pixels.line(), ROOM = pixels.of(12), HEIGHT = ROOM + LINE;
    // Not less than a pixel, on a screen where everything is made smaller.
    const int ACROSS = style.across ? std::max(1, pixels.of(style.across)) : 0;
    // The steps are to fit, also where they are rounded up. What is left is shared between above and below.
    const int  DOWN = style.downSteps ? std::min(pixels.of(style.down), ROOM / style.downSteps) : 0;
    const int  TOP  = style.downSteps ? (ROOM - DOWN * style.downSteps) / 2 : 0;
    const auto HIGH = [&](int value) { return style.downSteps ? value * DOWN : pixels.of(value); };

    Pattern pattern{.tileWidth = ACROSS * style.acrossSteps, .tileHeight = HEIGHT};
    // Puts a box in the tile, and what goes over its right edge at its left.
    const auto TILE = [&](int x, int y, int height) {
        const int OVER = std::max(0, x + LINE - pattern.tileWidth);
        pattern.tile.push_back({x, y, LINE - OVER, height});
        if (OVER > 0) pattern.tile.push_back({0, y, std::min(OVER, pattern.tileWidth), height});
    };
    for (const auto& part : style.parts) {
        const int  Y = TOP + HIGH(part.y), TALL = std::min(HIGH(part.height) + LINE, HEIGHT - Y);
        switch (part.kind) {
            case Part::Kind::Line:
                if (TALL > 0) pattern.lines.push_back({0, Y, 0, TALL});
                break;
            case Part::Kind::Post:
                if (TALL > 0) TILE(part.x * ACROSS, Y, TALL);
                break;
            // A slanted line goes one pixel to the side in each row, without grey beside it.
            case Part::Kind::Rise:
            case Part::Kind::Fall:
                for (int y = 0; y < HEIGHT; ++y)
                    TILE((part.kind == Part::Kind::Fall ? y : HEIGHT - 1 - y) % pattern.tileWidth, y, 1);
                break;
        }
    }
    return pattern;
}

}
