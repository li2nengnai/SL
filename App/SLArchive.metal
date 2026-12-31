#include <metal_stdlib>
#include <simd/simd.h>
using namespace metal;

// SkyLine V3.0 Native Curved Glass Archive & Morph Shaders (Main SL target only).
// All symbols live in `slarchive` or carry the `slArchive_` prefix to avoid collisions with SLTyndall.metal.

namespace slarchive {

struct GlobalUniforms {
    float4 viewportAndScale;    // xy = stageSizePt, z = pixelsPerPoint, w = timeSec
    float4 opticalBounds;       // xy = minValidUV, zw = maxValidUV
    float4 inspectTransform;    // x = zoomScale, y = shiftXPt, z = shiftYPt, w = backdropAlpha
    float4 inspectPivotAndBlur; // xy = pivotPt, z = focalLightWeight, w = lowPowerFlag
    float4 focalLightColor;     // xyz = linear RGB, w = intensity
    float4 focalDarkColor;      // xyz = linear RGB, w = unused
    float4 focalCenterAndRad;   // xy = focalScreenPt, zw = glowRadiusPt (halfWidth, halfHeight)
};

struct SliceUniforms {
    float4 centerAndScale;      // x = X_pt, y = Y_pt, z = Z_pt, w = f_pt
    float4 sizeAndAngles;       // x = halfW_pt, y = halfH_pt, z = yawRad, w = pitchRad
    float4 shapeParams;         // x = cornerRadius_pt, y = bScale, z = curvatureWeight, w = blackBacking
    float4 opticalParams;       // x = focusWeight, y = alpha, z = spillGain, w = bevelWeight
    float4 sigmaAAndSign;       // xyz = sigmaA (/pt), w = signedDistanceSign (-1 left, +1 right, 0 focal)
    float4 themeLight;          // xyz = linear RGB, w = drawPassMode (0 = backPlate, 1 = frontGlass, 2 = sideWall)
    float4 themeDark;           // xyz = linear RGB, w = sliceOpacityBoost
    float4 originAndViewport;   // xy = stageOriginInFullViewportPt, zw = totalViewportPt
};

struct PageUniforms {
    float4 centerAndScale;      // x = X_pt, y = Y_pt, z = Z_pt, w = f_pt
    float4 sizeAndAngles;       // x = halfW_pt, y = halfH_pt, z = yawRad, w = pitchRad
    float4 pageTransform;       // x = liftPt, y = shiftXPt, z = localYawRad, w = rollRad
    float4 pageBendAndDepth;    // x = tipBendPt, y = localZOffsetPt, z = cornerRadiusPt, w = pocketBottomLocalY
    float4 lightColor;          // xyz = linear RGB, w = alpha
    float4 darkColor;           // xyz = linear RGB, w = tierIndex (0 front, 1 mid, 2 back)
    float4 originAndViewport;   // xy = stageOriginInFullViewportPt, zw = totalViewportPt
};

struct BlurUniforms {
    float4 texelAndDir;         // xy = 1/texSizePx, zw = blurDir
    float4 params;              // x = sigmaPx, y = radius, z = gain, w = unused
};

struct LabelUniforms {
    float4 rectPt;              // x = centerX, y = centerY, z = halfW, w = halfH
    float4 style;               // x = cornerRadius, y = cardOpacity, z = textOpacity, w = milkyTint
    float4 viewportAndFlags;    // xy = totalViewportPt, z = pixelsPerPoint, w = mode (0 = floatingLabel, 1 = morphButtonGlyph)
    float4 accentLinear;        // xyz = linear RGB, w = refractPt
};

struct MeshVertex {
    float4 uvAndSide; // x = u (-1..1), y = v (-1..1), z = sideSign (+1 front, -1 back, 0 sidewall), w = wallParam (0..1 around perimeter)
    float4 wallMeta;  // x = frontBackSign (+1/-1 for sidewall), y = unused, z = unused, w = unused
};

inline float3 rotateYawPitch(float3 p, float yaw, float pitch) {
    float cy = cos(yaw), sy = sin(yaw);
    float3 r1 = float3(cy * p.x + sy * p.z, p.y, -sy * p.x + cy * p.z);
    float cx = cos(pitch), sx = sin(pitch);
    return float3(r1.x, cx * r1.y - sx * r1.z, sx * r1.y + cx * r1.z);
}

inline float2 projectPointToScreenPt(
    float3 rotatedLocal,
    float3 centerXYZ,
    float f,
    float4 inspectTransform,
    float2 inspectPivot,
    float2 stageOrigin
) {
    float denom = max(f * 0.15, f - centerXYZ.z - rotatedLocal.z);
    float2 pStage = float2(
        centerXYZ.x + f * rotatedLocal.x / denom,
        centerXYZ.y - f * rotatedLocal.y / denom
    );
    float zoom = inspectTransform.x;
    float2 pZoomed = inspectPivot + (pStage - inspectPivot) * zoom + inspectTransform.yz;
    return stageOrigin + pZoomed;
}

inline float4 screenPtToNDC(float2 screenPt, float2 totalViewportPt) {
    float2 uv = screenPt / max(totalViewportPt, float2(1.0));
    return float4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0, 1.0);
}

// Signed distance to a rounded rectangle centered at origin with half-extents b and corner radius r.
inline float sdRoundedBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - max(b - float2(r), float2(0.0));
    return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

inline float2 sdRoundedBoxGrad(float2 p, float2 b, float r) {
    float eps = 0.35;
    float dx = sdRoundedBox(p + float2(eps, 0.0), b, r) - sdRoundedBox(p - float2(eps, 0.0), b, r);
    float dy = sdRoundedBox(p + float2(0.0, eps), b, r) - sdRoundedBox(p - float2(0.0, eps), b, r);
    float2 g = float2(dx, dy);
    float len = length(g);
    return len > 1e-5 ? (g / len) : float2(0.0, 1.0);
}

