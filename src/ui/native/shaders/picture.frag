#version 440
layout(location = 0) in vec2 at;
layout(location = 0) out vec4 fragColor;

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
layout(binding = 1) uniform sampler2D before;
layout(binding = 2) uniform sampler2D now;

float roundBox(vec2 p, vec2 half2, float r) { vec2 q = abs(p) - half2 + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
// The share of a blurred rounded box that reaches a point: what CSS draws for a box shadow of blur 2 * sigma.
float fall(vec2 p, vec2 size, float r, float sigma) { return 1.0 / (1.0 + exp(1.702 * roundBox(p, size, min(r + sigma * 0.6, min(size.x, size.y))) / max(sigma, 0.01))); }
// (The first strength may be below nothing: then there is none until some way in. So a shade can come from the far edge.)
float shade(vec4 s, float t) { return t < s.y ? max(mix(s.x, s.z, t / max(s.y, 0.0001)), 0.0) : s.z * clamp((s.w - t) / max(s.w - s.y, 0.0001), 0.0, 1.0); }

// Beside a picture that does not fill the box there is nothing; its last pixels would be drawn on as stripes.
float within(vec2 t) { vec2 e = clamp((0.5 - abs(t - 0.5)) / max(fwidth(t), vec2(0.00001)) + 0.5, 0.0, 1.0); return mix(1.0, e.x * e.y, bar.w); }

void main()
{
    vec2 size = box.xy, uv = at / (size * 2.0) + 0.5;
    float d = roundBox(at, size, radius), px = max(length(vec2(dFdx(d), dFdy(d))), 0.0001);
    float inside = clamp(0.5 - d / px, 0.0, 1.0);

    vec4 color = mix(ground, groundTo, clamp(dot(uv - 0.5, way.xy) + 0.5, 0.0, 1.0));
    vec2 oldAt = beforeUv.xy + uv * beforeUv.zw, freshAt = nowUv.xy + uv * nowUv.zw;
    vec4 old = texture(before, oldAt) * shown.x * within(oldAt), fresh = texture(now, freshAt) * shown.y * within(freshAt);
    vec4 picture = mix(old, fresh, mixed);
    picture.rgb = max(mix(vec3(dot(picture.rgb, vec3(0.2126, 0.7152, 0.0722))), picture.rgb, shown.w) * shown.z, 0.0);
    color = picture + color * (1.0 - picture.a);

    float left = shade(shadeLeft, uv.x) * shadeLeftColor.a, low = shade(shadeLow, 1.0 - uv.y) * shadeLowColor.a;
    color.rgb = mix(color.rgb, shadeLeftColor.rgb * color.a, left);
    color.rgb = mix(color.rgb, shadeLowColor.rgb * color.a, low);

    if (gloss > 0.0) {
        float far = length(uv - 0.5 - box.zw * 0.5);
        color.rgb += (0.30 * (1.0 - smoothstep(0.0, 0.32, far)) + 0.07 * (1.0 - smoothstep(0.2, 0.68, far))) * gloss * color.a;
    }
    if (bar.x >= 0.0 && at.y > size.y - bar.y) {
        color = uv.x < bar.x ? vec4(mix(barFrom.rgb, barTo.rgb, uv.x / max(bar.x, 0.0001)), 1.0) : color + (1.0 - color) * bar.z;
    }
    float top = way.z * clamp(1.5 - (at.y + size.y), 0.0, 1.0);
    color += (1.0 - color) * top;
    float band = inside - clamp(0.5 - (d + way.w) / px, 0.0, 1.0);
    color = mix(color, vec4(line.rgb, 1.0), line.a * band);
    color *= inside;
    if (feather.y > 0.0) color *= smoothstep(feather.x, feather.y, uv.x);
    if (feather.w > 0.0) color *= smoothstep(feather.z, feather.w, 1.0 - uv.y);

    if (shadowColor.a > 0.0) {
        float dark = shadowColor.a * fall(at - shadow.xy, size + shadow.w, radius + shadow.w, shadow.z) * (1.0 - inside);
        color = color + vec4(shadowColor.rgb * dark, dark) * (1.0 - color.a);
    }
    if (ringColor.a > 0.0) {
        float round = clamp(0.5 - (d - ring.x - ring.y) / px, 0.0, 1.0) - clamp(0.5 - (d - ring.x) / px, 0.0, 1.0);
        color = mix(color, vec4(ringColor.rgb, 1.0), round * ringColor.a);
    }
    // A large picture that goes out into the dark does it in few steps of eight bits, seen as stripes: noise hides them. (As in
    // ground.frag, turned round: what lies below has that one already.) A graphics card rounds this colour, and what is left
    // of the one below, each for itself: so the share of the two gets some of it as well.
    if (feather.y > 0.0 || feather.w > 0.0) {
        float grain = fract(52.9829189 * fract(dot(gl_FragCoord.yx, vec2(0.06711056, 0.00583715)))) - 0.5, a = color.a;
        color *= 1.0 + grain * min(8.0 / 255.0, min(a, 1.0 - a)) / max(a, 0.0001);
        color.rgb += grain / 255.0 * clamp(a * 255.0, 0.0, 1.0);
    }
    fragColor = color * qt_Opacity;
}
