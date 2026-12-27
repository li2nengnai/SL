#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Home-screen "crepuscular rays through a cloud gap". Main SL target only; the widget extension
// never compiles this file. Drawn over the cloud film: it grades the sky into a dusk deck
// (premultiplied shade) and adds the sun gap, burning cloud rims, a fan of shafts and lit dust.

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

float fbm(float2 p, int octaves) {
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < octaves; i++) {
        s += a * noise2(p);
        p = float2(1.62 * p.x - 1.18 * p.y, 1.18 * p.x + 1.62 * p.y) + float2(3.1, 1.7);
        a *= 0.5;
    }
    return s;
}

float noise1(float x) {
    float i = floor(x);
    float f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(hash21(float2(i, 7.0)), hash21(float2(i + 1.0, 7.0)), f);
}

} // namespace sltyndall

// position/size/sun in points, y down. direction = unit axis of the brightest shafts.
// warm = colour of rims and shafts, shade = dusk cloud colour, grade = how far the sky is darkened.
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

    // Cloud deck: domain-warped and drifting, heavy at the top and edges, torn open at the sun.
    float2 p = uv * float2(2.4, 3.2) + float2(time * 0.012, 0.0);
    float warp = fbm(p * 0.7 + float2(0.0, time * 0.02), 3);
    float n = fbm(p + 1.5 * warp + float2(time * 0.01, -time * 0.006), 4);
    float cover = mix(0.36, 0.70, smoothstep(0.08, 0.72, uv.y)) - edge * edge * 0.08;
    cover += exp(-L * L / 0.018) * 0.38;
    float deck = smoothstep(cover, cover + 0.2, n);

    // Gold/silver lining on cloud edges near the gap, translucent glow inside thin cloud.
    float rimBand = deck * (1.0 - deck) * 4.0;
    float rim = rimBand * (exp(-L * 4.2) * 1.8 + exp(-L * 1.5) * 0.35);
    float body = deck * exp(-L * 6.0) * 0.9;
    float core = (exp(-L * 16.0) * 2.4 + exp(-L * 5.0) * 0.55) * (1.0 - deck * 0.85);

    // Shafts: light escapes where the cloud ring around the sun is open; crisp dark intervals.
    float2 ringPoint = (sun / h + dn * 0.075) * float2(2.4, 3.2) + float2(time * 0.012, 0.0);
    float ringOpen = smoothstep(0.62, 0.38, fbm(ringPoint, 3));
    float a = ang * 40.0;
    float streak = noise1(a + time * 0.25) * 0.5
                 + noise1(a * 2.3 - time * 0.18 + 11.0) * 0.3
                 + noise1(a * 5.7 + time * 0.4 + 23.0) * 0.2;
    float shafts = smoothstep(0.3, 0.8, streak * 0.55 + ringOpen * 0.6);
    shafts *= shafts;
    float da = ang - atan2(direction.y, direction.x);
    da = atan2(sin(da), cos(da));
    float w = max(width, 0.05);
    float fan = exp(-(da * da) / (w * w)) + 0.45 * exp(-(da * da) / (w * w * 6.0));
    float born = smoothstep(0.03, 0.11, L);
    float haze = 0.6 + 0.8 * fbm(uv * float2(2.0, 2.8) + float2(time * 0.015, -time * 0.04), 3);
    float lit = fan * shafts * born;
    float rays = lit * haze * (1.0 / (1.0 + L * 1.1)) * (1.0 - deck * 0.7);

    // Dust motes, visible only inside the shafts.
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

    float light = (rays * 1.5 + core + rim * 1.6 + body) * strength + motes * rays * dust;
    float la = min(1.0 - exp(-light), 0.96);

    // Dusk grade: darker top, edges and cloud masses; opened at the gap; lifted inside shafts.
    float shadeAmount = grade * (smoothstep(0.85, 0.0, uv.y) * 0.5 + edge * edge * 0.18
                                 + smoothstep(0.75, 1.0, uv.y) * 0.25 + deck * 0.42);
    shadeAmount *= (1.0 - exp(-L * 5.0) * 0.75) * (1.0 - lit * 0.35);
    shadeAmount = clamp(shadeAmount, 0.0, 0.9);

    half3 lightColor = mix(warm.rgb, half3(1.0, 0.97, 0.9), half(clamp(core * 0.6, 0.0, 1.0)));
    float dither = (hash21(position + fract(time) * 91.0) - 0.5) * (2.0 / 255.0);
    float alpha = clamp(la + shadeAmount * (1.0 - la) + dither, 0.0, 1.0);
    half3 rgb = lightColor * half(la) + shade.rgb * half(shadeAmount * (1.0 - la));
    return half4(rgb, half(alpha));
}
