// SPDX-License-Identifier: GPL-3.0-or-later
#version 440
layout(location = 0) in vec2 position;
layout(location = 1) in vec2 place;
layout(location = 2) in vec4 inkColour;
layout(location = 3) in vec4 paperColour;
layout(location = 0) out vec2 at;
layout(location = 1) out vec4 ink;
layout(location = 2) out vec4 paper;
layout(std140, binding = 0) uniform Values {
    mat4 matrix;
    float opacity;
};

void main() {
    at = place;
    ink = inkColour;
    paper = paperColour;
    gl_Position = matrix * vec4(position, 0.0, 1.0);
}
