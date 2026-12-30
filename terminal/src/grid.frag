// SPDX-License-Identifier: GPL-3.0-or-later
#version 440
// Colours the letters of a terminal. A cell has an ink and a paper; without ink the picture has its own colours,
// and without paper it lies over what was drawn before.
layout(location = 0) in vec2 at;
layout(location = 1) in vec4 ink;
layout(location = 2) in vec4 paper;
layout(location = 0) out vec4 colour;
layout(std140, binding = 0) uniform Values {
    mat4 matrix;
    float opacity;
};
layout(binding = 1) uniform sampler2D pictures;

void main() {
    vec4 picture = texelFetch(pictures, ivec2(at), 0);
    if (ink.a == 0.0)
        colour = picture + paper * (1.0 - picture.a);
    else
        // As Qt Quick puts its letters over what is behind them, for the same strength as in the windows.
        colour = ink * picture.a + paper * (1.0 - picture.a);
    colour *= opacity;
}
