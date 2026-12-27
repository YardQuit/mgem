// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <algorithm>
#include <cmath>
#include <optional>
#include <string_view>

/// Where the parts of a frame are. The numbers are those of qml/Mgem/Toolkit/Frame.qml and
/// PixelGrid.qml, so that a frame drawn here looks as one drawn there. Nothing here knows Hyprland.
namespace Measures {

/// How much of the frame a window has, as in Frame.qml.
enum class Form {
    None,     ///< No frame.
    Full,     ///< Desktop mode: title with both boxes, and an edge at the bottom with the sizer.
    Slim,     ///< Strip mode: title with a close box, black when the window is in use.
    Thin,     ///< Grid mode: title only, black when the window is in use.
    Accessory ///< Dialogs and other small windows: title with a close box.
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
    return form == Form::None ? 0 : fontSize + 14;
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
    Box middle;    ///< Between the boxes, where the four lines and the name are.
    Box edge;      ///< The whole edge at the bottom, with its line.
    Box sizer;
};

/// Returns the parts of a frame around `window`, the contents of the program, when the frame
/// with its contents fills `outer`.
inline Parts partsOf(Form form, const Box& outer, const Box& window, Pixels pixels) {
    Parts parts;
    if (form == Form::None) return parts;

    const int line = pixels.line();
    parts.title = {outer.x, outer.y, outer.w, std::max(0, window.y - outer.y)};
    const int side = std::min(parts.title.h, outer.w / 2);
    if (form != Form::Thin) parts.closeBox = {outer.x, outer.y, side, parts.title.h - line};
    if (form == Form::Full) parts.fullBox = {outer.x + outer.w - side, outer.y, side, parts.title.h - line};

    const int before = form == Form::Thin ? pixels.of(10) : parts.closeBox.w;
    const int after = form == Form::Accessory ? pixels.of(10) : parts.fullBox.w;
    const int height = pixels.of(12) + line;
    parts.middle = {outer.x + before, outer.y + static_cast<int>(std::round((parts.title.h - line - height) / 2.0)),
                    std::max(0, outer.w - before - after), height};

    if (form == Form::Full) {
        const int top = window.y + window.h;
        parts.edge = {outer.x, top, outer.w, std::max(0, outer.y + outer.h - top)};
        const int size = std::min(parts.edge.h - line, outer.w);
        parts.sizer = {outer.x + outer.w - size, top + line, size, size};
    }
    return parts;
}

/// Returns where the name goes in the middle, when its letters are `textWidth` pixels wide. It
/// has paper around it, which covers the lines.
inline Box nameBox(const Box& middle, int textWidth, Pixels pixels) {
    const int width = std::min(middle.w, textWidth + pixels.of(25));
    return {middle.x + static_cast<int>(std::round((middle.w - width) / 2.0)), middle.y, width, middle.h};
}

/// Width that is left for the letters of a name in the middle.
inline int nameRoom(const Box& middle, Pixels pixels) {
    return std::max(0, middle.w - pixels.of(24));
}

}
