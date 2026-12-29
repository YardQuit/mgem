// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "Hyprland.hpp"
#include "Titles.hpp"

#include <string>

/// The parts of the frame that are not plain boxes, drawn once and kept as textures.
namespace Drawing {

/// The marks that can be pressed, as in MarkButton.qml.
enum class Mark { Close, Full, Size };

/// Returns a mark for a screen of this scale. It is kept until forget is called.
SP<Render::ITexture> mark(Mark mark, const CHyprColor& ink, double scale);

/// A pattern for a title. What is repeated in it is a texture to lay side by side, or nullptr.
struct Pattern {
    std::vector<Measures::Box> lines;
    SP<Render::ITexture>       tile;
};

/// Returns the pattern of a style for a screen of this scale. It is kept, by the text of the style,
/// until forget is called.
const Pattern& pattern(const std::string& text, const Titles::Style& style, const CHyprColor& pen, double scale);

/// Forgets the marks and patterns, since the colours have changed or Hyprland is about to go.
void forget();

/// Returns a name on one line, no wider than `room` pixels and shortened in its middle. Returns
/// nullptr if there is nothing to draw. The name comes from a program and can hold anything.
SP<Render::ITexture> name(const std::string& text, const std::string& font, double size, bool strong,
                          const CHyprColor& ink, int room);

}
