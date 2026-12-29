// SPDX-License-Identifier: GPL-3.0-or-later
//
// Checks how a style for the title is read, and which pixels its pattern covers. With the path of
// patterns.js it also checks that they are the pixels which the toolkit draws.
#include "Titles.hpp"

#include <cstdio>
#include <fstream>
#include <sstream>
#include <string>

using namespace Titles;
using Measures::Box;

static int failed = 0;

static void check(const char* what, bool right) {
    std::printf("%s %s\n", right ? "PASS" : "FAIL", what);
    if (!right) failed = 1;
}

static Pattern at(double scale, const char* parts) {
    return patternOf(styleFrom(std::string{"paper ink ink: "} + parts).value(), {scale});
}

/// Returns a sum of all that is seen of a pattern, as tests/tst_titles.qml makes it.
static uint32_t sumOf(const Pattern& pattern) {
    const int   WIDTH = std::max(1, pattern.tileWidth);
    std::string seen(size_t(WIDTH) * pattern.tileHeight, '.');
    const auto  FILL = [&](const Box& box) {
        for (int y = box.y; y < box.y + box.h; ++y)
            for (int x = box.x; x < box.x + box.w; ++x)
                seen.at(size_t(y) * WIDTH + x) = '#';
    };
    for (const auto& box : pattern.tile) FILL(box);
    for (const auto& line : pattern.lines) FILL({0, line.y, WIDTH, line.h});
    uint32_t sum = 2166136261u;
    for (const char letter : std::to_string(WIDTH) + " " + seen)
        sum = (sum ^ static_cast<unsigned char>(letter)) * 16777619u;
    return sum;
}

/// Compares with the sums in patterns.js: a line with the scales, and for each style one with its text
/// and a sum for each scale.
static void compareWith(const char* path) {
    std::ifstream       file{path};
    std::vector<double> scales;
    std::string         row;
    int                 styles = 0;
    while (std::getline(file, row)) {
        const bool SCALES = row.starts_with("const scales = ["), STYLE = row.starts_with("    \"");
        if (!SCALES && !STYLE) continue;
        const auto   TEXT = STYLE ? row.substr(5, row.find('"', 5) - 5) : "";
        std::string  numbers = row.substr(row.find('[') + 1);
        std::ranges::replace(numbers, ',', ' ');
        std::istringstream rest{numbers};
        if (SCALES) {
            for (double scale; rest >> scale;) scales.push_back(scale);
            continue;
        }
        const auto READ = styleFrom(TEXT);
        bool       same = READ.has_value();
        for (const double scale : scales) {
            uint32_t sum = 0;
            same = same && rest >> sum && sum == sumOf(patternOf(*READ, {scale}));
        }
        check(("the toolkit's pixels: " + TEXT).c_str(), same);
        ++styles;
    }
    check("there are styles and scales to compare", styles > 0 && !scales.empty());
}

int main(int count, char** words) {
    const auto OWN = styleFrom("35a152 ink paper:").value();
    check("colours are read", OWN.back.kind == Colour::Kind::Own && OWN.back.rgb == 0x35a152
        && OWN.front.kind == Colour::Kind::Ink && OWN.pen.kind == Colour::Kind::Paper && OWN.parts.empty());

    const std::string LINE = "paper ink ink: line 0 0", LONG(2000, ' ');
    std::string many = LINE;
    for (int i = 0; i < 40; ++i) many += ", line 0 0";
    for (const char* bad : {"", ":", "lines", "paper ink: line 0 0", "paper ink ink ink:", "paper ink red:",
                            "paper ink 1234567:", "paper ink -12345:"})
        check((std::string{"refused: "} + bad).c_str(), !styleFrom(bad));
    for (const char* bad : {"line", "line 0", "line 0 0 0", "line 0 x", "line -1 0", "line 99999999999 0",
                            "line 65 0", "circle 0 0", "line 0 0,, line 4 0", "across 0 2", "across 2 0",
                            "across 64 64", "down 0 1", "post 0 0 0", "rise", "across 2 2, post 2 0 0",
                            "across 6 1, rise 1"})
        check((std::string{"refused as a pattern: "} + bad).c_str(), !styleFrom(std::string{"paper ink ink: "} + bad));
    check("refused: too many parts", !styleFrom(many));
    check("refused: too long", !styleFrom(LINE + LONG));

    const auto LINES = at(1, "line 0 0, line 4 0, line 8 0, line 12 0");
    check("lines are where they were", LINES.tile.empty()
        && LINES.lines == std::vector<Box>{{0, 0, 0, 1}, {0, 4, 0, 1}, {0, 8, 0, 1}, {0, 12, 0, 1}});
    check("a line that is too low is cut", at(1, "line 10 8").lines == std::vector<Box>{{0, 10, 0, 3}}
        && at(1, "line 60 0").lines.empty());

    const auto DOTS = at(1.25, "across 2 2, down 4 3, post 0 0 0, post 1 1 0, post 0 2 0, post 1 3 0");
    check("dots at 1.25 are at even distances", DOTS.tileWidth == 6
        && DOTS.tile == std::vector<Box>{{0, 0, 1, 1}, {3, 5, 1, 1}, {0, 10, 1, 1}, {3, 15, 1, 1}});
    const auto BRICKS = at(1.25, "across 8 2, down 6 2, line 0 0, line 1 0, line 2 0, post 0 0 1, post 1 1 1");
    check("so are bricks, and they fit",
        BRICKS.lines == std::vector<Box>{{0, 0, 0, 1}, {0, 7, 0, 1}, {0, 14, 0, 1}});

    const auto RISE = at(1, "across 6 1, rise"), FALL = at(2, "across 6 1, fall");
    check("a line that rises ends at the top", RISE.tile[1].x == 5
        && RISE.tile.front() == Box{0, 0, 1, 1} && RISE.tile.back() == Box{0, 12, 1, 1});
    bool inside = true;
    for (const auto& box : FALL.tile)
        inside = inside && box.x >= 0 && box.w > 0 && box.x + box.w <= FALL.tileWidth
            && box.y + box.h <= FALL.tileHeight;
    check("nothing goes over the edge of the tile", inside && FALL.tile.size() > size_t(FALL.tileHeight));
    for (const double scale : {0.25, 0.4, 0.5}) {
        const auto SMALL = at(scale, "across 1 1, rise, fall, post 0 0 0");
        check("a step of less than a pixel is one", SMALL.tileWidth == 1 && !SMALL.tile.empty());
    }

    if (count > 1) compareWith(words[1]);
    return failed;
}
