#version 440
layout(location = 0) in vec4 place;
layout(location = 1) in vec2 where;
layout(location = 2) in vec4 color;
layout(location = 0) out vec2 uv;
layout(location = 1) out vec4 tint;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};

void main()
{
    uv = where;
    tint = color;
    gl_Position = qt_Matrix * place;
}
