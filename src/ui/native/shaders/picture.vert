#version 440
layout(location = 0) in vec2 place;     // the item's own pixels
layout(location = 1) in vec2 from;      // the same, from the middle of the picture
layout(location = 0) out vec2 at;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float radius;
    float mixed;            // 0: the picture that was here before, 1: the one here now
    float gloss;            // light under the pointer
    vec4 box;               // half width, half height; where the light is, -1..1
    vec4 nowUv;             // offset and size of what the box shows, in the texture
    vec4 beforeUv;
    vec4 shown;             // is there one before, is there one now, brightness, saturation
    vec4 ground;            // under the picture and where there is none
    vec4 groundTo;
    vec4 way;               // direction of the ground's gradient, light line at the top, line width
    vec4 shadeLeft;         // strength at the edge, first stop, strength there, where it ends
    vec4 shadeLow;
    vec4 shadeLeftColor;
    vec4 shadeLowColor;
    vec4 feather;           // the picture goes out to nothing: left from, to; bottom from, to
    vec4 line;
    vec4 shadow;            // x, y, sigma, how far it is spread
    vec4 shadowColor;
    vec4 bar;               // progress (below 0: none), height, strength of the track, 1: the whole picture is in the box, with nothing beside it
    vec4 barFrom;
    vec4 barTo;
    vec4 ring;              // gap, width
    vec4 ringColor;
};

void main()
{
    at = from;
    gl_Position = qt_Matrix * vec4(place, 0.0, 1.0);
}