// Evaluates point and outward 2D normal on rounded rectangle perimeter for parameter t in [0, 1).
inline void roundedRectPerimeter(float t, float2 halfSize, float radius, thread float2 &outPos, thread float2 &outNorm) {
    float r = min(radius, min(halfSize.x, halfSize.y) * 0.98);
    float sx = max(0.0, halfSize.x - r);
    float sy = max(0.0, halfSize.y - r);
    float arcLen = 1.57079632 * r;
    float topLen = 2.0 * sx;
    float sideLen = 2.0 * sy;
    float total = max(1e-4, 2.0 * topLen + 2.0 * sideLen + 4.0 * arcLen);
    float d = fract(t) * total;

    // 1. Top edge (left to right)
    if (d < topLen) {
        outPos = float2(-sx + d, halfSize.y);
        outNorm = float2(0.0, 1.0);
        return;
    }
    d -= topLen;
    // 2. Top-right arc
    if (d < arcLen) {
        float a = 1.57079632 - (d / max(r, 1e-4));
        outNorm = float2(cos(a), sin(a));
        outPos = float2(sx, sy) + r * outNorm;
        return;
    }
    d -= arcLen;
    // 3. Right edge (top to bottom)
    if (d < sideLen) {
        outPos = float2(halfSize.x, sy - d);
        outNorm = float2(1.0, 0.0);
        return;
    }
    d -= sideLen;
    // 4. Bottom-right arc
    if (d < arcLen) {
        float a = -(d / max(r, 1e-4));
        outNorm = float2(cos(a), sin(a));
        outPos = float2(sx, -sy) + r * outNorm;
        return;
    }
    d -= arcLen;
    // 5. Bottom edge (right to left)
    if (d < topLen) {
        outPos = float2(sx - d, -halfSize.y);
        outNorm = float2(0.0, -1.0);
        return;
    }
    d -= topLen;
    // 6. Bottom-left arc
    if (d < arcLen) {
        float a = -1.57079632 - (d / max(r, 1e-4));
        outNorm = float2(cos(a), sin(a));
        outPos = float2(-sx, -sy) + r * outNorm;
        return;
    }
    d -= arcLen;
    // 7. Left edge (bottom to top)
    if (d < sideLen) {
        outPos = float2(-halfSize.x, -sy + d);
        outNorm = float2(-1.0, 0.0);
        return;
    }
    d -= sideLen;
    // 8. Top-left arc
    float a = 3.14159265 - (d / max(r, 1e-4));
    outNorm = float2(cos(a), sin(a));
    outPos = float2(-sx, sy) + r * outNorm;
}

// Soft highlight shoulder compression: preserves darks and saturation for luminance <= 1.0.
inline float3 shoulderToneMap(float3 c) {
    float3 x = max(c, float3(0.0));
    float lum = dot(x, float3(0.2126, 0.7152, 0.0722));
    if (lum <= 1.0) { return x; }
    float knee = 1.0 + (lum - 1.0) / (1.0 + 0.65 * (lum - 1.0));
    return x * (knee / max(lum, 1e-5));
}

// Evaluates the two camera-space rectangular soft strip lights from Spec 5.3.
inline float3 evaluateStripEnvironment(float3 reflDir) {
    float3 r = normalize(reflDir);

    // Strip 1: Top-left key strip normalize(-0.55, 0.78, 0.31), intensity 1.0
    float3 l1 = normalize(float3(-0.55, 0.78, 0.31));
    float3 s1Long = normalize(cross(l1, float3(0.0, 0.0, 1.0)));
    float3 s1Short = normalize(cross(l1, s1Long));
    float angShort1 = abs(asin(clamp(dot(r, s1Short), -1.0, 1.0)));
    float angLong1 = abs(asin(clamp(dot(r, s1Long), -1.0, 1.0)));
    float front1 = smoothstep(-0.08, 0.25, dot(r, l1));
    float longMask1 = exp(-pow(angLong1 / 0.52, 2.0));
    float core1 = exp(-pow(angShort1 / 0.0279, 2.0));      // 1.6 deg narrow peak
    float shoulder1 = exp(-pow(angShort1 / 0.1396, 2.0));  // 8.0 deg wide shoulder
    float keyVal = front1 * longMask1 * (1.28 * core1 + 0.34 * shoulder1);

    // Strip 2: Right-back rim strip normalize(0.86, 0.18, -0.47), intensity 0.36
    float3 l2 = normalize(float3(0.86, 0.18, -0.47));
    float3 s2Long = normalize(cross(l2, float3(0.0, 1.0, 0.0)));
    float3 s2Short = normalize(cross(l2, s2Long));
    float angShort2 = abs(asin(clamp(dot(r, s2Short), -1.0, 1.0)));
    float angLong2 = abs(asin(clamp(dot(r, s2Long), -1.0, 1.0)));
    float front2 = smoothstep(-0.18, 0.20, dot(r, l2));
    float longMask2 = exp(-pow(angLong2 / 0.60, 2.0));
    float core2 = exp(-pow(angShort2 / 0.032, 2.0));
    float shoulder2 = exp(-pow(angShort2 / 0.16, 2.0));
    float fillVal = 0.36 * front2 * longMask2 * (1.10 * core2 + 0.30 * shoulder2);

    // Subtle cool-neutral ambient studio reflection (#D9DAE2 linear ~ 0.695, 0.701, 0.760)
    float3 studioTint = float3(0.86, 0.89, 0.96);
    float3 baseEnv = float3(0.012, 0.013, 0.018) * (0.45 + 0.55 * saturate(r.y * 0.5 + 0.5));
    return baseEnv + studioTint * (keyVal + fillVal);
}

} // namespace slarchive

using namespace slarchive;

// MARK: - 1. Fullscreen Quad Vertex & Utility Fragment Passes

struct SLArchiveFullscreenOut {
    float4 position [[position]];
    float2 uv;
};

vertex SLArchiveFullscreenOut slArchive_fullscreenVertex(uint vid [[vertex_id]]) {
    constexpr float2 pos[4] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2( 1.0,  1.0)
    };
    constexpr float2 uvs[4] = {
        float2(0.0, 1.0),
        float2(1.0, 1.0),
        float2(0.0, 0.0),
        float2(1.0, 0.0)
    };
    SLArchiveFullscreenOut out;
    out.position = float4(pos[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

// Deep near-black optical stage void (#09080C -> #100F14 -> #08080B) with localized focal glow behind array only.
fragment float4 slArchive_backdropFragment(
    SLArchiveFullscreenOut in [[stage_in]],
    constant GlobalUniforms &u [[buffer(0)]]
) {
    float alpha = saturate(u.inspectTransform.w);
    if (alpha <= 0.001) {
        return float4(0.0);
    }

    // sRGB #09080C, #100F14, #08080B converted to linear RGB
    const float3 topCol = float3(0.00273, 0.00243, 0.00368);
    const float3 midCol = float3(0.00518, 0.00478, 0.00699);
    const float3 botCol = float3(0.00243, 0.00243, 0.00335);

    float y = in.uv.y;
    float3 voidCol = (y < 0.5)
        ? mix(topCol, midCol, smoothstep(0.0, 0.5, y))
        : mix(midCol, botCol, smoothstep(0.5, 1.0, y));

    // Localized soft glow behind glass array ONLY (width ~0.56W, height ~0.22H), rapid falloff into dark void
    float2 screenPt = in.uv * u.viewportAndScale.xy;
    float2 rel = (screenPt - u.focalCenterAndRad.xy) / max(u.focalCenterAndRad.zw, float2(12.0));
    float r2 = dot(rel, rel);
    float localizedGlow = exp(-1.65 * r2) * u.inspectPivotAndBlur.z * u.focalLightColor.w;
    float3 col = voidCol + u.focalLightColor.rgb * (0.045 * localizedGlow);

    return float4(col * alpha, alpha);
}

fragment float4 slArchive_copyFragment(
    SLArchiveFullscreenOut in [[stage_in]],
    texture2d<float> srcTex [[texture(0)]]
) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    return srcTex.sample(s, in.uv);
}

// Separable Gaussian blur pass (used for 1.3pt inner glass fog, 3.5pt label frost, 9pt & 26pt spill bloom).
fragment float4 slArchive_blurFragment(
    SLArchiveFullscreenOut in [[stage_in]],
    texture2d<float> srcTex [[texture(0)]],
    constant BlurUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float sigma = max(0.35, u.params.x);
    int radius = clamp(int(round(u.params.y)), 1, 24);
    float2 stepUV = u.texelAndDir.xy * u.texelAndDir.zw;
    float invTwoSigmaSq = 0.5 / (sigma * sigma);

    float4 sum = srcTex.sample(s, in.uv);
    float weightSum = 1.0;

    for (int i = 1; i <= radius; ++i) {
        float fi = float(i);
        float w = exp(-(fi * fi) * invTwoSigmaSq);
        float2 off = stepUV * fi;
        sum += (srcTex.sample(s, in.uv + off) + srcTex.sample(s, in.uv - off)) * w;
        weightSum += 2.0 * w;
    }

    return (sum / max(weightSum, 1e-5)) * u.params.z;
}

// Final linear -> sRGB present pass with highlight shoulder compression and premultiplied alpha output.
fragment float4 slArchive_presentFragment(
    SLArchiveFullscreenOut in [[stage_in]],
    texture2d<float> linearTex [[texture(0)]]
) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    float4 px = linearTex.sample(s, in.uv);
    float a = saturate(px.a);
    if (a <= 1e-4) {
        return float4(0.0);
    }
    float3 unpremul = px.rgb / max(a, 1e-4);
    float3 mapped = shoulderToneMap(unpremul);
    return float4(mapped * a, a);
}

