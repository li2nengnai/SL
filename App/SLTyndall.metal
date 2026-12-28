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

// All distances are in screen points with the axis pinned to the UI anchor.
// grade = vignette strength, sink = how far the sky outside the light is pressed down (descent).
[[ stitchable ]] half4 slTyndallBeam(float2 position, half4 color, float2 size, float time,
                                     float2 sun, float2 focus, float strength,
                                     half4 warm, half4 shade, float dust, float grade, float sink) {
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
    // A broad, diffuse opening blends into the existing shaft before midspan.
    float mouth = 1.0 - smoothstep(-0.22, 0.44, forward / span);
    float aperture = clamp(size.x * 0.245, 70.0, 108.0);
    float radius = mix(16.0, aperture, travel) + 0.36 * aperture * mouth;
    float across = lateral / radius;
    float beyond = forward - span;
    float shaft = 0.0, penumbra = 0.0, spill = 0.0;
    if (forward > -142.0 && beyond < 210.0 && abs(across) < 4.6) {
        // Advection in screen space keeps cloud shadows drifting independently of the aim.
        float2 p = position / 87.0 + float2(0.044, -0.019) * time;
        float billow = noise2(p);
        float folds = noise2(float2(p.x + p.y, p.y - p.x) * 1.83 + 0.78 * billow);
        float wisps = noise2(p * 6.5 + float2(folds, billow) + float2(-0.05, 0.02) * time);
        float cloud = 0.50 * billow + 0.34 * folds + 0.16 * wisps;
        float shear = cloud - 0.5;
        float open = mix(smoothstep(-98.0, 105.0, forward + 74.0 * shear), 1.0,
                         smoothstep(0.30, 0.44, travel));
        float veil = open * (1.0 - smoothstep(-74.0, 110.0, beyond - 104.0 * shear));

        // Two unequal gaps in one aperture. Their projections fray and lose contrast in the mist.
        float drift = sin(0.23 * time + 1.7 * travel);
        float ray = across + 0.085 * drift + (0.14 + 0.31 * abs(across)) * shear;
        float left = smoothstep(-1.46 - 1.18 * shear, -0.10, ray);
        float right = 1.0 - smoothstep(0.16, 0.62 + 0.85 * folds, ray);
        float opening = left * right;
        float slit = (ray + 0.47 + 0.06 * drift) / (0.12 + 0.12 * folds);
        float seam = (ray - 0.29 + 0.065 * cos(0.17 * time)) / (0.072 + 0.092 * billow);
        float gaps = (0.58 + 0.34 * folds) * exp(-slit * slit)
                   + (0.25 + 0.48 * wisps) * exp(-seam * seam);
        float split = smoothstep(0.04, 0.27, travel - 0.08 * shear)
                    * (1.0 - 0.92 * smoothstep(0.60, 1.0, travel + 0.22 * shear));
        float transmission = 1.0 - gaps * split;
        float fringe = exp(-0.68 * ray * ray);
        shaft = veil * (0.88 * opening * transmission + 0.15 * fringe) * (0.33 + 1.30 * cloud);
        penumbra = veil * (1.0 - mouth) * (1.0 - opening * (0.12 + 0.88 * transmission)) * exp(-0.33 * ray * ray) * (1.3 - 0.74 * cloud);

        // Scatter past the anchor along the incident direction, with a longer, ragged lee side.
        float tail = beyond / (beyond < 0.0 ? 99.0 : 68.0);
        float wake = lateral / (65.0 + 24.0 * max(0.0, tail)) + 0.35 * tail + 0.45 * shear;
        float fog = exp(-tail * tail - wake * wake);
        spill = fog * (0.48 + 1.15 * cloud) + 0.52 * fog * fog * fog;
        penumbra += 0.58 * fog * (1.0 - fog) * (1.0 + shear);
    }
    float2 haze = float2(lateral / 93.0, (forward + 23.0) / 78.0);
    float core = mix(0.58 * exp(-length(d) / 37.0), 0.26 * exp(-dot(haze, haze)),
                     1.0 - smoothstep(0.12, 0.42, travel));
    float air = 0.62 * shaft + 0.32 * spill;

    // Two depths of floating pollen, kept faint over the type.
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
        motes += m * (0.32 + fl * 0.09);
    }

    float header = max(0.175, 166.0 / h);
    float top = 1.0 - smoothstep(header, header + 0.10, uv.y);
    float edge = abs(position.x / max(size.x, 1.0) - 0.5) * 2.0;
    float shadeAmount = grade * (0.12 * top + edge * edge * 0.105
                                 + 0.40 * smoothstep(0.51, 0.91, uv.y)
                                 + (0.24 + 0.20 * (1.0 - travel)) * penumbra * (1.0 - top));
    // Descent: everything the light does not reach sinks; the shaft and its spill stay alive.
    float glowMask = saturate(1.4 * core + 1.15 * shaft + 0.8 * spill);
    shadeAmount = min(0.9, shadeAmount + sink * (0.78 + 0.22 * smoothstep(0.35, 1.0, uv.y)) * (1.0 - glowMask));
    float exposure = (core + shaft * (1.55 - 1.06 * travel) + spill * 0.56) * strength;
    float la = 1.0 - exp(-exposure);
    float pollen = saturate(motes * sqrt(air) * dust * (1.0 - 0.52 * saturate(spill)));
    // Keep the header calm except right at the corner opening.
    la = mix(la, 0.90, pollen) * (1.0 - 0.6 * top * smoothstep(110.0, 240.0, length(d)));
    half3 lightColor = mix(warm.rgb, half3(1.0, 0.995, 0.98), half(saturate(core + 0.6 * spill + pollen)));
    float dither = (hash21(position) - 0.5) / 255.0;
    float alpha = saturate(la + shadeAmount * (1.0 - la) + dither);
    half3 rgb = lightColor * half(la) + shade.rgb * half(shadeAmount * (1.0 - la));
    return half4(rgb, half(alpha));
}

