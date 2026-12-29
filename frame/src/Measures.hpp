// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <algorithm>
#include <cmath>
#include <optional>
#include <string_view>
#include <vector>

/// Where the parts of a frame are. The numbers are those of qml/Mgem/Toolkit/Frame.qml and
/// PixelGrid.qml, so that a frame drawn here looks as one drawn there. Nothing here knows Hyprland.
namespace Measures {

/// How much of the frame a window has, as in Frame.qml.
enum class Form {
    None,     ///< No frame.
    Full,     ///< Desktop mode: title with both boxes, and an edge at the bottom with the sizer.
    Slim,     ///< Strip mode: title with a close box.
    Thin,     ///< Grid mode: title only.
    Accessory, ///< Dialogs and other small windows: title with a close box.
    Ruler      ///< A stack without a title: a low strip with a line for each window. No rule asks for it.
};

/// Returns the form with this name, as a window rule gives it.
inline std::optional<Form> formFrom(std::string_view name) {
    if (name == "none") return Form::None;
    if (name == "full") return Form::Full;
    if (name == "slim") return Form::Slim;
    if (name == "thin") return Form::Thin;
    if (name == "accessory") return Form::Accessory;
    return std::nullopt;
}

/// Whether windows of this form are moved by their title. The others are laid out.
inline bool floats(Form form) {
    return form == Form::Full || form == Form::Accessory;
}

/// Height of the title with the line under it, in units of length.
inline int titleHeight(Form form, int fontSize) {
    return form == Form::None ? 0 : form == Form::Ruler ? 14 : fontSize + 14;
}

/// Height of the edge at the bottom with the line over it, in units of length.
inline int edgeHeight(Form form) {
    return form == Form::Full ? 17 : 0;
}

/// A place in whole pixels of the screen.
struct Box {
    int x = 0, y = 0, w = 0, h = 0;

    bool empty() const { return w <= 0 || h <= 0; }
    bool contains(double px, double py) const { return px >= x && py >= y && px < x + w && py < y + h; }
    bool operator==(const Box&) const = default;
};

/// Turns units of length into pixels, on a screen with this scale.
struct Pixels {
    double scale = 1;