// MARK: - 2. Curved Inner Paper Sheet Pass (3-Layer Staggered Pages + Spill Radiation Source)

struct SLArchivePageOut {
    float4 position [[position]];
    float2 localXY;
    float2 uv;          // [0, 1] x [0, 1], y=0 foot, y=1 top
    float3 viewNormal;
    float3 viewPos;
};

vertex SLArchivePageOut slArchive_pageVertex(
    const device MeshVertex *verts [[buffer(0)]],
    uint vid [[vertex_id]],
    constant GlobalUniforms &g [[buffer(1)]],
    constant PageUniforms &p [[buffer(2)]]
) {
    MeshVertex mv = verts[vid];
    float u = mv.uvAndSide.x;
    float v = mv.uvAndSide.y;
    float t = clamp((v + 1.0) * 0.5, 0.0, 1.0); // 0 at foot, 1 at top

    float halfW = p.sizeAndAngles.x;
    float halfH = p.sizeAndAngles.y;

    // Base local coordinates anchored at bottom center hinge (0, -halfH)
    float lx = halfW * u;
    float lyFromFoot = (2.0 * halfH) * t;
    float tipBend = p.pageBendAndDepth.x;
    // Deflection concentrated at free top edge via t^2 (Spec 5.5)
    float lz = tipBend * t * t;

    // Planar roll around bottom-center hinge
    float roll = p.pageTransform.w;
    float cr = cos(roll), sr = sin(roll);
    float rx = cr * lx - sr * lyFromFoot;
    float ryFromFoot = sr * lx + cr * lyFromFoot;

    // Local yaw around vertical axis through hinge
    float lyaw = p.pageTransform.z;
    float cy = cos(lyaw), sy = sin(lyaw);
    float3 hinged = float3(
        cy * rx + sy * lz + p.pageTransform.y,
        -halfH + ryFromFoot + p.pageTransform.x,
        -sy * rx + cy * lz + p.pageBendAndDepth.y
    );

    // Analytic tangent normal for paper illumination
    float dzdt = 2.0 * tipBend * t;
    float3 localN = normalize(float3(0.0, -dzdt, max(1.0, 2.0 * halfH)));
    localN = float3(cy * localN.x + sy * localN.z, localN.y, -sy * localN.x + cy * localN.z);

    float3 worldRot = rotateYawPitch(hinged, p.sizeAndAngles.z, p.sizeAndAngles.w);
    float3 viewN = normalize(rotateYawPitch(localN, p.sizeAndAngles.z, p.sizeAndAngles.w));

    float2 screenPt = projectPointToScreenPt(
        worldRot,
        p.centerAndScale.xyz,
        p.centerAndScale.w,
        g.inspectTransform,
        g.inspectPivotAndBlur.xy,
        p.originAndViewport.xy
    );

    SLArchivePageOut out;
    out.position = screenPtToNDC(screenPt, p.originAndViewport.zw);
    out.localXY = float2(lx, -halfH + lyFromFoot);
    out.uv = float2((u + 1.0) * 0.5, t);
    out.viewNormal = viewN;
    out.viewPos = float3(worldRot.x, worldRot.y, p.centerAndScale.z + worldRot.z);
    return out;
}

fragment float4 slArchive_pageFragment(
    SLArchivePageOut in [[stage_in]],
    constant PageUniforms &p [[buffer(0)]]
) {
    float2 halfSize = p.sizeAndAngles.xy;
    float r = p.pageBendAndDepth.z;
    float d = sdRoundedBox(in.localXY, halfSize, r);
    float aa = max(fwidth(d), 0.5);
    float mask = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, d);
    if (mask <= 0.002) {
        discard_fragment();
    }

    // Hard clip below pocket bottom floor so pages never pierce glass base
    if (in.localXY.y + p.pageTransform.x < p.pageBendAndDepth.w) {
        discard_fragment();
    }

    float3 N = normalize(in.viewNormal);
    float3 V = normalize(float3(0.0, 0.0, 1.0));
    if (dot(N, V) < 0.0) { N = -N; }

    float3 keyDir = normalize(float3(-0.55, 0.78, 0.31));
    float ndotl = saturate(dot(N, keyDir));
    float tier = p.darkColor.w; // 0 front, 1 mid, 2 back

    // Illuminated page surface driven by module's dark transmission + light color (Spec 5.3)
    float vGrad = smoothstep(0.05, 0.96, in.uv.y);
    float topCrown = smoothstep(0.68, 0.99, in.uv.y);
    float tierAtten = (tier < 0.5) ? 1.0 : ((tier < 1.5) ? 0.78 : 0.58);

    float3 baseSheet = mix(p.darkColor.rgb * 0.65, p.lightColor.rgb * 1.18, vGrad);
    float3 litSheet = baseSheet * (0.48 + 0.68 * ndotl) * tierAtten;
    // Bright illuminated top accent band that drives authentic optical glow & neighbor spill
    litSheet += p.lightColor.rgb * (0.46 * topCrown * tierAtten);

    // Subtle crisp paper edge & document rule lines
    float topEdge = 1.0 - smoothstep(0.0, max(aa * 1.6, 1.2), abs(d));
    litSheet += mix(p.lightColor.rgb, float3(1.0), 0.55) * (0.28 * topEdge * tierAtten);

    // Subtle clean horizontal rule bars on upper half
    if (in.uv.y > 0.42 && in.uv.y < 0.84 && in.uv.x > 0.14 && in.uv.x < 0.82) {
        float stripe = fract(in.uv.y * 14.0);
        float ruleMask = smoothstep(0.10, 0.18, stripe) * (1.0 - smoothstep(0.24, 0.32, stripe));
        litSheet *= (1.0 - 0.14 * ruleMask);
    }

    float a = mask * p.lightColor.w;
    return float4(litSheet * a, a);
}

