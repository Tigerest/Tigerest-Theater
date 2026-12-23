#version 440
layout(location = 0) in vec4 place;
layout(location = 1) in vec2 where;
layout(location = 0) out vec2 uv;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float mixed;            // 0: the picture before, 1: the one now
    float wall;             // 0: the glow of the pages, 1: the plain dark of the poster wall
    float strength;         // of the picture
    vec4 beforeUv;          // offset and size of what the window shows
    vec4 nowUv;
    vec4 has;               // is there one before, is there one now, brightness, saturation
    vec4 plain;             // the wall's own ground
};

void main()
{
    uv = where;
    gl_Position = qt_Matrix * place;
}
