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

// Distances are in screen points. Only the near field is pinned to the UI anchor.
// grade = vignette strength, sink = how far the sky outside the light is pressed down (descent).
[[ stitchable ]] half4 slTyndallBeam(float2 position, half4 color, float2 size, float time,
                                     float2 sun, float2 focus, float slope, float landing, float strength,
                                     half4 warm, half4 shade, float dust, float grade, float sink) {
    using namespace sltyndall;
    float h = max(size.y, 1.0);
    float2 uv = position / h;
    float w = max(size.x, 1.0);
    float2 d = position - sun;
    float2 delta = position - focus;
    float travel = saturate(d.y / max(focus.y - sun.y, 1.0));
    float scale = clamp(w / 393.0, 0.82, 1.25);
    float radius = scale * (79.0 + 52.0 * uv.y);
    float across = (d.x + slope * d.y) / radius;
    // Let the penumbra bridge the gap when the near and far fields diverge.
    float offset = clamp((focus.x - sun.x + slope * (focus.y - sun.y)) / (120.0 * scale), -1.0, 1.0);
    float spread = abs(offset) * travel * travel;
    float shaft = 0.0, penumbra = 0.0, spill = 0.0, contact = 0.0;

    if (delta.y < 195.0 * scale) {
        // Both the drifting vapour and the long cloud breaks live in sky coordinates.
        // Steering changes their exposure, never the directions of their shadows.
        float2 p = position / (91.0 * scale) + float2(0.034, -0.013) * time;
        float billow = noise2(p);
        float folds = noise2(float2(p.x + p.y, p.y - p.x) * 1.73 + 0.67 * billow);
        float cloud = 0.62 * billow + 0.38 * folds;
        float shear = cloud - 0.5;
        float skyX = (position.x + position.y * 0.43 - w) / (scale * (29.0 + uv.y * 48.0));
        float breaks = noise2(float2(skyX + time * 0.043 + 0.34 * shear, p.y * 0.29));
        float gauze = noise2(float2(skyX * 2.27 - time * 0.029 + 0.50 * shear, p.y * 0.42));
        float light = smoothstep(0.10, 0.91, 0.63 * breaks + 0.37 * gauze + 0.26 * shear);

        // A broad penumbra falls away into the open sky and past the nearest cloud bank.
        float side = across + 0.41 * shear - 0.19 * offset * travel * travel;
        float width = 1.0 + 0.44 * shear + 0.13 * (folds - 0.5) + 0.43 * spread;
        float ray = side / width;
        float feather = exp(-0.82 * ray * ray);
        float veil = 1.0 - smoothstep(-184.0, 136.0, delta.y / scale - 114.0 * shear);
        float rim = smoothstep(-0.05, 0.26, (size.x - position.x) / w + 0.065 * shear);
        float opening = 0.42 * feather + 0.58 * feather * feather * feather;
        float density = (0.72 + 0.61 * shear) + (0.77 - 0.43 * travel * travel) * (light - 0.5);
        shaft = veil * opening * density * mix(0.16, 1.0, rim) * (1.0 - 0.32 * spread);
        penumbra = 0.23 * veil * feather * (1.0 - light);

        // A closer, slanted pool tracks the exact word or blade even at the edge of the screen.
        float tail = delta.y / (scale * (delta.y < 0.0 ? 118.0 : 60.0));
        float wake = (delta.x + (0.31 - 0.32 * offset) * delta.y) / (scale * (62.0 + 43.0 * abs(tail)));
        float fog = exp(-tail * tail - wake * wake) * (1.0 - smoothstep(1.8, 2.7, tail));
        // Keep the near field centred on the glyph. Cloud cuts belong to the wider penumbra.
        float2 contactUV = float2(delta.x + 0.18 * delta.y, delta.y) / (scale * float2(45.0, 31.0));
        contact = exp(-dot(contactUV, contactUV));
        spill = fog * (0.38 + 0.86 * cloud) + (0.53 + landing) * fog * fog * fog;
        penumbra += 0.50 * fog * (1.0 - fog) * (1.0 + shear);
    }
    float2 haze = float2((d.x + 0.44 * d.y) / 132.0, d.y / 152.0);
    float core = 0.28 * exp(-dot(haze, haze));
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
        float depth = 0.73 + 0.27 * sin(time * 0.58 + r.y * 6.28 + fl);
        motes += m * (0.31 + fl * 0.075) * depth;
    }

    float header = max(0.175, 166.0 / h);
    float top = 1.0 - smoothstep(header * 0.64, header + 0.17, uv.y);
    float edge = abs(position.x / w - 0.5) * 2.0;
    // The daytime wordmark switches to light ink at contrast 0.5 (sink = 0.34).
    float title = (1.0 - smoothstep(0.60 * header, 1.26 * header, uv.y))
                * (1.0 - smoothstep(0.40, 0.86, position.x / w));
    float ink = title * smoothstep(0.18, 0.34, sink);
    float headroom = 1.0 - 0.90 * ink;
    float shadeAmount = grade * (0.12 * top + 0.115 * ink + edge * edge * 0.105
                                 + 0.40 * smoothstep(0.51, 0.91, uv.y)
                                 + (0.24 + 0.20 * (1.0 - travel)) * penumbra * (1.0 - top));
    // Descent: everything the light does not reach sinks; the shaft and its spill stay alive.
    float glowMask = headroom * saturate(1.4 * core + 0.94 * shaft + 0.8 * spill);
    shadeAmount = min(0.9, shadeAmount + sink * (0.78 + 0.22 * smoothstep(0.35, 1.0, uv.y)) * (1.0 - glowMask));
    float scattered = core + shaft * (1.21 - 0.51 * travel) + spill * 0.59;
    float focusLight = 1.02 + 0.15 * contact + 0.11 * pow(contact, 5.0) + 0.52 * landing;
    float exposure = mix(scattered, focusLight, contact) * strength;
    float la = 1.0 - exp(-exposure);
    float pollen = saturate(motes * sqrt(air) * dust * (1.0 - 0.52 * saturate(spill)));
    // Keep the header calm except right at the corner opening.
    pollen *= 1.0 - 0.85 * contact;
    la = headroom * mix(la, 0.90, pollen) * (1.0 - 0.6 * top * smoothstep(110.0, 240.0, length(d)));
    half3 lightColor = mix(warm.rgb, half3(1.0, 0.995, 0.98), half(saturate(core + 0.6 * spill + pollen)));
    float dither = (hash21(position) - 0.5) / 255.0;
    // Dither the shade before compositing so RGB stays premultiplied at the feathered edges.
    half veilAlpha = half(saturate(shadeAmount + dither) * (1.0 - la));
    return half4(lightColor * half(la) + shade.rgb * veilAlpha, half(la) + veilAlpha);
}