// MARK: - 3. Curved Glass 24x12 Mesh + Rounded Side Wall (Refraction n=1.49, Fresnel, Specular Strips, Spill)

struct SLArchiveGlassOut {
    float4 position [[position]];
    float2 localXY;
    float2 uv;           // u, v in [-1, 1]
    float2 screenUV;     // [0, 1] in linear optical texture
    float3 viewNormal;
    float3 viewPos;
    float  isSideWall;
};

vertex SLArchiveGlassOut slArchive_glassVertex(
    const device MeshVertex *verts [[buffer(0)]],
    uint vid [[vertex_id]],
    constant GlobalUniforms &g [[buffer(1)]],
    constant SliceUniforms &s [[buffer(2)]]
) {
    MeshVertex mv = verts[vid];
    float halfW = s.sizeAndAngles.x;
    float halfH = s.sizeAndAngles.y;
    float cornerR = s.shapeParams.x;
    float b = s.shapeParams.y;
    float curv = s.shapeParams.z;
    float sideSign = mv.uvAndSide.z;

    float u, v;
    float2 localXY;
    float3 localN;
    float isWall = 0.0;

    if (abs(sideSign) > 0.5) {
        // Curved front (+1) or back (-1) 24x12 mesh (Spec 5.3)
        u = mv.uvAndSide.x;
        v = mv.uvAndSide.y;
        localXY = float2(halfW * u, halfH * v);

        // Local surface partials of (halfW*u, halfH*v - 3.2*b*curv*(1-u^2), b*curv*(6.4u^2 + 1.8uv + 1.2v^2))
        float3 dPdu = float3(halfW, 6.4 * b * curv * u, b * curv * (12.8 * u + 1.8 * v));
        float3 dPdv = float3(0.0, halfH, b * curv * (1.8 * u + 2.4 * v));
        localN = normalize(cross(dPdu, dPdv));
        if (sideSign < 0.0) { localN = -localN; }
    } else {
        // Rounded perimeter thick glass side wall connecting front (+0.675b) and back (-0.675b)
        isWall = 1.0;
        float2 perimPos, perimNorm;
        roundedRectPerimeter(mv.uvAndSide.w, float2(halfW, halfH), cornerR, perimPos, perimNorm);
        localXY = perimPos;
        u = clamp(perimPos.x / max(halfW, 1.0), -1.0, 1.0);
        v = clamp(perimPos.y / max(halfH, 1.0), -1.0, 1.0);
        localN = normalize(float3(perimNorm.x, perimNorm.y, 0.0));
        sideSign = mv.wallMeta.x;
    }

    float archY = -3.2 * b * curv * (1.0 - u * u);
    float curveZ = b * curv * (6.4 * u * u + 1.8 * u * v + 1.2 * v * v);
    float halfThickness = 0.675 * b * curv; // Front-back spacing 1.35b (Spec 5.3)
    float3 surfacePos = float3(localXY.x, localXY.y + archY, curveZ + sideSign * halfThickness);

    float3 rotPos = rotateYawPitch(surfacePos, s.sizeAndAngles.z, s.sizeAndAngles.w);
    float3 viewN = normalize(rotateYawPitch(localN, s.sizeAndAngles.z, s.sizeAndAngles.w));

    float2 screenPt = projectPointToScreenPt(
        rotPos,
        s.centerAndScale.xyz,
        s.centerAndScale.w,
        g.inspectTransform,
        g.inspectPivotAndBlur.xy,
        s.originAndViewport.xy
    );

    SLArchiveGlassOut out;
    out.position = screenPtToNDC(screenPt, s.originAndViewport.zw);
    out.localXY = localXY;
    out.uv = float2(u, v);
    out.screenUV = screenPt / max(s.originAndViewport.zw, float2(1.0));
    out.viewNormal = viewN;
    out.viewPos = float3(rotPos.x, rotPos.y, s.centerAndScale.z + rotPos.z);
    out.isSideWall = isWall;
    return out;
}

