#version 440
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 fragColor;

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
layout(binding = 1) uniform sampler2D glow;
layout(binding = 2) uniform sampler2D before;
layout(binding = 3) uniform sampler2D now;

float ramp(float t, float a, float b) { return clamp((t - a) / (b - a), 0.0, 1.0); }

void main()
{
    vec3 color = mix(texture(glow, uv).rgb, plain.rgb, wall);
    vec4 old = texture(before, beforeUv.xy + uv * beforeUv.zw) * has.x, fresh = texture(now, nowUv.xy + uv * nowUv.zw) * has.y;
    vec4 art = mix(old, fresh, mixed);
    art.rgb = max(mix(vec3(dot(art.rgb, vec3(0.2126, 0.7152, 0.0722))), art.rgb, has.w) * has.z, 0.0);
    // A bright picture is held back, or nothing could be read on it; a dark one stays as it is.
    float light = dot(art.rgb, vec3(0.2126, 0.7152, 0.0722)), most = 0.26 * art.a;
    if (light > most) art.rgb *= (most + (light - most) * 0.3) / light;
    // Pages: the picture lies under a shade that grows downwards.
    art.rgb = mix(art.rgb, vec3(0.029, 0.041, 0.065) * art.a, mix(0.3, 0.56, uv.y) * (1.0 - wall));
    color = color * (1.0 - art.a * strength) + art.rgb * strength;
    // The wall: darker to the left, where the filters are, and at the foot.
    float left = uv.x < 0.22 ? mix(0.76, 0.58, uv.x / 0.22) : uv.x < 0.6 ? mix(0.58, 0.35, (uv.x - 0.22) / 0.38) : mix(0.35, 0.44, (uv.x - 0.6) / 0.4);
    float low = 0.72 * (1.0 - ramp(1.0 - uv.y, 0.0, 0.45));
    color = mix(color, plain.rgb, left * wall);
    color = mix(color, plain.rgb, low * wall);
    // Dark gradients over a whole screen show their steps; a grain of less than one step hides them.
    float grain = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5;
    fragColor = vec4(color + grain / 255.0, 1.0) * qt_Opacity;
}