    int of(double units) const { return static_cast<int>(std::round(units * scale)); }
    /// Thickness of a thin line: the most whole pixels that fit in one unit, and at least one.
    int line() const { return std::max(1, static_cast<int>(std::floor(scale))); }
};

/// The parts of a frame. One that the form does not have is empty.
struct Parts {
    Box title;     ///< The whole title, with its line.
    Box closeBox;
    Box fullBox;
    Box middle;    ///< Between the boxes, where the pattern and the name are.
    Box edge;      ///< The whole edge at the bottom, with its line.
    Box sizer;
};

/// Returns the place for the pattern and a name in a title, from `x` and `width` wide.
inline Box band(const Box& title, int x, int width, Pixels pixels) {
    const int line = pixels.line(), height = pixels.of(12) + line;
    return {x, title.y + static_cast<int>(std::round((title.h - line - height) / 2.0)), std::max(0, width), height};
}

/// Returns the parts of a frame around `window`, the contents of the program, when the frame
/// with its contents fills `outer`.
inline Parts partsOf(Form form, const Box& outer, const Box& window, Pixels pixels) {
    Parts parts;
    if (form == Form::None) return parts;

    const int line = pixels.line();
    parts.title = {outer.x, outer.y, outer.w, std::max(0, window.y - outer.y)};
    if (form == Form::Ruler) return parts;
    const int side = std::min(parts.title.h, outer.w / 2);
    if (form != Form::Thin) parts.closeBox = {outer.x, outer.y, side, parts.title.h - line};
    if (form == Form::Full) parts.fullBox = {outer.x + outer.w - side, outer.y, side, parts.title.h - line};

    const int before = form == Form::Thin ? pixels.of(10) : parts.closeBox.w;
    const int after = form == Form::Accessory ? pixels.of(10) : parts.fullBox.w;
    parts.middle = band(parts.title, outer.x + before, outer.w - before - after, pixels);

    if (form == Form::Full) {
        const int top = window.y + window.h;
        parts.edge = {outer.x, top, outer.w, std::max(0, outer.y + outer.h - top)};
        const int size = std::min(parts.edge.h - line, outer.w);
        parts.sizer = {outer.x + outer.w - size, top + line, size, size};
    }
    return parts;
}

/// The part that one window has in the title of its stack.
struct Tab {
    Box box;      ///< All of it, without the lines under it and at its right.
    Box closeBox; ///< Empty where there is no room for one.
    Box middle;   ///< Where the pattern and the name are, or in a ruler the line for the window.
    int pad = 0;  ///< Paper at each side of the name, in units of length.
};

/// The title of a stack: a part for each window, and at the right the box that makes the stack full.
struct StackParts {
    std::vector<Tab> tabs;
    Box              fullBox; ///< Empty in a ruler.
};

/// Returns the parts of a title that `count` windows share, of which number `front`, from 0, is in front. They
/// are equal, but where they get narrow the one in front keeps more room, and only it has a close box.
inline StackParts stackPartsOf(Form form, const Box& title, int count, int front, Pixels pixels) {
    StackParts parts;
    if (count < 1 || title.empty()) return parts;
    const int line = pixels.line();

    if (form == Form::Ruler) {
        const int    margin = std::min(pixels.of(12), title.w / 4);
        const double all = title.w - 2.0 * margin, gap = std::min<double>(pixels.of(6), all / count / 3), each = (all + gap) / count;
        const auto   at = [&](double place) { return title.x + margin + static_cast<int>(std::round(place)); };
        for (int index = 0; index < count; ++index) {
            const int from = at(index * each), to = at((index + 1) * each - gap);
            // A press between two lines is on the nearest, and one at the ends on the outermost.
            const int left  = index == 0 ? title.x : at(index * each - gap / 2);
            const int right = index == count - 1 ? title.x + title.w : at((index + 1) * each - gap / 2);
            const int thick = pixels.of(5), high = index == front ? thick : line;
            parts.tabs.push_back({.box = {left, title.y, right - left, title.h}, .closeBox = {},
                                  .middle = {from, title.y + pixels.of(5) + (thick - high) / 2, std::max(1, to - from), high}});
        }
        return parts;
    }

    const int side = std::min(title.h, title.w / 2);
    parts.fullBox  = {title.x + title.w - side, title.y, side, title.h - line};
    const double room = title.w - side;
    const double wide = count == 1 ? room : std::max(room / count, std::min<double>(pixels.of(120), room / 2));
    const double other = count == 1 ? 0 : (room - wide) / (count - 1);
    const auto   start = [&](int index) {
        return title.x + static_cast<int>(std::round(index * other + (index > front ? wide - other : 0)));
    };
    for (int index = 0; index < count; ++index) {
        const int left = start(index), width = std::max(0, start(index + 1) - left - line);
        Tab       tab{.box = {left, title.y, width, title.h - line}, .closeBox = {}, .middle = {}};
        if (index == front || width >= pixels.of(119))
            tab.closeBox = {left, title.y, std::min(width / 2, width < pixels.of(90) ? pixels.of(20) : side), title.h - line};
        tab.pad = width < pixels.of(109) ? 3 : 8;
        const int before = tab.closeBox.empty() ? pixels.of(tab.pad) : tab.closeBox.w;
        tab.middle       = band(title, left + before, width - before - pixels.of(tab.pad), pixels);
        parts.tabs.push_back(tab);
    }
    return parts;
}

/// Paper at each side of a name in the title of one window, in units of length.
inline constexpr int NAME_PAD = 12;

/// Returns where the name goes in the middle, when its letters are `textWidth` pixels wide. It
/// has paper around it, which covers the lines.
inline Box nameBox(const Box& middle, int textWidth, Pixels pixels, int pad = NAME_PAD) {
    const int width = std::min(middle.w, textWidth + pixels.of(2 * pad + 1));
    return {middle.x + static_cast<int>(std::round((middle.w - width) / 2.0)), middle.y, width, middle.h};
}

/// Width that is left for the letters of a name in the middle.
inline int nameRoom(const Box& middle, Pixels pixels, int pad = NAME_PAD) {
    return std::max(0, middle.w - pixels.of(2 * pad));
}

}