// SwiftUI draws each transparent PNG layer. Only displace its texels, never synthesize alpha.
[[ stitchable ]] float2 slMeadow(float2 position, float2 size, float cycle,
                                  float spotX, float amount, float layer) {
    float u = position.x / max(size.x, 1.0);
    float height = size.y * 0.75 - position.y;
    float distance = (position.x - spotX) / 60.0;
    float light = amount * exp(-distance * distance);
    float phase = cycle * 6.2831853;
    float tide = phase * 6.0 + 0.24 * sin(phase * 3.0) + 0.13 * sin(phase * 2.0);
    float buds = 0.5 + 0.5 * sin(phase * 9.0 - u * 26.0 + 0.82 * sin(phase * 2.0 + u * 11.0));
    float wind = sin(phase * 17.0 - u * 10.0) + 0.36 * sin(phase * 31.0 - u * 23.0);
    float tip = smoothstep(0.0, 24.0, height);
    float crest = 0.5 - 0.37 * cos(tide - layer * 0.29);
    float delta = (u - crest) / (0.265 + 0.03 * layer);
    float growth = mix(0.17 + 0.29 * buds * buds, 1.0, exp(-delta * delta));
    float rustle = sin(phase * 39.0 - u * 54.0 + layer * 2.2);
    // Gust fronts roll left to right; back layers answer a beat later for parallax.
    float front = 0.5 + 0.5 * sin(phase * 2.0 - u * 4.2 - layer * 0.55);
    float gust = (wind + (0.38 + 0.19 * light) * rustle) * (0.5 + 0.8 * front * front);
    float reach = layer < 0.5 ? 17.0 : (layer < 1.5 ? 13.5 : 1.6);
    float lift = (growth - 1.0) * reach + light * (0.73 - 0.5 * growth) * reach;
    float sway = (1.0 + 0.54 * light) * (2.05 - 0.38 * layer) * gust;
    // Blades lean toward the top-right opening while lit.
    float lean = light * (3.2 - 0.9 * layer);
    float rise = lift * smoothstep(0.0, 7.0, height) + tip * (0.49 * rustle - 0.24 * gust * gust);
    return position + float2(-tip * (sway + lean), rise);
}
