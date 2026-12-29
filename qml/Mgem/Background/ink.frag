#version 440
// SPDX-License-Identifier: GPL-3.0-or-later
// Shows a picture in one colour. Where it is cut, what is nearer to the colour of the figure than to that of
// the ground lets everything through. Used by OneColour.qml as ink.frag.qsb, which tests/shaders.sh makes from
// this file.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float cut;
    vec4 ground;
    vec4 figure;
    vec4 ink;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 pixel = texture(source, qt_TexCoord0);
    vec3 way = figure.rgb - ground.rgb;
    float place = dot(pixel.rgb / max(pixel.a, 0.001) - ground.rgb, way) / max(dot(way, way), 0.0001);
    float kept = 1.0 - cut * smoothstep(0.35, 0.65, place);
    fragColor = vec4(ink.rgb, 1.0) * pixel.a * kept * qt_Opacity;
}
