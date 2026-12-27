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

} // namespace sltyndall

// All distances are in screen points so the cone and the pool meet at the UI anchor.
[[ stitchable ]] half4 slTyndallBeam(float2 position, half4 color, float2 size, float time,
                                     float2 sun, float2 focus, float strength,
                                     half4 warm, half4 shade, float dust, float grade) {
    using namespace sltyndall;
    float h = max(size.y, 1.0);
    float2 uv = position / h;
    float2 axis = focus - sun;
    float span = max(length(axis), 1.0);
    float2 direction = axis / span;
    float2 d = position - sun;
    float forward = dot(d, direction);
    float lateral = dot(d, float2(direction.y, -direction.x));
    float travel = saturate(forward / span);
    float aperture = clamp(size.x * 0.235, 68.0, 104.0);
    float radius = mix(13.0, aperture, travel);
    float across = lateral / radius;
    float born = smoothstep(0.0, 0.16, forward / span);
    float fade = 1.0 - smoothstep(-16.0, 86.0, forward - span);
    float r2 = across * across;
    float cone = exp(-r2 * (1.3 + 1.9 * r2));
    float shaft = 0.0;
    if (born * fade > 0.0 && r2 < 12.0) {
        float scatter = noise2(uv * float2(6.0, 9.0) + float2(0.028, -0.066) * time);
        float mist = noise2(float2(lateral * 0.055 + time * 0.044, forward * 0.009 - time * 0.038));
        float fringe = exp(-0.62 * r2);
        shaft = born * fade * (0.76 * cone + 0.24 * fringe) * (0.61 + 0.38 * scatter + 0.36 * mist);
    }
    float2 landing = (position - focus) * float2(1.0 / 58.0, 1.0 / 31.0);
    float pool = exp(-dot(landing, landing));
    float core = 0.66 * exp(-length(d) / 37.0);
    float air = 0.62 * shaft + 0.86 * pool;

    // Two depths of floating pollen, concentrated at the landing.
    float motes = 0.0;
    if (air > 0.01) for (int l = 0; l < 2; l++) {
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

    float header = max(0.175, 166.0 / h);
    float top = 1.0 - smoothstep(header, header + 0.10, uv.y);
    float edge = abs(position.x / max(size.x, 1.0) - 0.5) * 2.0;
    float penumbra = born * fade * (1.0 - cone) * exp(-0.26 * r2);
    float shadeAmount = grade * (0.12 * top + edge * edge * 0.105
                                 + 0.40 * smoothstep(0.51, 0.91, uv.y)
                                 + (0.24 + 0.20 * (1.0 - travel)) * penumbra * (1.0 - top));
    float exposure = (core + shaft * (1.48 - 0.97 * travel) + pool * 0.43) * strength;
    float la = 1.0 - exp(-exposure);
    float sparkle = saturate(motes * sqrt(air) * dust);
    la = mix(la, 0.96, sparkle) * (1.0 - 0.86 * top);
    half3 lightColor = mix(warm.rgb, half3(1.0, 0.995, 0.98), half(saturate(core + sparkle)));
    float dither = (hash21(position) - 0.5) / 255.0;
    float alpha = saturate(la + shadeAmount * (1.0 - la) + dither);
    half3 rgb = lightColor * half(la) + shade.rgb * half(shadeAmount * (1.0 - la));
    return half4(rgb, half(alpha));
}

// Two columns of matching ambient and backlit renders. Each tuft has a soft rear
// layer and a sharp front layer. Move the tips independently, keeping roots fixed.
[[ stitchable ]] half4 slMeadow(float2 position, half4 color, float2 size,
                                 texture2d<half> atlas, float time, float spotX, float amount) {
    constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    bool right = position.x > size.x * 0.5;
    float width = right ? min(120.0, size.x * 0.43) : min(88.0, size.x * 0.32);
    float center = right ? size.x - width * 0.5 - 8.0 : width * 0.5 + 10.0;
    float2 uv = (position - float2(center, size.y - 7.0)) * float2(1.0, 2.5) / width + float2(0.5, 0.75);
    if (uv.x <= 0.0 || uv.x >= 1.0 || uv.y <= 0.0 || uv.y >= 1.0) return half4(0.0h);

    float distance = (position.x - spotX) / 64.0;
    float light = amount * (0.10 + 0.90 * exp(-distance * distance));
    float tip = 1.0 - smoothstep(0.1, 0.74, uv.y);
    half4 plant = half4(0.0h);
    for (int i = 0; i < 2; ++i) {
        float phase = time * 2.35 + position.x * 0.085 + float(i) * 1.8;
        float2 bend = float2(0.016 * sin(phase) - 0.014 * distance, 0.036 + 0.009 * cos(phase));
        float2 local = clamp(uv + bend * tip * light, 0.004, 0.996);
        float row = (right ? 2.0 : 0.0) + float(i);
        float2 coord = (local + float2(0.0, row)) * float2(0.5, 0.25);
        half4 leaf = atlas.sample(linearSampler, coord);
        if (light > 0.001) {
            half4 sunlit = atlas.sample(linearSampler, coord + float2(0.5, 0.0));
            leaf = mix(leaf, sunlit, half(light * (0.60 + 0.28 * tip)));
        }
        plant = leaf + plant * (1.0h - leaf.a);
    }
    return plant;
}