fragment float4 slArchive_glassFragment(
    SLArchiveGlassOut in [[stage_in]],
    constant GlobalUniforms &g [[buffer(0)]],
    constant SliceUniforms &s [[buffer(1)]],
    texture2d<float> behindTex [[texture(0)]],
    texture2d<float> behindBlurTex [[texture(1)]],
    texture2d<float> spillTex [[texture(2)]]
) {
    constexpr sampler linSampler(address::clamp_to_edge, filter::linear);

    float2 halfSize = s.sizeAndAngles.xy;
    float cornerR = s.shapeParams.x;
    float curv = s.shapeParams.z;
    float blackBacking = s.shapeParams.w;
    float focusW = s.opticalParams.x;
    float sliceAlpha = s.opticalParams.y;
    float spillGain = s.opticalParams.z;
    float bevelW = s.opticalParams.w;
    float passMode = s.themeLight.w; // 0 = backPlate, 1 = frontGlass, 2 = sideWall

    float mask = 1.0;
    float distInside = 20.0;
    float edgeWidthPx = 1.0;

    if (in.isSideWall < 0.5) {
        float sdf = sdRoundedBox(in.localXY, halfSize, cornerR);
        edgeWidthPx = max(fwidth(sdf), 0.35);
        mask = 1.0 - smoothstep(-edgeWidthPx * 0.5, edgeWidthPx * 0.5, sdf);
        if (mask <= 0.002) {
            discard_fragment();
        }
        distInside = max(0.0, -sdf);
    }

    float3 V = normalize(float3(0.0, 0.0, 1.0));
    float3 N = normalize(in.viewNormal);
    if (dot(N, V) < 0.0) { N = -N; }

    // Deflect normal outward by up to 38 deg within 1.6pt of the inner edge (Spec 5.3)
    if (in.isSideWall < 0.5 && distInside < 1.6 && bevelW > 0.01) {
        float2 g2 = sdRoundedBoxGrad(in.localXY, halfSize, cornerR);
        float3 outDir = normalize(rotateYawPitch(float3(g2.x, g2.y, 0.0), s.sizeAndAngles.z, s.sizeAndAngles.w));
        float bevelFrac = smoothstep(1.6, 0.0, distInside) * bevelW;
        float deflectRad = bevelFrac * 0.663225; // 38 degrees
        N = normalize(cos(deflectRad) * N + sin(deflectRad) * outDir);
    }

    float c = saturate(dot(N, V));

    // Edge-on side wall pass: physical thick glass rim with sharp catchlight
    if (in.isSideWall >= 0.5 || passMode > 1.5) {
        float3 keyDir = normalize(float3(-0.55, 0.78, 0.31));
        float3 rimDir = normalize(float3(0.86, 0.18, -0.47));
        float catchKey = pow(saturate(dot(N, keyDir)), 3.0);
        float catchRim = pow(saturate(dot(N, rimDir)), 2.5);
        float3 wallTint = mix(float3(0.025, 0.027, 0.036), s.themeLight.rgb * 0.45 + float3(0.72, 0.75, 0.82), saturate(catchKey * 0.85 + catchRim * 0.35));
        // Blend cleanly with pure-black capsule edge during R3 morph
        float3 finalWall = mix(wallTint, float3(0.04, 0.04, 0.045), blackBacking);
        float a = sliceAlpha * (0.82 + 0.18 * blackBacking);
        return float4(finalWall * a, a);
    }

    // Physical thin-glass optics (Spec 5.3): n = 1.49, F0 = 0.038714, max refraction shift 3.2pt
    const float n = 1.49;
    const float F0 = 0.038714;
    float F = F0 + (1.0 - F0) * pow(1.0 - c, 5.0);

    float3 R = refract(-V, N, 1.0 / n);
    float2 slopeR = R.xy / max(abs(R.z), 0.22);
    float2 slopeV = (-V).xy / max(abs(V.z), 0.22);
    float thickness = mix(1.65, 0.85, smoothstep(0.0, 18.0, distInside));
    float2 dPt = (slopeR - slopeV) * thickness * curv;
    float dLen = length(dPt);
    if (dLen > 3.2) { dPt *= (3.2 / dLen); }

    float2 texSizePx = max(s.originAndViewport.zw * g.viewportAndScale.z, float2(1.0));
    float2 dUV = float2(dPt.x, -dPt.y) * g.viewportAndScale.z / texSizePx;
    float2 sampleUV = clamp(in.screenUV + dUV, g.opticalBounds.xy, g.opticalBounds.zw);

    float4 behindSample = behindTex.sample(linSampler, sampleUV);
    float3 L = behindSample.rgb;

    // Subtle 1.3pt inner frost: 5% at center, 13% toward binding edge (disabled in Low Power)
    if (g.inspectPivotAndBlur.w < 0.5 && passMode > 0.5 && curv > 0.05) {
        float4 fogSample = behindBlurTex.sample(linSampler, sampleUV);
        float bindBias = smoothstep(0.2, -1.0, in.uv.x) * 0.5 + smoothstep(0.1, -1.0, in.uv.y) * 0.5;
        float frostMix = mix(0.05, 0.13, saturate(bindBias)) * curv;
        L = mix(L, fogSample.rgb, frostMix);
    }

    // Beer-Lambert absorption T = exp(-sigmaA * thickness / max(c, 0.32))
    float3 sigmaA = s.sigmaAAndSign.xyz;
    float3 T = exp(-sigmaA * thickness / max(c, 0.32));

    // Specular environment from two camera-space rectangular light strips
    float3 envRefl = evaluateStripEnvironment(reflect(-V, N)) * curv;

    // Subtle internal light scatter inside focal tinted glass (concentrated on upper-middle & lit side)
    float3 keyDir = normalize(float3(-0.55, 0.78, 0.31));
    float keyFacing = saturate(dot(N, keyDir));
    float upperBias = smoothstep(-0.65, 0.85, in.uv.y);
    float3 scatter = s.themeLight.rgb * (0.14 * focusW * upperBias * (0.35 + 0.65 * keyFacing))
                   + float3(0.032, 0.035, 0.046) * ((1.0 - focusW) * upperBias * pow(keyFacing, 1.8));

    // Screen-pixel-locked 1-1.5px bright edge filament on light-facing rim + 0.8-1.4pt inner dark line (Spec 5.3)
    float rimPxWidth = max(edgeWidthPx * 1.25, 0.45);
    float outerRimMask = 1.0 - smoothstep(0.0, rimPxWidth, distInside);
    float innerDarkMask = smoothstep(0.65, 1.10, distInside) * (1.0 - smoothstep(1.10, 1.65, distInside));
    float litRimWeight = smoothstep(-0.15, 0.65, keyFacing) * (0.35 + 0.65 * upperBias);
    float3 rimColor = mix(float3(0.95, 0.97, 1.0), mix(s.themeLight.rgb, float3(1.0), 0.72), focusW);
    float3 edgeLight = rimColor * (outerRimMask * (0.12 + 0.92 * litRimWeight) * (0.35 + 0.65 * curv));
    // Pure-black capsule top 1px hairline highlight at p=0 (Spec 4.2)
    float topHairline = outerRimMask * smoothstep(0.55, 0.96, in.uv.y) * blackBacking;
    edgeLight += float3(0.24, 0.24, 0.26) * topHairline;

    // Real neighbor color spill sampled from 1/4-res Gaussian bloom of focal lit inner pages
    float3 spill = float3(0.0);
    if (spillGain > 0.001 && curv > 0.05) {
        float3 spillSample = spillTex.sample(linSampler, clamp(in.screenUV, g.opticalBounds.xy, g.opticalBounds.zw)).rgb;
        float distSign = s.sigmaAAndSign.w; // -1 for left neighbors, +1 for right neighbors
        // Face facing toward focal slice catches the spill (reverses automatically when dragging backwards)
        float facingFocal = saturate(dot(N.xy, float2(-distSign, 0.15)) * 0.85 + 0.35);
        float sideProximity = (distSign > 0.0)
            ? smoothstep(0.55, -0.95, in.uv.x)
            : smoothstep(-0.55, 0.95, in.uv.x);
        spill = spillSample * spillGain * (0.38 + 0.62 * facingFocal) * (0.35 + 0.65 * sideProximity);
    }

    // Back plate pass is slightly more understated so front glass refraction reads cleanly on top
    float passGain = (passMode < 0.5) ? 0.58 : 1.0;
    float3 glassColor = ((1.0 - F) * (L * T + scatter) + F * envRefl * (0.85 + 0.55 * upperBias) + edgeLight + spill) * passGain;

    // Apply subtle 0.8-1.4pt inner dark boundary groove
    glassColor *= (1.0 - 0.28 * innerDarkMask * curv);

    // Smooth R3 transition from pure-black capsule (blackBacking=1) to curved optical glass (blackBacking=0)
    float3 blackCapsuleCol = float3(0.001, 0.001, 0.0015) + edgeLight * 0.85;
    float3 finalCol = mix(glassColor, blackCapsuleCol, blackBacking);

    float outAlpha = mask * sliceAlpha * mix(passMode < 0.5 ? 0.88 : 1.0, 1.0, blackBacking);
    return float4(finalCol * outAlpha, outAlpha);
}

// MARK: - 4. Front-Parallel Floating Label Glass + Pre-Rendered Crisp Glyph Composite (Spec 5.5 & 8.2)

