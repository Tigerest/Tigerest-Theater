#version 440
// The whole wall in one draw call: every card brings its shadow, its poster and its texts as plain
// quads, already turned and moved on the processor. `place` is x*w, y*w, 0, w in the item's own
// logical pixels, so a card turned in depth keeps its picture straight across both triangles.
layout(location = 0) in vec4 place;
layout(location = 1) in vec4 look;      // u, v, layer, kind (0 shadow, 1 poster, 2 texts)
layout(location = 2) in vec4 face;      // where on the poster, from its middle; half the poster's size
layout(location = 3) in vec4 first;
layout(location = 4) in vec4 second;

layout(location = 0) out vec2 uv;
layout(location = 1) out vec2 at;
layout(location = 2) flat out vec4 card; // layer, kind, half width, half height
layout(location = 3) flat out vec4 a;
layout(location = 4) flat out vec4 b;
layout(location = 5) out float high;    // y in the item

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    float holo;
    float radius;
    vec4 accent;
    vec4 accentHi;
    vec4 accentDeep;
    vec4 panel;
    vec4 veil;                          // y where nothing is left of the cards, y where all of them is there, how much this counts
};

void main()
{
    uv = look.xy;
    at = face.xy;
    card = vec4(look.zw, face.zw);
    a = first;
    b = second;
    high = place.y / place.w;
    gl_Position = qt_Matrix * place;
}