// SwiftUI draws each transparent PNG layer. Only displace its texels, never synthesize alpha.
[[ stitchable ]] float2 slMeadow(float2 position, float2 size, float cycle,
                                  float spotX, float amount, float layer) {
    float u = position.x / max(size.x, 1.0);
    float height = size.y * 0.75 - position.y;
    float distance = (position.x - spotX) / (64.0 - layer * 8.0);
    float light = amount * exp(-distance * distance);
    float phase = cycle * 6.2831853;
    float tide = phase * 6.0 + 0.24 * sin(phase * 3.0) + 0.13 * sin(phase * 2.0);
    float swell = sin(phase * 2.0 + u * 11.0 - layer * 0.72);
    float buds = 0.5 + 0.5 * sin(phase * 9.0 - u * 26.0 + 0.82 * swell - layer * 0.79);
    float crest = 0.5 - 0.37 * cos(tide - layer * 0.29);
    float delta = (u - crest + 0.034 * swell) / (0.265 + 0.03 * layer);
    float growth = mix(0.20 + 0.28 * buds * buds, 0.94 + 0.06 * buds, exp(-delta * delta));

    // Tips trail the stem. The short flowers and moss respond later than the tall blades.
    float tip = smoothstep(0.0, 24.0, height);
    float lag = 0.46 * layer + 0.57 * tip;
    float wind = sin(phase * 17.0 - u * 10.0 - lag) + 0.34 * sin(phase * 31.0 - u * 21.0 - 1.5 * lag);
    float rustle = sin(phase * 39.0 - u * 46.0 + layer * 2.2 - tip);
    float front = 0.5 + 0.5 * sin(phase * 2.0 - u * 4.2 - layer * 0.55);
    float gust = (wind + (0.27 + 0.11 * light) * rustle) * (0.64 + 0.62 * front * front);
    float reach = layer < 0.5 ? 17.0 : (layer < 1.5 ? 13.5 : 1.6);
    float lift = (growth - 1.0) * reach + light * (0.73 - 0.5 * growth) * reach;
    float sway = (1.0 + 0.54 * light) * (2.05 - 0.38 * layer) * gust;
    float lean = light * (3.2 - 0.9 * layer);
    float rise = lift * smoothstep(0.0, 16.0, height) + tip * (0.45 * rustle - 0.26 * gust * gust);
    return position + float2(-tip * (sway + lean), rise);
}