fragment float4 slArchive_labelFragment(
    SLArchiveFullscreenOut in [[stage_in]],
    constant LabelUniforms &u [[buffer(0)]],
    texture2d<float> behindTex [[texture(0)]],
    texture2d<float> behindBlurTex [[texture(1)]],
    texture2d<float> glyphTex [[texture(2)]]
) {
    constexpr sampler linSampler(address::clamp_to_edge, filter::linear);

    float cardOpacity = saturate(u.style.y);
    if (cardOpacity <= 0.002) {
        discard_fragment();
    }

    float2 totalVP = max(u.viewportAndFlags.xy, float2(1.0));
    float2 screenPt = in.uv * totalVP;
    float2 localPt = screenPt - u.rectPt.xy;
    float2 halfSize = u.rectPt.zw;
    float cornerR = u.style.x;

    // Mode 1: Pure glyph overlay on rising R3 black capsule (no extra glass box)
    if (u.viewportAndFlags.w > 0.5) {
        float2 glyphUV = (localPt + halfSize) / max(halfSize * 2.0, float2(1.0));
        if (glyphUV.x < 0.0 || glyphUV.x > 1.0 || glyphUV.y < 0.0 || glyphUV.y > 1.0) {
            discard_fragment();
        }
        float4 gSample = glyphTex.sample(linSampler, glyphUV);
        float a = gSample.a * cardOpacity * saturate(u.style.z);
        return float4(gSample.rgb * cardOpacity * saturate(u.style.z), a);
    }

    // Mode 0: Front-parallel floating glass label (134x86 browse, 166x108 inspect, Spec 5.5)
    float sdf = sdRoundedBox(localPt, halfSize, cornerR);
    float aa = max(fwidth(sdf), 0.35);
    float mask = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, sdf);
    if (mask <= 0.002) {
        discard_fragment();
    }

    float distInside = max(0.0, -sdf);
    // Slight 0.65pt refraction near bevel so neutral left slice & colored focal slice cross visibly
    float2 grad = sdRoundedBoxGrad(localPt, halfSize, cornerR);
    float bevel = smoothstep(8.0, 0.0, distInside);
    float2 refractPt = grad * (u.accentLinear.w * bevel);
    float2 sampleUV = clamp((screenPt + refractPt) / totalVP, float2(0.002), float2(0.998));

    float3 blurredBehind = behindBlurTex.sample(linSampler, sampleUV).rgb;
    float3 sharpBehind = behindTex.sample(linSampler, sampleUV).rgb;
    float3 sampled = mix(blurredBehind, sharpBehind, 0.14);

    // Guarantee >= 4.5:1 legibility for dark ink (#101317) even over deep near-black stage areas (Spec 5.5)
    float lum = dot(sampled, float3(0.2126, 0.7152, 0.0722));
    float lift = smoothstep(0.42, 0.04, lum);
    float3 milkyBase = mix(float3(0.84, 0.85, 0.89), float3(0.92, 0.93, 0.96), lift);
    float milkyMix = clamp(u.style.w + 0.56 * lift, 0.12, 0.76);
    float3 glassBody = mix(sampled, milkyBase, milkyMix);
    // Subtle cross-slice theme transmission hint on right/focal side
    float rightSide = smoothstep(-0.25, 0.85, localPt.x / max(halfSize.x, 1.0));
    glassBody = mix(glassBody, glassBody + u.accentLinear.rgb * 0.14, rightSide * 0.55);

    // 1px bright top-left edge, 0.5px backlit bottom-right edge
    float pxPt = 1.0 / max(1.0, u.viewportAndFlags.z);
    float topLeftSide = saturate((-grad.x - grad.y) * 0.5 + 0.5);
    float rimWidth = mix(0.5 * pxPt, 1.15 * pxPt, topLeftSide);
    float rimMask = 1.0 - smoothstep(0.0, max(aa, rimWidth), distInside);
    glassBody += mix(float3(0.32, 0.35, 0.42), float3(0.96, 0.98, 1.0), topLeftSide) * (rimMask * 0.55);

    // Composite crisp pre-rendered CoreText glyph texture at exact textOpacity (zero blur on text!)
    float2 glyphUV = (localPt + halfSize) / max(halfSize * 2.0, float2(1.0));
    float4 glyph = glyphTex.sample(linSampler, clamp(glyphUV, float2(0.0), float2(1.0)));
    float glyphAlpha = saturate(glyph.a * saturate(u.style.z));
    float3 glyphRGB = glyph.rgb * saturate(u.style.z);
    float3 composed = glyphRGB + glassBody * (1.0 - glyphAlpha);

    float outA = mask * cardOpacity;
    return float4(composed * outA, outA);
}

// MARK: - 5. Reference B: Real-Card-Sampled Frosted Note Pocket (Global `slPocket_*` Entry Points, Spec 7.2 & 7.3)

namespace slpocket {

struct PocketGlobalUniforms {
    float4 canvasAndPocket;    // xy = canvasSizePt, z = pocketWidthPt, w = pocketWallHeightPt
    float4 pocketOriginAndR;   // xy = pocketBottomCenterPt, z = lipCornerR, w = bottomCornerR
    float4 bagColorAndFlags;   // xyz = bagColorLinear, w = isDarkBag (0 or 1)
    float4 extraParams;        // x = pixelsPerPoint, y = backWallExtraPt, z = activeCardLift, w = lowPowerFlag
};

struct PocketCardUniforms {
    float4 canvasAndPocket;    // xy = canvasSizePt, z = pocketWidthPt, w = pocketWallHeightPt
    float4 pocketOriginAndR;   // xy = pocketBottomCenterPt, z = bottomCornerR, w = cardCornerR
    float4 cardPose;           // x = centerOffsetXPt, y = liftAboveBottomPt, z = angleRad, w = scale
    float4 cardSizeAndBend;    // x = cardWidthPt, y = cardHeightPt, z = topBendPt, w = alpha
    float4 highlightFlags;     // x = isLifted (0..1), y = shadowStrength, z = unused, w = unused
};

inline float pocketHash21(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// Analytical right-ear lip curve shared verbatim with Swift `SLNotePocketGeometry` (Spec 7.2).
// Returns lip Y in pocket-local y-down coords where y=0 is the raised right ear and y=earRaise is the left shoulder.
inline void evalRightEarLip(float localX, float pocketW, thread float &lipY, thread float &dLipDx) {
    float earRaise = 0.065 * pocketW;
    float t = clamp(localX / max(pocketW, 1.0), 0.0, 1.0);
    if (t <= 0.39) {
        lipY = earRaise;
        dLipDx = 0.0;
    } else if (t >= 0.55) {
        lipY = 0.0;
        dLipDx = 0.0;
    } else {
        float u = (t - 0.39) / 0.16;
        float s = u * u * (3.0 - 2.0 * u);
        lipY = earRaise * (1.0 - s);
        float dsdu = 6.0 * u * (1.0 - u);
        dLipDx = -(earRaise * dsdu) / (0.16 * max(pocketW, 1.0));
    }
}

// Signed distance to the front pocket silhouette: negative = INSIDE front pocket wall, positive = OUTSIDE.
inline float sdFrontPocketOuter(float2 pFromLeftTop, float pocketW, float wallH, float lipR, float botR, thread float &outLipSignedDist, thread float2 &outLipNormal) {
    float lipY, dLipDx;
    evalRightEarLip(pFromLeftTop.x, pocketW, lipY, dLipDx);
    float invSlopeLen = rsqrt(1.0 + dLipDx * dLipDx);
    // Positive = below lip (inside pocket wall), negative = above lip (exposed cards)
    float dFromLip = (pFromLeftTop.y - lipY) * invSlopeLen;
    outLipSignedDist = dFromLip;
    // Inward unit normal pointing into the pocket wall from the lip curve
    outLipNormal = normalize(float2(-dLipDx, 1.0));

    // Rounded side & bottom envelope (with lipR on top shoulders and botR on bottom corners)
    float2 halfBox = float2(pocketW * 0.5, wallH * 0.5);
    float2 centered = pFromLeftTop - halfBox;
    float cornerR = (centered.y > 0.0) ? botR : lipR;
    // Adjust top half-box locally to follow lipY so shoulder corners round seamlessly into the lip curve
    float localTop = lipY;
    float localHalfH = max(4.0, (wallH - localTop) * 0.5);
    float localCenterY = localTop + localHalfH;
    float2 localCentered = float2(pFromLeftTop.x - pocketW * 0.5, pFromLeftTop.y - localCenterY);
    float2 q = abs(localCentered) - max(float2(pocketW * 0.5, localHalfH) - float2(cornerR), float2(0.0));
    float boxSDF = length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - cornerR;

    // Combine exact analytical lip distance with rounded side/bottom contour
    return max(boxSDF, -dFromLip);
}

// Signed distance to pocket bottom + side bounds used to strictly clip card bottoms inside the bag.
inline float sdPocketBottomClip(float2 screenPt, float2 bottomCenter, float pocketW, float botR) {
    float halfW = pocketW * 0.5;
    float dx = abs(screenPt.x - bottomCenter.x);
    float dyFromBottom = bottomCenter.y - screenPt.y; // positive above bottom edge
    if (dyFromBottom < 0.0) { return -dyFromBottom; }
    if (dyFromBottom < botR && dx > (halfW - botR)) {
        float2 cornerCenter = float2(halfW - botR, botR);
        return length(float2(dx, dyFromBottom) - cornerCenter) - botR;
    }
    return -min(dyFromBottom, max(0.0, halfW - dx + 40.0));
}

} // namespace slpocket

using namespace slpocket;

// Pass B1: Back pocket wall (extends 0.11*W_bag above front lip) rendered into `CardsScene` behind all cards.
fragment float4 slPocket_backWallFragment(
    SLArchiveFullscreenOut in [[stage_in]],
    constant PocketGlobalUniforms &u [[buffer(0)]]
) {
    float2 canvasPt = u.canvasAndPocket.xy;
    float pocketW = u.canvasAndPocket.z;
    float wallH = u.canvasAndPocket.w;
    float2 botCenter = u.pocketOriginAndR.xy;
    float botR = u.pocketOriginAndR.w;
    float backExtra = u.extraParams.y;

    float2 screenPt = in.uv * canvasPt;
    float backH = wallH + backExtra;
    float2 center = float2(botCenter.x, botCenter.y - backH * 0.5);
    float topR = u.pocketOriginAndR.z;
    float2 local = screenPt - center;
    float r = (local.y > 0.0) ? botR : topR;
    float d = slarchive::sdRoundedBox(local, float2(pocketW * 0.5, backH * 0.5), r);
    float aa = max(fwidth(d), 0.45);
    float mask = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, d);
    if (mask <= 0.002) {
        return float4(0.0);
    }

