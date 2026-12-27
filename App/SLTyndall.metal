#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Home-screen sun break. Main SL target only; the widget extension never compiles this file.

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

// The same slope / feather radius / intensity triplets drive word and glass hit testing.
float shafts(float across, device const float *profile, int count) {
    float peak = 0.0;
    for (int i = 0; i < count; i += 3) {
        float d = abs(across - profile[i]) / profile[i + 1];
        peak = max(peak, (1.0 - smoothstep(0.0, 1.0, d)) * profile[i + 2]);
    }
    return peak;
}

} // namespace sltyndall

// position/size/sun in points, y down. direction = axis of the beam fan.
// warm = beam colour, shade = vignette colour, grade = vignette strength.
[[ stitchable ]] half4 slTyndallBeam(float2 position, half4 color, float2 size, float time,
                                     float2 sun, float2 direction, float width,
                                     device const float *profile, int count, float strength,
                                     half4 warm, half4 shade, float dust, float grade) {
    using namespace sltyndall;
    float h = max(size.y, 1.0);
    float2 uv = position / h;
    float2 d = uv - sun / h;
    float L = length(d);
    float edge = abs(position.x / max(size.x, 1.0) - 0.5) * 2.0;
    float forward = dot(d, direction);
    float lateral = dot(d, float2(direction.y, -direction.x));
    float across = lateral / max(forward * width, 0.008);
    float fan = shafts(across, profile, count);
    float born = smoothstep(0.016, 0.105, forward);
    float fade = (1.0 - smoothstep(0.26, 0.79, L)) * exp(-0.86 * L);
    float scatter = noise2(uv * float2(5.0, 7.0) + float2(0.025, -0.07) * time);
    float rays = fan * born * fade * (0.88 + 0.24 * scatter);
    float core = 0.74 * exp(-L * 24.0) + 0.19 * exp(-L * 7.5);

    // Dust motes, visible only inside the beams.
    float motes = 0.0;
    if (rays > 0.01) for (int l = 0; l < 2; l++) {
        float fl = float(l);
        float cell = 21.0 + fl * 15.0;
        float2 q = position / cell + float2(time * (0.035 + fl * 0.02), -time * (0.05 + fl * 0.035));
        q.x += sin(q.y * 0.8 + time * 0.25 + fl * 2.0) * 0.3;
        float2 id = floor(q);
        float2 f = fract(q);
        if (hash21(id + fl * 17.3) > 0.4) { continue; }
        float2 r = float2(hash21(id * 1.7 + fl * 5.1), hash21(id * 2.3 + fl * 9.7));
        float2 c = 0.2 + 0.6 * r + 0.1 * float2(sin(time * 0.6 + r.x * 6.3), cos(time * 0.5 + r.y * 6.3));
        float dist = length((f - c) * cell);
        float radius = 0.46 + fl * 0.54 + r.x * 0.48;
        float soft = 0.72 + fl * 0.65;
        float m = 1.0 - smoothstep(radius * 0.3, radius + soft, dist);
        float twinkle = 0.72 + 0.28 * sin(time * (1.2 + r.y * 2.0) + r.x * 30.0);
        motes += m * twinkle * (0.6 + fl * 0.3);
    }

    // Keep room for the original highlights. Absorb a little light between the shafts.
    float header = max(0.175, 166.0 / h);
    float top = 1.0 - smoothstep(header, header + 0.10, uv.y);
    float veil = (1.0 - smoothstep(1.05, 1.65, abs(across))) * born * fade;
    float shadeAmount = grade * (0.12 * top + edge * edge * 0.105
                                 + 0.38 * smoothstep(0.55, 0.91, uv.y)
                                 + 0.22 * veil * (1.0 - fan));
    float exposure = (core + 1.36 * rays) * strength;
    float la = (1.0 - exp(-exposure)) * (1.0 - 0.86 * top);
    float sparkle = saturate(motes * sqrt(rays) * dust);
    la = mix(la, 0.94, sparkle);
    half3 lightColor = mix(warm.rgb, half3(1.0, 0.995, 0.98), half(saturate(core + sparkle)));
    float dither = (hash21(position) - 0.5) / 255.0;
    float alpha = saturate(la + shadeAmount * (1.0 - la) + dither);
    half3 rgb = lightColor * half(la) + shade.rgb * half(shadeAmount * (1.0 - la));
    return half4(rgb, half(alpha));
}