// Local to the ink canvas. The 240 × 106 pen coordinates keep the wisp on the same strokes as the mark scales.
[[ stitchable ]] half4 slSignatureMist(float2 position, half4 ink, float2 size, float phase,
                                        float light, float lightInk, float opacity) {
    using namespace sltyndall;
    float scale = max(0.001, min(size.x / 240.0, size.y / 106.0));
    float2 p = (position - float2(0.0, (size.y - 106.0 * scale) * 0.5)) / scale;
    float t = 6.2831853 * phase;
    float2 q = p - float2(14.0 * sin(t), 2.5 * cos(t * 2.0));
    float2 wind = float2(cos(t), sin(t));
    float2 v = q / float2(21.0, 15.0);
    float billow = noise2(v + wind * 0.28);
    float lace = noise2(v * 2.45 + billow + wind * 0.43);
    float grain = noise2(v * 5.8 + lace * 0.6);
    float vapour = 0.41 * billow + 0.35 * lace + 0.24 * grain;

    q.y += 22.0 * (billow - 0.5) + (0.5 - lace) * (10.0 + 24.0 * light);
    float2 plume = (q - float2(130.0, 32.0)) / float2(57.0, 17.0);
    plume.y += 0.40 * plume.x;
    float2 tail = (q - float2(184.0, 61.0)) / float2(43.0, 13.0);
    float veil = exp(-dot(plume, plume)) + 0.82 * exp(-dot(tail, tail));
    float edge = min(min(p.x, 240.0 - p.x), min(p.y, 106.0 - p.y));
    float fog = smoothstep(0.245, 0.71, vapour + 0.11 * veil) * veil * smoothstep(0.0, 13.0, edge);
    float breath = 0.96 + 0.04 * sin(2.0 * t + 0.75);
    float clearing = smoothstep(0.0, 1.0, light);
    float density = opacity * breath * (0.74 - 0.35 * lightInk) * (1.0 - 0.96 * clearing);
    half alpha = half(saturate(fog * density)) * (1.0h - 0.42h * ink.a);
    half3 mist = mix(half3(1.0, 0.99, 0.96), half3(0.64, 0.71, 0.74), half(lightInk));

    float sweep = (p.x + 0.42 * p.y - 82.0 - 94.0 * light - 17.0 * sin(t * 2.0)) / 32.0;
    half reflection = half(light * (0.20 + 0.34 * lightInk) * exp(-sweep * sweep));
    half3 silver = half3(1.0, 0.945, 0.82);
    half3 colour = mix(ink.rgb, silver * ink.a, reflection);
    return half4(colour * (1.0h - alpha) + mist * alpha, ink.a + (1.0h - ink.a) * alpha);
}