    float isDark = u.bagColorAndFlags.w;
    float3 backTint = mix(u.bagColorAndFlags.rgb * (isDark > 0.5 ? 0.62 : 0.88), float3(0.015, 0.014, 0.018), isDark > 0.5 ? 0.35 : 0.06);
    // Subtle inner depth gradient near top lip
    float vGrad = smoothstep(-backH * 0.5, backH * 0.5, local.y);
    float3 col = backTint * mix(1.04, 0.88, vGrad);
    return float4(col * mask, mask);
}

struct SLPocketCardOut {
    float4 position [[position]];
    float2 uv;
    float2 localPt;
    float2 screenPt;
};

// Pass B2: Real note card mesh (bottom-center hinged, upper half gently curves up to 3pt on pull-out).
vertex SLPocketCardOut slPocket_cardVertex(
    const device slarchive::MeshVertex *verts [[buffer(0)]],
    uint vid [[vertex_id]],
    constant PocketCardUniforms &c [[buffer(1)]]
) {
    slarchive::MeshVertex mv = verts[vid];
    float u = mv.uvAndSide.x; // -1..1
    float v = mv.uvAndSide.y; // -1..1 (-1 foot, +1 top)
    float t = clamp((v + 1.0) * 0.5, 0.0, 1.0);

    float cardW = c.cardSizeAndBend.x;
    float cardH = c.cardSizeAndBend.y;
    float bend = c.cardSizeAndBend.z;
    float sc = c.cardPose.w;

    // Local position relative to bottom-center hinge (y-up before converting to y-down screen coords)
    float lx = (u * cardW * 0.5) * sc;
    // Upper half bows subtly upward/inward when pulling out (<= 3pt, Spec 7.4)
    float bendOffsetY = bend * t * t * (1.0 - 0.35 * u * u);
    float lyFromFoot = (t * cardH) * sc + bendOffsetY;

    float ang = c.cardPose.z;
    float ca = cos(ang), sa = sin(ang);
    // Rotate clockwise for positive angle in screen y-down space
    float rotX = ca * lx + sa * lyFromFoot;
    float rotYUp = -sa * lx + ca * lyFromFoot;

    float2 botCenter = c.pocketOriginAndR.xy;
    float2 screenPt = float2(
        botCenter.x + c.cardPose.x + rotX,
        botCenter.y - c.cardPose.y - rotYUp
    );

    SLPocketCardOut out;
    out.position = slarchive::screenPtToNDC(screenPt, c.canvasAndPocket.xy);
    out.uv = float2((u + 1.0) * 0.5, 1.0 - t); // uv.y = 0 top of cover, 1 bottom
    out.localPt = float2(u * cardW * 0.5, (0.5 - t) * cardH);
    out.screenPt = screenPt;
    return out;
}

fragment float4 slPocket_cardFragment(
    SLPocketCardOut in [[stage_in]],
    constant PocketCardUniforms &c [[buffer(0)]],
    texture2d<float> coverTex [[texture(0)]]
) {
    constexpr sampler linSampler(address::clamp_to_edge, filter::linear);

    float2 halfSize = float2(c.cardSizeAndBend.x * 0.5, c.cardSizeAndBend.y * 0.5);
    float d = slarchive::sdRoundedBox(in.localPt, halfSize, c.pocketOriginAndR.w);
    float aa = max(fwidth(d), 0.40);
    float mask = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, d);
    if (mask <= 0.002) {
        discard_fragment();
    }

    // Strict pocket-bottom clip: prevents card corners from ever piercing the bottom of the bag
    float clipD = sdPocketBottomClip(in.screenPt, c.pocketOriginAndR.xy, c.canvasAndPocket.z, c.pocketOriginAndR.z);
    if (clipD > 0.5) {
        discard_fragment();
    }
    float clipMask = 1.0 - smoothstep(-0.5, 0.5, clipD);

    float4 texSample = coverTex.sample(linSampler, clamp(in.uv, float2(0.0), float2(1.0)));
    // Subtle crisp paper rim & lift illumination
    float edgeHighlight = 1.0 - smoothstep(0.0, max(aa * 1.4, 1.0), abs(d));
    float3 col = texSample.rgb + float3(0.06, 0.06, 0.06) * edgeHighlight;
    // Slight shadow near bottom where cards tuck deep inside pocket
    float bottomShade = mix(0.92, 1.0, smoothstep(1.0, 0.65, in.uv.y));
    col *= bottomShade;

    float outA = mask * clipMask * c.cardSizeAndBend.w;
    return float4(col * outA, outA);
}

