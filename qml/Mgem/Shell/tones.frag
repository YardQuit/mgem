#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Shows a picture in three colours that run into each other: its shadows, its middle
// tones and its highlights. Used by Wallpaper.qml as tones.frag.qsb, which
// tests/shaders.sh makes from this file.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float black;
    float white;
    vec4 low;
    vec4 middle;
    vec4 high;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 pixel = texture(source, qt_TexCoord0);
    float grey = dot(pixel.rgb, vec3(0.299, 0.587, 0.114)) / max(pixel.a, 0.001);
    float level = clamp((grey - black) / (white - black), 0.0, 1.0) * 2.0;
    vec3 tone = level < 1.0 ? mix(low.rgb, middle.rgb, level) : mix(middle.rgb, high.rgb, level - 1.0);
    fragColor = vec4(tone * pixel.a, pixel.a) * qt_Opacity;
}
