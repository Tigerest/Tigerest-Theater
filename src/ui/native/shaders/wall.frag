#version 440
layout(location = 0) in vec2 uv;
layout(location = 1) in vec2 at;
layout(location = 2) flat in vec4 card;
layout(location = 3) flat in vec4 a;
layout(location = 4) flat in vec4 b;
layout(location = 5) in float high;
layout(location = 0) out vec4 fragColor;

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
layout(binding = 1) uniform sampler2DArray posters;
layout(binding = 2) uniform sampler2DArray labels;

float roundBox(vec2 p, vec2 half2, float r) { vec2 q = abs(p) - half2 + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
vec3 rainbow(float t) { return 0.5 + 0.5 * cos(6.2832 * (t + vec3(0.0, 0.33, 0.67))); }
// The share of a blurred rounded box that reaches a point: what CSS draws for a box shadow of blur 2 * sigma.
float fall(vec2 p, vec2 size, float r, float sigma) { return 1.0 / (1.0 + exp(1.702 * roundBox(p, size, min(r + sigma * 0.6, size.x)) / max(sigma, 0.01))); }

// a: sigma, strength, sigma of the glow, opacity.   b: offset x, y, strength of the glow
vec4 shadow(vec2 size)
{
    float dark = a.y * fall(at - b.xy, size, radius, a.x), light = b.z > 0.0 ? b.z * fall(at, size, radius, a.z) : 0.0;
    return vec4(accentDeep.rgb * light * (1.0 - dark), dark + light * (1.0 - dark));
}

// a: pointer x, y (-1..1), lift, how far the picture has come up.   b: progress, height of the shade under the ribbon, ring, opacity
vec4 poster(vec2 size, float d, float px)
{
    vec2 from = at / (size * 2.0);                                  // -0.5 .. 0.5
    float hover = a.z, ready = a.w, ring = b.z;
    float inside = clamp(0.5 - d / px, 0.0, 1.0);
    vec3 color = panel.rgb;
    if (ready > 0.0) {
        vec2 look = 0.5 + (uv - 0.5) / (1.0 + 0.1 * hover) - a.xy * hover * 0.02;
        color = mix(color, textureLod(posters, vec3(look, card.x), 0.0).rgb, ready);
    }
    if (b.y > 0.0) {
        float down = clamp((at.y - size.y + b.y) / b.y, 0.0, 1.0);
        float veil = down < 0.58 ? 0.82 * down / 0.58 : mix(0.82, 0.95, (down - 0.58) / 0.42);
        color = mix(color, vec3(0.0275, 0.0353, 0.051), veil);
    }
    float foil = holo * hover;
    if (foil > 0.001) {
        float light = dot(color, vec3(0.3, 0.59, 0.11));
        float bands = dot(from + 0.5, vec2(1.3, 0.9)) * 1.6 + a.x * 0.55 + a.y * 0.35 + time * 0.05;
        float glint = pow(0.5 + 0.5 * sin(bands * 12.566), 3.0), grain = fract(sin(dot(floor(at * 1.4), vec2(12.99, 78.23))) * 43758.5);
        color += rainbow(bands) * (glint * 0.34 + step(0.965, grain) * 0.5) * foil * (0.35 + light) * ready;
    }
    float gloss = length(from - a.xy * 0.5);
    color += (0.30 * (1.0 - smoothstep(0.0, 0.32, gloss)) + 0.07 * (1.0 - smoothstep(0.2, 0.68, gloss))) * hover;
    if (b.x > 0.0 && at.y > size.y - 3.0) {
        float along = from.x + 0.5;
        color = along < b.x ? mix(accentDeep.rgb, accentHi.rgb, along / b.x) : mix(color, vec3(1.0), 0.15);
    }
    // The hairline (or the ring of the card in focus) lies round the poster, not on it.
    float band = clamp(0.5 - (d - (1.0 + ring)) / px, 0.0, 1.0) - inside, line = mix(0.07 + 0.21 * hover, 1.0, ring);
    return vec4(color * inside + mix(vec3(1.0), accent.rgb, ring) * line * band, inside + line * band);
}

void main()
{
    vec2 size = card.zw;
    float d = roundBox(at, size, radius), px = max(length(vec2(dFdx(d), dFdy(d))), 0.0001);
    vec4 color;
    if (card.y < 0.5) color = shadow(size) * a.w;
    else if (card.y < 1.5) color = poster(size, d, px) * b.w;
    else {
        // a: how gold the title is, down to which v that holds, nothing, opacity
        color = textureLod(labels, vec3(uv, card.x), 0.0);
        color.rgb = mix(color.rgb, accentHi.rgb * color.a, uv.y < a.y ? a.x : 0.0);
        color *= a.w;
    }
    // Under the top of the page the wall grows dim and is gone.
    if (veil.z > 0.0) color *= mix(1.0, smoothstep(veil.x, veil.y, high), veil.z);
    fragColor = color * qt_Opacity;
}