// Pass B3: Three-Zone Gaussian Frosted Wall + Sharp Exposed Cards + Lip Refraction & Highlight (Spec 7.2 & 7.3).
fragment float4 slPocket_compositeFragment(
    SLArchiveFullscreenOut in [[stage_in]],
    constant PocketGlobalUniforms &u [[buffer(0)]],
    texture2d<float> cardsSharpTex [[texture(0)]],
    texture2d<float> g24Tex [[texture(1)]],
    texture2d<float> g8Tex [[texture(2)]],
    texture2d<float> g19Tex [[texture(3)]]
) {
    constexpr sampler linSampler(address::clamp_to_edge, filter::linear);

    float2 canvasPt = u.canvasAndPocket.xy;
    float pocketW = u.canvasAndPocket.z;
    float wallH = u.canvasAndPocket.w;
    float2 botCenter = u.pocketOriginAndR.xy;
    float lipR = u.pocketOriginAndR.z;
    float botR = u.pocketOriginAndR.w;
    float pxPerPt = max(1.0, u.extraParams.x);
    float isDarkBag = u.bagColorAndFlags.w;

    float2 screenPt = in.uv * canvasPt;
    float2 pocketOriginLT = float2(botCenter.x - pocketW * 0.5, botCenter.y - wallH);
    float2 pLT = screenPt - pocketOriginLT;

    float lipSignedDist = 0.0;
    float2 lipInwardNorm = float2(0.0, 1.0);
    float wallSDF = sdFrontPocketOuter(pLT, pocketW, wallH, lipR, botR, lipSignedDist, lipInwardNorm);
    float aa = max(fwidth(wallSDF), 0.40);
    float wallMask = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, wallSDF);

    // Region 1: Outside front pocket wall (exposed cards stay 100% crisp & unblurred)
    float4 sharpSample = cardsSharpTex.sample(linSampler, in.uv);
    float3 sharpRGB = sharpSample.rgb;
    float sharpA = saturate(sharpSample.a);

    // Subtle 0-5pt contact shadow where exposed cards meet the top lip (softens as card lifts)
    if (wallMask < 0.999 && sharpA > 0.01 && pLT.x >= -2.0 && pLT.x <= pocketW + 2.0) {
        float distAboveLip = max(0.0, -lipSignedDist);
        float liftSoften = 1.0 - 0.45 * saturate(u.extraParams.z / 68.0);
        float shadowBand = (1.0 - smoothstep(0.0, 5.0 + 3.0 * saturate(u.extraParams.z / 68.0), distAboveLip)) * (1.0 - wallMask);
        sharpRGB *= (1.0 - 0.16 * liftSoften * shadowBand);
    }

    if (wallMask <= 0.002) {
        return float4(slarchive::shoulderToneMap(sharpRGB / max(sharpA, 1e-4)) * sharpA, sharpA);
    }

    // Region 2: Inside frosted front pocket wall (d >= 0)
    float d = max(0.0, lipSignedDist);

    // 0-1.5pt lip refraction peak 1.35pt along inward normal, decaying to 0 by 2.6pt (Spec 7.3)
    float refractWeight = smoothstep(0.0, 0.55, d) * (1.0 - smoothstep(1.35, 2.60, d));
    float2 refractPt = lipInwardNorm * (1.35 * refractWeight);
    float2 sampleUV = clamp((screenPt + refractPt) / max(canvasPt, float2(1.0)), float2(0.002), float2(0.998));

    // Exact Spec 7.3 three-zone continuous Gaussian blend from real CardsScene pre-filters
    // Fill Gaussian boundary tails (alpha < 1) with bagCol so light bags never pick up dark fringes
    float3 bagCol = u.bagColorAndFlags.rgb;
    float4 g24s = g24Tex.sample(linSampler, sampleUV);
    float4 g8s  = g8Tex.sample(linSampler, sampleUV);
    float4 g19s = g19Tex.sample(linSampler, sampleUV);
    float3 g24 = g24s.rgb + bagCol * (1.0 - saturate(g24s.a));
    float3 g8  = g8s.rgb  + bagCol * (1.0 - saturate(g8s.a));
    float3 g19 = g19s.rgb + bagCol * (1.0 - saturate(g19s.a));

    float3 P = mix(g24, g8, smoothstep(1.5, 14.0, d));
    P = mix(P, g19, smoothstep(14.0, 52.0, d));

    // Depth-dependent bag coat (Spec 7.3: light 0.14->0.72, dark 0.20->0.86 over 6pt..0.76*wallH)
    float w = smoothstep(6.0, max(12.0, 0.76 * wallH), d);
    float coat = (isDarkBag > 0.5) ? mix(0.20, 0.86, w) : mix(0.14, 0.72, w);
    float3 wallRGB = mix(P, bagCol, coat);

    // 1px lip specular highlight (58% white on lit right shoulder/ear, 16% on shaded side) + 0.7pt inner shade (10%)
    float pxPt = 1.0 / pxPerPt;
    float lipEdgeBand = 1.0 - smoothstep(0.0, max(aa * 1.15, 1.15 * pxPt), abs(lipSignedDist));
    float rightShoulderLit = smoothstep(0.28, 0.62, pLT.x / max(pocketW, 1.0));
    float lipHighlightAmt = mix(0.16, 0.58, rightShoulderLit) * lipEdgeBand;
    wallRGB = mix(wallRGB, float3(1.0, 0.995, 0.99), lipHighlightAmt);

    float innerShadeBand = smoothstep(0.25, 0.70, d) * (1.0 - smoothstep(0.70, 1.65, d));
    wallRGB *= (1.0 - 0.10 * innerShadeBand);

    // Subtle crisp outer contour border along pocket side/bottom edge
    float outerBorder = 1.0 - smoothstep(0.0, max(aa, 0.85 * pxPt), max(0.0, -wallSDF));
    wallRGB = mix(wallRGB, (isDarkBag > 0.5) ? float3(0.42, 0.24, 0.30) : float3(0.96, 0.95, 0.94), outerBorder * 0.26);

    // Fixed spatial paper grain noise (amplitude <= 1/255, never time-varying so zero shimmer, Spec 7.3)
    float grain = (pocketHash21(floor(pLT * pxPerPt)) - 0.5) * (1.0 / 255.0);
    wallRGB = max(float3(0.0), wallRGB + float3(grain));

    // Composite front wall cleanly over exposed upper cards (never shows second sharp card inside wall!)
    float3 finalRGB = mix(sharpRGB, wallRGB, wallMask);
    float finalA = saturate(wallMask + sharpA * (1.0 - wallMask));
    if (finalA <= 1e-4) {
        return float4(0.0);
    }
    float3 mapped = slarchive::shoulderToneMap(finalRGB / max(finalA, 1e-4));
    return float4(mapped * finalA, finalA);
}

