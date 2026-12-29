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

vec3 toLight(vec3 code) {
    return mix(code / 12.92, pow((code + 0.055) / 1.055, vec3(2.4)), step(0.04045, code));
}

vec3 toCode(vec3 light) {
    return mix(light * 12.92, 1.055 * pow(light, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, light));
}

void main() {
    vec4 picture = texelFetch(pictures, ivec2(at), 0);
    if (ink.a == 0.0)
        colour = picture + paper * (1.0 - picture.a);
    else if (paper.a == 0.0)
        colour = ink * picture.a;
    else
        // Mixed as light, so that thin strokes are as strong on dark paper as on light.
        colour = vec4(toCode(mix(toLight(paper.rgb), toLight(ink.rgb), picture.a)), 1.0);
    colour *= opacity;
}
