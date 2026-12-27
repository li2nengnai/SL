#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Home-screen sun break. Main SL target only; the widget extension never compiles this file.
// Drawn over the real cloud film: a cool vignette grade (premultiplied shade), a white-hot gap
// core, a few broad feathered beams that dissipate with distance, and dust lit inside them.

namespace sltyndall {

float hash21(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(float2 p) {
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        s += a * noise2(p);
        p = float2(1.62 * p.x - 1.18 * p.y, 1.18 * p.x + 1.62 * p.y) + float2(3.1, 1.7);
        a *= 0.5;
    }
    return s;
}

// Smooth (quintic) 1D value noise: broad lobes without hard edges.
float noise1(float x) {
    float i = floor(x);
    float f = fract(x);
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(hash21(float2(i, 7.0)), hash21(float2(i + 1.0, 7.0)), f);
}

} // namespace sltyndall

// position/size/sun in points, y down. direction = axis of the beam fan.
// warm = beam colour, shade = vignette colour, grade = vignette strength.
[[ stitchable ]] half4 slTyndallBeam(float2 position, half4 color, float2 size, float time,
                                     float2 sun, float2 direction, float width, float strength,
                                     half4 warm, half4 shade, float dust, float grade) {
    using namespace sltyndall;
    float h = max(size.y, 1.0);
    float2 uv = position / h;
    float2 d = uv - sun / h;
    float L = length(d);
    float2 dn = d / max(L, 1e-4);
    float ang = atan2(dn.y, dn.x);
    float edge = abs(position.x / max(size.x, 1.0) - 0.5) * 2.0;

    // White-hot core with a soft bloom.
    float core = exp(-L * 18.0) * 2.2 + exp(-L * 6.0) * 0.5 + exp(-L * 2.4) * 0.12;

    // Five to eight broad, feathered beams fanning out of the gap, fading with distance.
    float da = ang - atan2(direction.y, direction.x);
    da = atan2(sin(da), cos(da));
    float w = max(width, 0.05);
    float fan = exp(-(da * da) / (w * w * 2.2));
    float lobes = noise1(ang * 3.6 + time * 0.035) * 0.75 + noise1(ang * 7.1 - time * 0.05 + 9.0) * 0.25;
    float beams = smoothstep(0.25, 0.85, lobes);
    float born = smoothstep(0.02, 0.12, L);
    float fade = exp(-max(L - 0.05, 0.0) * 2.6);
    float lit = fan * beams * born * fade;
    float rays = lit * (0.75 + 0.5 * fbm3(uv * float2(1.6, 2.2) + float2(time * 0.012, -time * 0.03)));

    // Dust motes, visible only inside the beams.
    float motes = 0.0;
    for (int l = 0; l < 3; l++) {
        float fl = float(l);
        float cell = 26.0 + fl * 22.0;
        float2 q = position / cell + float2(time * (0.035 + fl * 0.02), -time * (0.05 + fl * 0.035));
        q.x += sin(q.y * 0.8 + time * 0.25 + fl * 2.0) * 0.3;
        float2 id = floor(q);
        float2 f = fract(q);
        if (hash21(id + fl * 17.3) > 0.4) { continue; }
        float2 r = float2(hash21(id * 1.7 + fl * 5.1), hash21(id * 2.3 + fl * 9.7));
        float2 c = 0.2 + 0.6 * r + 0.1 * float2(sin(time * 0.6 + r.x * 6.3), cos(time * 0.5 + r.y * 6.3));
        float dist = length((f - c) * cell);
        float radius = 0.5 + fl * 0.8 + r.x * 0.5;
        float soft = l == 2 ? 2.2 : 0.8;
        float m = 1.0 - smoothstep(radius * 0.3, radius + soft, dist);
        float twinkle = 0.55 + 0.45 * sin(time * (1.2 + r.y * 2.0) + r.x * 30.0);
        motes += m * twinkle * (0.6 + fl * 0.3);
    }

    float light = (rays * 1.1 + core) * strength + motes * rays * dust * 0.7;
    float la = min(1.0 - exp(-light), 0.92);

    // Cool vignette: darker top, edges and bottom; opened around the core, lifted inside beams.
    float shadeAmount = grade * (smoothstep(0.7, 0.0, uv.y) * 0.42 + edge * edge * 0.22
                                 + smoothstep(0.7, 1.0, uv.y) * 0.3);
    shadeAmount *= (1.0 - exp(-L * 4.0) * 0.8) * (1.0 - lit * 0.3);
    shadeAmount = clamp(shadeAmount, 0.0, 0.85);

    half3 lightColor = mix(warm.rgb, half3(1.0, 0.99, 0.96), half(clamp(core * 0.5, 0.0, 1.0)));
    float dither = (hash21(position + fract(time) * 91.0) - 0.5) * (2.0 / 255.0);
    float alpha = clamp(la + shadeAmount * (1.0 - la) + dither, 0.0, 1.0);
    half3 rgb = lightColor * half(la) + shade.rgb * half(shadeAmount * (1.0 - la));
    return half4(rgb, half(alpha));
}
