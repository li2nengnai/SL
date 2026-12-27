#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Home-screen Tyndall beam. Main SL target only; the widget extension never compiles this file.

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

float fbm(float2 p) {
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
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

// position/size/sun are in points; direction is the unit beam axis (y down).
[[ stitchable ]] half4 slTyndallBeam(float2 position, half4 color, float2 size, float time,
                                     float2 sun, float2 direction, float width, float strength,
                                     half4 tint, float dust) {
    using namespace sltyndall;
    float h = max(size.y, 1.0);
    float2 uv = position / h;
    float2 d = uv - sun / h;
    float L = length(d);
    float2 dn = d / max(L, 1e-4);
    float ang = atan2(dn.y, dn.x);
    float da = ang - atan2(direction.y, direction.x);
    da = atan2(sin(da), cos(da));
    float w = max(width, 0.02);
    float cone = exp(-(da * da) / (w * w));
    float halo = exp(-(da * da) / (w * w * 7.0)) * 0.16;

    // Shafts: cloud gaps seen from the sun, drifting slowly so the light "breathes".
    float a = ang * 46.0;
    float shaft = noise1(a + time * 0.31) * 0.5
                + noise1(a * 2.27 - time * 0.23 + 11.0) * 0.32
                + noise1(a * 5.3 + time * 0.47 + 23.0) * 0.18;
    shaft = smoothstep(0.22, 0.86, shaft);
    float gaps = smoothstep(0.30, 0.72, fbm(float2(ang * 7.0, time * 0.05)));
    float shafts = mix(0.28, 1.0, shaft) * mix(0.45, 1.25, gaps);

    // Uneven air the beam travels through.
    float haze = 0.62 + 0.76 * fbm(uv * float2(2.3, 3.1) + float2(time * 0.018, -time * 0.042));
    float fall = 1.0 / (1.0 + L * 0.75);
    float beam = (cone * shafts + halo) * haze * fall;
    float glow = exp(-L * 6.0) * 0.8 + exp(-L * 1.7) * 0.14;

    // Dust motes, visible only where the beam lights them.
    float motes = 0.0;
    for (int l = 0; l < 3; l++) {
        float fl = float(l);
        float cell = 26.0 + fl * 22.0;
        float2 p = position / cell + float2(time * (0.035 + fl * 0.02), -time * (0.05 + fl * 0.035));
        p.x += sin(p.y * 0.8 + time * 0.25 + fl * 2.0) * 0.3;
        float2 id = floor(p);
        float2 f = fract(p);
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

    float light = (beam * 1.25 + glow) * strength + motes * cone * haze * dust;
    float alpha = min(1.0 - exp(-light), 0.82);
    alpha = clamp(alpha + (hash21(position + fract(time) * 91.0) - 0.5) * (2.0 / 255.0), 0.0, 1.0);
    return half4(tint.rgb * half(alpha), half(alpha));
}
