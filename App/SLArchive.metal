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
    float4 depthAndPass;       // distance in slots, rear/front, print row, reciprocal row count
    float4 originAndViewport;   // xy = stageOriginInFullViewportPt, zw = totalViewportPt
};

struct PageUniforms {
    float4 centerAndScale;      // x = X_pt, y = Y_pt, z = Z_pt, w = f_pt
    float4 sizeAndAngles;       // x = halfW_pt, y = halfH_pt, z = yawRad, w = pitchRad
    float4 printRegion;         // uv origin and extent of this page's header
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
    float4 style;               // corner radius, opacity, ink opacity, surface light
    float4 viewportAndFlags;    // xy = totalViewportPt, z = pixelsPerPoint, w = mode (0 = floatingLabel, 1 = morphButtonGlyph)
    float4 accentLinear;        // xyz = linear RGB, w = refractPt
    float4 focusPlane;          // centerX, stage width, close-up progress, stage originX
};

struct MeshVertex {
    float4 uv;
};

inline float archiveSag(float scale, float facing) {
    // Fade the cylindrical bend before its tangent can turn past the camera.
    return 2.5 * scale * smoothstep(0.06, 0.33, facing);
}

inline float3 rotateYawPitch(float3 p, float yaw, float pitch) {
    float cy = cos(yaw), sy = sin(yaw);
    float3 r1 = float3(cy * p.x + sy * p.z, p.y, -sy * p.x + cy * p.z);
    float cx = cos(pitch), sx = sin(pitch);
    float ry = cx * r1.y - sx * r1.z;
    // Bank the entire assembly, including its normals and inserts, about the optical axis.
    float bank = -0.49 * max(0.0, cy) * sy;
    float cr = cos(bank), sr = sin(bank);
    return float3(cr * r1.x - sr * ry, sr * r1.x + cr * ry, sx * r1.y + cx * r1.z);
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
    float2 q = abs(p) - (b - r);
    float2 axis = q.x > q.y ? float2(1, 0) : float2(0, 1);
    return sign(p) * (max(q.x, q.y) > 0.0 ? normalize(max(q, float2(0))) : axis);
}

// Coordinates on one printed insert, with the origin at its top left.
// Unlit folders share the same three printed headers as the hinged, illuminated pages.
inline float silverInserts(float2 pt, float aa, float2 row, texture2d<float> atlas) {
    constexpr sampler lin(address::clamp_to_edge, filter::linear);
    float lip = 1.0 - smoothstep(78.0 - aa, 92.0 + aa, pt.y + 0.035 * pt.x);
    if (lip <= 0.0 || pt.y < 19.0) { return 0.0; }
    float light = 0.0;
    for (int i = 0; i < 3; ++i) {
        float2 paperPt = pt - float2(9.0 + 15.0 * i, 22.0 + 8.5 * i);
        float d = sdRoundedBox(paperPt - float2(50.0, 36.0), float2(50.0, 36.0), 4.5);
        float sheet = 1.0 - smoothstep(-aa, aa, d);
        float cut = exp(-abs(d + 0.9) / aa);
        float shadow = 0.26 * exp(-max(0.0, d) * 0.54);
        float2 uv = clamp(paperPt / float2(100.0, 50.0), 0.005, 0.995);
        uv.x = 0.5 + 0.5 * uv.x;
        uv.y = (row.x + (2.0 - i + uv.y) * (56.0 / 178.0)) * row.y;
        float ink = atlas.sample(lin, uv, level(0.0)).a;
        float paper = 0.17 + 0.09 * i + 0.21 * cut - 0.54 * ink;
        light = mix(light - shadow, paper, sheet);
    }
    return light * lip;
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

// Match SLArchiveOpticalPalette in the linear working texture.
fragment float4 slArchive_backdropFragment(
    SLArchiveFullscreenOut in [[stage_in]],
    constant GlobalUniforms &u [[buffer(0)]]
) {
    float alpha = saturate(u.inspectTransform.w);
    if (alpha <= 0.001) {
        return float4(0.0);
    }

    const float3 margin = float3(0.00651, 0.00518, 0.00651);
    const float3 middle = float3(0.00750, 0.00605, 0.00802);
    float3 voidCol = mix(middle, margin, smoothstep(0.0, 1.0, abs(in.uv.y * 2.0 - 1.0)));

    float2 screenPt = in.uv * u.viewportAndScale.xy;
    float2 rel = (screenPt - u.focalCenterAndRad.xy) / max(u.focalCenterAndRad.zw, float2(12.0));
    float r2 = dot(rel, rel);
    float localizedGlow = exp(-1.85 * r2) * u.inspectPivotAndBlur.z * u.focalLightColor.w;
    float3 col = voidCol + u.focalLightColor.rgb * (0.009 * localizedGlow);

    return float4(col * alpha, alpha);
}

fragment float4 slArchive_copyFragment(
    SLArchiveFullscreenOut in [[stage_in]],
    texture2d<float> srcTex [[texture(0)]]
) {
    constexpr sampler s(address::clamp_to_edge, filter::linear);
    return srcTex.sample(s, in.uv);
}

// Paired linear samples integrate two adjacent Gaussian taps per fetch.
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

    // Pair adjacent Gaussian taps at their weighted centroid using hardware linear filtering.
    for (int i = 1; i <= radius; i += 2) {
        float fi = float(i);
        float w0 = exp(-fi * fi * invTwoSigmaSq);
        float w1 = i < radius ? exp(-(fi + 1.0) * (fi + 1.0) * invTwoSigmaSq) : 0.0;
        float w = w0 + w1;
        float2 off = stepUV * (fi + w1 / max(w, 1e-8));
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

// MARK: - 2. Three staggered inserts in the lit sheet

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
    float halfW = p.sizeAndAngles.x;
    float halfH = p.sizeAndAngles.y;
    float u = mv.uv.x * (1.0 + 1.4 / halfW);
    float t = 0.5 + 0.5 * mv.uv.y * (1.0 + 1.4 / halfH);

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

    // Keep the inserted portion on the same curved surface. The free end can fan out.
    float b = p.pageBendAndDepth.z / 8.0;
    float pinned = 1.0 - smoothstep(0.56, 1.0, t);
    hinged.x = mix(hinged.x, lx, pinned);
    float x = lx / (76.0 * b);
    float sag = archiveSag(b, abs(cos(p.sizeAndAngles.z)));
    hinged.z = mix(hinged.z, sag * x * x, pinned);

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
    out.viewPos = hinged;
    return out;
}

fragment float4 slArchive_pageFragment(
    SLArchivePageOut in [[stage_in]],
    constant PageUniforms &p [[buffer(0)]],
    texture2d<float> printAtlas [[texture(0)]]
) {
    float2 halfSize = p.sizeAndAngles.xy;
    float r = p.pageBendAndDepth.z;
    float d = sdRoundedBox(in.localXY, halfSize, r);
    float aa = max(fwidth(d), 0.35);
    float scale = r / 8.0;
    float2 pagePt = (in.localXY * float2(1, -1) + halfSize) / scale;
    constexpr sampler lin(address::clamp_to_edge, filter::linear);
    float2 pageUV = float2(in.uv.x, pagePt.y / 52.0);
    float2 atlasUV = p.printRegion.xy + clamp(pageUV, 0.005, 0.995) * p.printRegion.zw;
    float ink = printAtlas.sample(lin, atlasUV).a;
    float mask = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, d);
    if (mask <= 0.002) {
        discard_fragment();
    }

    float sideRoom = 76.0 * scale - abs(in.viewPos.x);
    mask *= smoothstep(0.0, 0.26, in.uv.y) * smoothstep(0.0, 1.0, in.viewPos.y - p.pageBendAndDepth.w);
    mask *= smoothstep(0.0, 2.0 * scale, sideRoom);

    float3 N = normalize(in.viewNormal);
    float3 V = normalize(float3(0.0, 0.0, 1.0));
    if (dot(N, V) < 0.0) { N = -N; }

    float3 keyDir = normalize(float3(-0.55, 0.78, 0.31));
    float ndotl = saturate(dot(N, keyDir));
    float tier = p.darkColor.w; // 0 front, 1 mid, 2 back

    float wash = smoothstep(0.10, 0.78, in.uv.y);
    float3 paper = mix(p.darkColor.rgb, p.lightColor.rgb, wash * (0.65 + 0.12 * ndotl));
    float3 edgeLight = float3(0.62, 1.0, 0.83);
    float3 litSheet = mix(paper, edgeLight, (0.026 + 0.047 * tier) * wash);
    float seam = exp(-abs(d + 1.6 * scale) * 0.66 / scale);
    float fold = smoothstep(0.0, 3.5, pagePt.y) * exp(-pagePt.y * 0.029);
    litSheet = mix(litSheet, edgeLight, 0.14 * fold);
    litSheet *= (1.0 - 0.91 * ink) * (1.0 - 0.42 * seam);
    float rim = 1.0 - smoothstep(0.12, 1.32, abs(d) / aa);
    litSheet += edgeLight * (0.34 * rim + 0.06 * smoothstep(0.94, 1.0, in.uv.y));

    float a = mask * p.lightColor.w;
    return float4(litSheet * a, a);
}

// The two optical surfaces share a padded grid. Project the cut edge in screen space
// so its coverage cannot separate from the faces at grazing angles.
struct SLArchiveGlassOut {
    float4 position [[position]];
    float2 localXY;
    float2 screenUV;
    float2 halfDepthPx;
    float3 viewNormal;
};

vertex SLArchiveGlassOut slArchive_glassVertex(
    const device MeshVertex *verts [[buffer(0)]],
    uint vid [[vertex_id]],
    constant GlobalUniforms &g [[buffer(1)]],
    constant SliceUniforms &s [[buffer(2)]]
) {
    float2 halfSize = s.sizeAndAngles.xy;
    float yaw = s.sizeAndAngles.z, pitch = s.sizeAndAngles.w;
    float b = s.shapeParams.y * s.shapeParams.z;
    float facing = abs(cos(yaw));
    float2 pad = float2(min(18.0, (1.8 + 2.7 * b) / max(0.12, facing)), 3.0);
    float2 localXY = verts[vid].uv.xy * (halfSize + pad);
    float u = localXY.x / halfSize.x;
    float sag = archiveSag(b, facing);
    float3 normal = rotateYawPitch(normalize(float3(-2.0 * sag * u / halfSize.x, 0.0, 1.0)), yaw, pitch);
    float3 center = rotateYawPitch(float3(localXY, sag * u * u), yaw, pitch);
    float3 depth = rotateYawPitch(float3(0, 0, copysign(2.6 * b, cos(yaw))), yaw, pitch);
    float2 pt = projectPointToScreenPt(center, s.centerAndScale.xyz, s.centerAndScale.w,
                                       g.inspectTransform, g.inspectPivotAndBlur.xy, s.originAndViewport.xy);
    float2 front = projectPointToScreenPt(center + depth, s.centerAndScale.xyz, s.centerAndScale.w,
                                          g.inspectTransform, g.inspectPivotAndBlur.xy, s.originAndViewport.xy);
    SLArchiveGlassOut out;
    out.position = screenPtToNDC(pt, s.originAndViewport.zw);
    out.localXY = localXY;
    out.screenUV = pt / s.originAndViewport.zw;
    out.halfDepthPx = (front - pt) * g.viewportAndScale.z;
    out.viewNormal = normal.z < 0.0 ? -normal : normal;
    return out;
}

fragment float4 slArchive_glassFragment(
    SLArchiveGlassOut in [[stage_in]],
    constant GlobalUniforms &g [[buffer(0)]],
    constant SliceUniforms &s [[buffer(1)]],
    texture2d<float> behindTex [[texture(0)]],
    texture2d<float> behindBlurTex [[texture(1)]],
    texture2d<float> printAtlas [[texture(2)]]
) {
    constexpr sampler lin(address::clamp_to_edge, filter::linear);
    float2 halfSize = s.sizeAndAngles.xy;
    float2 uv = in.localXY / halfSize;
    float d = sdRoundedBox(in.localXY, halfSize, s.shapeParams.x);
    float2 widthUV = max(fwidth(uv), float2(0.001));
    float2 gradient = sdRoundedBoxGrad(in.localXY, halfSize, s.shapeParams.x);
    float2 derivative = float2(dot(gradient, dfdx(in.localXY)), dot(gradient, dfdy(in.localXY)));
    float pixel = max(0.001, length(derivative));
    float2 edge = derivative / pixel;
    float offset = dot(edge, in.halfDepthPx);
    float frontD = d / pixel - offset;
    float backD = d / pixel + offset;
    float outerD = min(frontD, backD);
    float coverage = 1.0 - smoothstep(-0.68, 0.68, outerD);
    if (coverage < 0.001) { discard_fragment(); }

    // During a handoff the fixed light sweeps across the moving faces.
    float weight = s.opticalParams.x;
    float screenX = in.screenUV.x * s.originAndViewport.z;
    float rayX = (screenX - g.focalCenterAndRad.x) / max(1.0, g.focalCenterAndRad.z);
    float beam = 1.0 - smoothstep(0.20, 0.78, abs(rayX + 0.20));
    float focus = mix(weight, beam, 4.0 * weight * (1.0 - weight));
    float bend = s.shapeParams.z;
    float opacity = s.opticalParams.y;
    float distanceFade = exp(-0.19 * s.depthAndPass.x);
    float upper = smoothstep(-0.92, 0.83, uv.y);
    float3 silver = float3(0.87, 0.925, 1.0);
    float3 tint = g.focalLightColor.rgb;
    float3 dark = g.focalDarkColor.rgb;
    float3 edgeColor = mix(silver, float3(0.53, 1.0, 0.89), focus);
    float glint = saturate(0.60 - 0.23 * edge.x - 0.38 * edge.y + 0.15 * uv.y);
    float rim = 1.0 - smoothstep(0.15, 1.45, abs(outerD));
    float innerD = max(frontD, backD);
    float innerRim = (1.0 - smoothstep(0.08, 1.26, abs(innerD))) * smoothstep(0.42, 1.55, abs(offset));
    if (s.depthAndPass.y < 0.5) {
        float3 base = mix(silver * (0.018 + 0.14 * upper), dark, focus);
        float3 rear = base + edgeColor * (0.24 * innerRim + 0.11 * rim);
        float alpha = coverage * opacity * bend * (0.21 + 0.19 * distanceFade + 0.11 * rim);
        return float4(rear * alpha, alpha);
    }

    float side = smoothstep(-0.6, 0.6, innerD);
    float bevel = 1.0 - smoothstep(0.0, 4.5, max(0.0, -outerD));
    float3 N = normalize(in.viewNormal);
    float3 bevelNormal = float3(edge.x, -edge.y, 0.25);
    N = normalize(mix(N, bevelNormal, bevel * 0.62 * bend));
    float3 V = float3(0, 0, 1);
    float fresnel = 0.0387 + 0.9613 * pow(1.0 - saturate(N.z), 5.0);
    float3 ray = refract(-V, N, 1.0 / 1.49);
    float thickness = mix(0.88, 2.4, bevel) * bend;
    float2 delta = float2(ray.x, -ray.y) / max(0.24, -ray.z) * thickness;
    float2 sampleUV = clamp(in.screenUV + delta / s.originAndViewport.zw,
                            g.opticalBounds.xy, g.opticalBounds.zw);
    float3 transmitted = behindTex.sample(lin, sampleUV).rgb;
    float frost = 0.14 + 0.18 * (1.0 - distanceFade) + 0.08 * (1.0 - upper);
    transmitted = mix(transmitted, behindBlurTex.sample(lin, sampleUV).rgb, frost * bend);
    float path = thickness / max(0.38, N.z);
    transmitted *= exp(-s.sigmaAAndSign.xyz * path * mix(1.0, 0.43, focus));

    // Cool paper receives a broad key. The green sheet transmits its actual hinged inserts.
    float2 face = uv;
    float sweep = face.y - 0.23 + 0.10 * face.x;
    float band = exp(-4.8 * sweep * sweep);
    float crown = smoothstep(0.48, 0.96, face.y);
    float heel = smoothstep(0.46, 0.89, -face.y - 0.04 * face.x);
    float inset = d + 0.58 * s.shapeParams.x;
    float frame = 1.0 - smoothstep(0.0, 1.14, abs(inset) / pixel);
    float paper = 1.0 - smoothstep(-pixel, pixel, inset);
    float2 paperPt = float2(76.0, 89.0) * (float2(face.x, -face.y) + 1.0);
    paperPt += delta * (0.9 + 0.36 * band);
    float inserts = focus < 1.0 ? silverInserts(paperPt, max(0.40, widthUV.x * 38.0),
                                                s.depthAndPass.zw, printAtlas) : 0.0;
    float sweepX = (face.x + 0.68 + 0.22 * face.y) * 3.0;
    float silk = exp(-sweepX * sweepX);
    float diffuse = (0.32 + 0.19 * band + 0.11 * upper + 0.11 * silk) * (0.60 + 0.40 * distanceFade);
    float through = dot(transmitted, float3(0.213, 0.715, 0.072));
    float3 liner = float3(0.975, 0.956, 1.0) * diffuse * (0.78 + 0.22 * paper);
    liner += through * 0.14 + 0.048 * frame;
    liner = max(float3(0.0), liner + inserts * paper);
    liner *= 1.0 - 0.925 * heel - 0.88 * crown;
    float pool = exp(-2.4 * (face.x + 0.12) * (face.x + 0.12));
    float3 emerald = mix(dark, tint, 0.11 + 0.16 * pool) + float3(0.009, 0.0, 0.0);
    emerald += transmitted * (0.56 + 0.26 * band) * (1.0 - fresnel);
    emerald *= 1.0 - 0.996 * heel - 0.98 * crown;
    float3 glass = mix(liner, emerald, focus);
    glass += edgeColor * frame * (0.016 + 0.017 * crown);

    // Two polished faces surround a narrow refracting bevel. The strip width is in screen points.
    float insetPt = max(0.0, -outerD) / g.viewportAndScale.z;
    float lateral = smoothstep(0.63, 0.97, abs(uv.x));
    float stripX = (insetPt - 3.7 * s.shapeParams.y) / 1.15;
    float strip = lateral * (0.22 + 0.54 * band + 0.61 * heel) * exp(-stripX * stripX);
    float3 env = evaluateStripEnvironment(reflect(-V, N));
    glass *= 1.0 - 0.72 * side * (1.0 - rim);
    glass += env * (0.09 + 0.58 * fresnel);
    float3 caustic = mix(edgeColor, tint, 0.74 * focus);
    glass += caustic * ((0.18 + 0.66 * glint) * rim + (0.49 - 0.23 * glint) * innerRim);
    glass += caustic * (0.47 * strip + 0.019 * side) * (0.48 + 0.73 * glint);
    float spine = exp(-abs(insetPt - 2.55) * 1.55) * lateral;
    glass += caustic * spine * (0.08 + 0.54 * heel + 0.27 * crown);
    // On overlapping leaves the illuminated edge is the silhouette of the nearer plate.
    float toward = -s.sigmaAAndSign.w * uv.x * sign(cos(s.sizeAndAngles.z));
    float facingLight = smoothstep(0.04, 0.92, toward) * exp(-insetPt / 6.0);
    float gap = abs(screenX - g.focalCenterAndRad.x);
    float reach = 0.52 * g.focalCenterAndRad.z * g.inspectTransform.x;
    float contact = 0.74 * exp(-abs(gap - reach) / 8.0) * band;
    float spill = s.opticalParams.z * g.focalLightColor.w * max(facingLight, contact);
    glass = mix(glass, glass * tint + tint * (0.42 + band), spill);

    float2 printUV = clamp(face * float2(0.5, -0.5) + 0.5, 0.002, 0.998);
    printUV.x *= 0.5;
    printUV.y = (s.depthAndPass.z + printUV.y) * s.depthAndPass.w;
    float imprint = printAtlas.sample(lin, printUV).a;
    // Only the focused pane has room for a complete metric beyond the printed spine.
    float metric = smoothstep(52.0, 55.0, paperPt.x) * smoothstep(93.0, 96.0, paperPt.y)
                 * (1.0 - smoothstep(123.0, 129.0, paperPt.y));
    imprint *= 1.0 - metric * (1.0 - weight);
    float legibility = 1.0 - smoothstep(0.035, 0.16, widthUV.x);
    float3 pigment = mix(float3(0.004, 0.005, 0.009), float3(0.88, 1.0, 0.92), focus);
    glass = mix(glass, pigment, imprint * legibility * bend * (0.96 + 0.04 * distanceFade));
    float3 capsule = mix(float3(0.003, 0.004, 0.006), float3(0.018, 0.025, 0.028), upper);
    float3 color = mix(glass, capsule + silver * rim * 0.14, s.shapeParams.w);
    float alpha = coverage * opacity * mix(0.83 + 0.17 * distanceFade, 1.0, s.shapeParams.w);
    return float4(color * alpha, alpha);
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

    // Use the same blur pyramid for the short focus falloff and the floating lens.
    float4 scene = behindTex.sample(linSampler, in.uv);
    float camera = u.focusPlane.z;
    float stageX = (screenPt.x - u.focusPlane.w) / u.focusPlane.y;
    float plane = (screenPt.x - u.focusPlane.x) / u.focusPlane.y;
    float farField = smoothstep(0.40, 0.67, abs(plane));
    float nearField = smoothstep(0.107, 0.211, plane) * camera;
    float blurMix = max(0.22 * farField, 0.96 * nearField) * cardOpacity;
    float4 soft = behindBlurTex.sample(linSampler, in.uv);
    scene = mix(scene, soft, blurMix);
    float vignette = smoothstep(0.33, 0.52, abs(stageX - 0.5));
    scene.rgb *= 1.0 - 0.54 * vignette * farField * cardOpacity;

    float sdf = sdRoundedBox(localPt, halfSize, cornerR);
    float aa = max(fwidth(sdf), 0.35);
    float mask = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, sdf);
    float shadow = sdRoundedBox(localPt - float2(0, 5), halfSize, cornerR);
    scene.rgb *= 1.0 - 0.23 * exp(-max(0.0, shadow) / 7.0) * cardOpacity;
    if (mask <= 0.002) { return scene; }

    float distInside = max(0.0, -sdf);
    float2 grad = sdRoundedBoxGrad(localPt, halfSize, cornerR);
    float bevel = 1.0 - smoothstep(0.0, 7.0, distInside);
    float2 refractPt = -grad * (u.accentLinear.w * bevel);
    float2 sampleUV = clamp((screenPt + refractPt) / totalVP, float2(0.002), float2(0.998));

    float3 blurredBehind = behindBlurTex.sample(linSampler, sampleUV).rgb;
    float3 sharpBehind = behindTex.sample(linSampler, sampleUV).rgb;
    float3 sampled = mix(blurredBehind, sharpBehind, 0.012 + 0.43 * bevel);
    float2 uv = localPt / halfSize;
    float clearSide = smoothstep(-0.74, 0.75, uv.x);
    float fog = smoothstep(-0.87, 0.12, uv.y + 0.29 * uv.x);
    float key = exp(-2.9 * (uv.x - 0.18) * (uv.x - 0.18));
    float3 glassBody = sampled * (0.055 + fog * (0.23 + 0.78 * clearSide));
    glassBody += float3(0.0065, 0.0052, 0.0065) + 0.035 * bevel;
    glassBody += float3(0.97, 0.96, 1.0) * (u.style.w * fog * key * (1.0 - clearSide * 0.67));
    float aperture = smoothstep(0.38, 0.92, uv.x) * fog;
    glassBody = mix(glassBody, glassBody * float3(0.34, 0.95, 0.49) + 0.14 * u.accentLinear.rgb, aperture);

    float2 pin = (localPt - halfSize * float2(0.73, 0.42)) / halfSize.x;
    float radius = length(pin);
    float pinAA = 1.0 / (halfSize.x * u.viewportAndFlags.z);
    glassBody += u.accentLinear.rgb * (0.32 * exp(-48.0 * dot(pin, pin)));
    glassBody += float3(0.20, 0.30, 0.23) * (1.0 - smoothstep(0.10 - pinAA, 0.10 + pinAA, radius));
    glassBody = mix(glassBody, float3(0.002, 0.009, 0.006), 1.0 - smoothstep(0.038 - pinAA, 0.038 + pinAA, radius));

    float pxPt = 1.0 / max(1.0, u.viewportAndFlags.z);
    float topLeftSide = saturate(0.50 - 0.34 * grad.x - 0.43 * grad.y);
    float rimWidth = mix(0.95, 2.2, topLeftSide) * pxPt;
    float rimMask = 1.0 - smoothstep(0.0, max(aa, rimWidth), distInside);
    float returnLine = exp(-abs(distInside - 1.8) * 1.4);
    glassBody *= 1.0 - returnLine * 0.28;
    glassBody += mix(float3(0.16, 0.19, 0.22), float3(0.85, 0.92, 1.0), topLeftSide) * rimMask;

    // Composite crisp pre-rendered CoreText glyph texture at exact textOpacity (zero blur on text!)
    float2 glyphUV = (localPt + halfSize) / max(halfSize * 2.0, float2(1.0));
    float4 glyph = glyphTex.sample(linSampler, clamp(glyphUV, float2(0.0), float2(1.0)));
    float glyphAlpha = saturate(glyph.a * saturate(u.style.z));
    float3 glyphRGB = glyph.rgb * saturate(u.style.z);
    float3 composed = glyphRGB + glassBody * (1.0 - glyphAlpha);

    float outA = mask * cardOpacity;
    return mix(scene, float4(composed, 1.0), outA);
}

// MARK: - 5. Reference B: Real-Card-Sampled Frosted Note Pocket (Global `slPocket_*` Entry Points, Spec 7.2 & 7.3)

namespace slpocket {

struct PocketGlobalUniforms {
    float4 canvasAndPocket;    // xy = canvasSizePt, z = pocketWidthPt, w = pocketWallHeightPt
    float4 pocketOriginAndR;   // xy = pocketBottomCenterPt, z = lipCornerR, w = bottomCornerR
    float4 bagColorAndFlags;   // xyz = bagColorLinear, w = styleFlag (0 = studioLight, 1 = studioDark, 2 = archiveHallSmoked)
    float4 extraParams;        // pixelsPerPoint, backWallExtraPt, card lift and fan progress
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
    float earRaise = 0.0624 * pocketW;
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

// Let the top corners clear the sides during the fan. Only the rounded foot seals the pocket.
inline float pocketCardClip(float2 p, float2 bottomCenter, float2 size, float botR) {
    float2 q = float2(abs(p.x - bottomCenter.x) - size.x * 0.5, p.y - bottomCenter.y) + botR;
    float bottom = length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - botR;
    return min(bottom, p.y - bottomCenter.y + size.y * 0.30);
}

} // namespace slpocket

using namespace slpocket;

// The rear sheet sits just above the stacked cover edges at rest.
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
    float topR = u.pocketOriginAndR.z;
    float x = (screenPt.x - botCenter.x) / pocketW + 0.5;
    backH -= 0.0624 * pocketW * smoothstep(0.51, 0.67, x);
    float2 center = float2(botCenter.x, botCenter.y - backH * 0.5);
    float2 local = screenPt - center;
    float r = (local.y > 0.0) ? botR : topR;
    float d = slarchive::sdRoundedBox(local, float2(pocketW * 0.5, backH * 0.5), r);
    float aa = max(fwidth(d), 0.45);
    float mask = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, d);
    if (mask <= 0.002) {
        return float4(0.0);
    }

    float styleFlag = u.bagColorAndFlags.w;
    float vGrad = smoothstep(-backH * 0.5, backH * 0.5, local.y);
    float ridge = 1.0 - smoothstep(0.0, max(0.65, aa), abs(d));
    if (styleFlag > 1.5) {
        float3 baseCol = max(u.bagColorAndFlags.rgb, float3(1e-4));
        float3 topGlow = min(float3(0.88), baseCol * 1.85 + float3(0.036, 0.044, 0.052));
        float3 sheen = topGlow + float3(0.030, 0.036, 0.044) * smoothstep(0.14, 0.86, x);
        float3 col = mix(sheen, baseCol * 0.84, vGrad);
        col += (1.0 - vGrad) * ridge * 0.28 * float3(0.94, 0.98, 1.0);
        return float4(col * mask, mask);
    }
    float isDark = saturate(styleFlag);
    float pearl = smoothstep(0.70, 0.88, u.bagColorAndFlags.b);
    float film = 11.7 * (x - 0.38 * vGrad - 0.045 * u.extraParams.w);
    float3 silk = float3(0.79, 0.83, 0.94) + 0.095 * cos(float3(film) + float3(2.8, 1.35, 0.0));
    float3 peach = mix(float3(0.83, 0.34, 0.42), float3(1.0, 0.63, 0.42), x);
    float3 darkEmber = mix(float3(0.32, 0.060, 0.028), float3(0.14, 0.022, 0.026), smoothstep(0.06, 0.72, x));
    float3 tint = mix(mix(peach, silk, pearl), darkEmber, isDark);
    float3 col = mix(tint, u.bagColorAndFlags.rgb, vGrad);
    col += (1.0 - vGrad) * ridge * mix(0.32, 0.12, isDark);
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
    float cardW = c.cardSizeAndBend.x;
    float cardH = c.cardSizeAndBend.y;
    float padding = 9.0 + c.highlightFlags.x * 14.0;
    float u = mv.uv.x * (1.0 + padding / cardW);
    float t = 0.5 + 0.5 * mv.uv.y * (1.0 + padding / cardH);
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
    float aa = max(fwidth(d), 0.32);
    float mask = 1.0 - smoothstep(-aa * 0.55, aa * 0.55, d);
    float clipD = pocketCardClip(in.screenPt, c.pocketOriginAndR.xy, c.canvasAndPocket.zw, c.pocketOriginAndR.z);
    float clipMask = 1.0 - smoothstep(-max(fwidth(clipD), 0.36), 0.0, clipD);
    float lift = c.highlightFlags.x;
    float unit = c.canvasAndPocket.z / 276.0;
    float2 drop = float2(0.6 + lift, 1.5 + lift * 3.0) * unit;
    float shadowD = slarchive::sdRoundedBox(in.localPt - drop, halfSize, c.pocketOriginAndR.w);
    float penumbra = max(0.0, shadowD) / ((1.9 + 3.3 * lift) * unit);
    float shadow = mix(0.52, 0.63, lift) * exp(-penumbra * penumbra);
    float3 col = coverTex.sample(linSampler, in.uv).rgb;
    float edge = 1.0 - smoothstep(0.0, aa * 1.6, abs(d));
    float stock = pocketHash21(floor(in.uv * float2(412.0, 274.0))) - 0.5;
    col *= 1.0 + 0.038 * stock - 0.09 * smoothstep(0.65, 1.0, in.uv.y);
    float sheen = in.uv.x + 0.38 * in.uv.y - (1.27 - 1.06 * lift);
    col += edge * (0.084 + 0.15 * lift);
    col += (0.003 + lift * 0.046) * exp(-23.0 * sheen * sheen);
    float alpha = clipMask * c.cardSizeAndBend.w;
    return float4(col * mask, mask + shadow * (1.0 - mask)) * alpha;
}

// Pass B3: Three-Zone Gaussian Frosted Wall + Sharp Exposed Cards + Lip Refraction & Highlight (Spec 7.2 & 7.3).
fragment float4 slPocket_compositeFragment(
    SLArchiveFullscreenOut in [[stage_in]],
    constant PocketGlobalUniforms &u [[buffer(0)]],
    texture2d<float> cardsSharpTex [[texture(0)]],
    texture2d<float> seamTex [[texture(1)]],
    texture2d<float> bodyTex [[texture(2)]],
    texture2d<float> lipTex [[texture(3)]]
) {
    constexpr sampler linSampler(address::clamp_to_edge, filter::linear);

    float2 canvasPt = u.canvasAndPocket.xy;
    float pocketW = u.canvasAndPocket.z;
    float wallH = u.canvasAndPocket.w;
    float2 botCenter = u.pocketOriginAndR.xy;
    float lipR = u.pocketOriginAndR.z;
    float botR = u.pocketOriginAndR.w;
    float pxPerPt = max(1.0, u.extraParams.x);
    float styleFlag = u.bagColorAndFlags.w;
    float isHallSmoked = step(1.5, styleFlag);
    float isDarkBag = isHallSmoked > 0.5 ? 0.0 : saturate(styleFlag);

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
        float liftSoften = 1.0 - 0.45 * u.extraParams.z;
        float shadowBand = (1.0 - smoothstep(0.0, 5.0 + 3.0 * u.extraParams.z, distAboveLip)) * (1.0 - wallMask);
        sharpRGB *= (1.0 - 0.16 * liftSoften * shadowBand);
    }

    if (wallMask <= 0.002) {
        return float4(slarchive::shoulderToneMap(sharpRGB / max(sharpA, 1e-4)) * sharpA, sharpA);
    }

    // Region 2: Inside frosted front pocket wall (d >= 0)
    float d = max(0.0, lipSignedDist);
    float unitScale = pocketW / 276.0;
    float depth = d / unitScale;
    float refractWeight = smoothstep(0.0, 0.65, depth) * (1.0 - smoothstep(1.1, 3.8, depth));
    float2 refractPt = lipInwardNorm * (1.65 * unitScale * refractWeight);
    float2 sampleUV = clamp((screenPt + refractPt) / max(canvasPt, float2(1.0)), float2(0.002), float2(0.998));

    float3 bagCol = max(u.bagColorAndFlags.rgb, float3(1e-5));
    float4 seam = seamTex.sample(linSampler, sampleUV);
    float4 body = bodyTex.sample(linSampler, sampleUV);
    float4 mouth = lipTex.sample(linSampler, sampleUV);
    float3 seamRGB = seam.rgb + bagCol * (1.0 - saturate(seam.a));
    float v = d / wallH;
    float x = pLT.x / pocketW;
    float rise = u.extraParams.z;
    // The measured edge narrows from 19 to 14 px even as contrast drops by more than half.
    float4 field = mix(mouth, body, smoothstep(0.08, 0.28, v));
    float3 transmitted = field.rgb + bagCol * (1.0 - saturate(field.a));
    float lum = dot(transmitted, float3(0.2126, 0.7152, 0.0722));
    transmitted = max(float3(1e-5), mix(float3(lum), transmitted, 1.16));
    float3 wallRGB;
    if (isHallSmoked > 0.5) {
        // Dark optical hall smoked mineral pocket: vivid 0-35pt lip cover refraction melting into high-contrast mineral base.
        float4 hallField = mix(mouth, body, smoothstep(0.06, 0.34, v));
        float cardA = saturate(hallField.a);
        float3 cardRGB = hallField.rgb / max(cardA, 1e-4);
        float cardLum = dot(cardRGB, float3(0.2126, 0.7152, 0.0722));
        float3 vividCard = max(float3(1e-5), mix(float3(cardLum), cardRGB, 1.24) * (1.18 - 0.12 * smoothstep(0.0, 0.45, v)));
        float3 hallTrans = mix(bagCol * 1.14, vividCard, cardA);
        float smokedCoat = 0.08 + 0.56 * smoothstep(0.0, 0.48, v) + 0.29 * smoothstep(0.42, 0.82, v);
        float3 smokedSqrt = mix(sqrt(max(hallTrans, float3(1e-5))), sqrt(bagCol), smokedCoat);
        wallRGB = smokedSqrt * smokedSqrt;

        float skew = x - 0.29 * v;
        float sheen = skew - (0.13 + 0.39 * u.extraParams.w);
        float flash = skew - (0.93 - 0.91 * rise);
        float frost = 0.022 * exp(-17.0 * sheen * sheen) + 0.038 * rise * exp(-130.0 * flash * flash);
        wallRGB += frost;
        float inner = max(0.0, -wallSDF) / unitScale;
        float foot = smoothstep(0.86, 1.0, pLT.y / wallH);
        float bevel = exp(-inner / 2.8);
        wallRGB += bevel * 0.068 * float3(0.92, 0.96, 1.0);
        wallRGB += foot * exp(-abs(inner - 2.2)) * 0.115;

        float thickness = max(aa, 1.25 * unitScale);
        float rim = 1.0 - smoothstep(0.0, thickness, abs(wallSDF));
        float lip = 1.0 - smoothstep(0.52 * thickness, 1.38 * thickness, abs(lipSignedDist));
        float glint = 0.80 + 0.12 * smoothstep(0.24, 0.62, x);
        float shade = smoothstep(0.55, 1.6, depth) * (1.0 - smoothstep(1.6, 5.6, depth));
        wallRGB *= 1.0 - 0.21 * shade;
        float shoulder = abs(lipInwardNorm.x);
        float bounce = (0.065 + 0.105 * shoulder + 0.050 * rise) * exp(-abs(depth - 1.15) * 1.85);
        wallRGB += seamRGB * bounce;
        float bevelLight = exp(-abs(depth - 3.25) * 0.95) * (0.045 + 0.082 * shoulder);
        wallRGB += mix(hallTrans, bagCol, 0.38) * bevelLight;
        wallRGB = mix(wallRGB, float3(0.95, 0.98, 1.0), max(glint * lip, rim * 0.46));
        float grain = (pocketHash21(floor(pLT * pxPerPt)) - 0.5) * 0.0055;
        wallRGB = max(float3(0.0), wallRGB + grain);
    } else {
        float coat = 0.045 + 0.70 * smoothstep(0.0, 0.38, v) + 0.23 * smoothstep(0.36, 0.66, v);
        float3 day = mix(sqrt(transmitted), sqrt(bagCol), coat);
        float3 night = mix(bagCol, transmitted, (0.22 + 0.06 * rise) * exp(-4.6 * v));
        wallRGB = mix(day * day, night, isDarkBag);
        float skew = x - 0.29 * v;
        float sheen = skew - (0.13 + 0.39 * u.extraParams.w);
        float flash = skew - (0.93 - 0.91 * rise);
        float frost = 0.032 * exp(-17.0 * sheen * sheen) + 0.052 * rise * exp(-130.0 * flash * flash);
        wallRGB += frost * mix(1.0, 0.042, isDarkBag);
        float inner = max(0.0, -wallSDF) / unitScale;
        float foot = smoothstep(0.86, 1.0, pLT.y / wallH);
        float bevel = exp(-inner / 2.8);
        wallRGB += bevel * mix(0.15, 0.024, isDarkBag);
        wallRGB += foot * exp(-abs(inner - 2.2)) * mix(0.20, 0.082, isDarkBag);

        float thickness = max(aa, 1.23 * unitScale);
        float rim = 1.0 - smoothstep(0.0, thickness, abs(wallSDF));
        float lip = 1.0 - smoothstep(0.55 * thickness, 1.35 * thickness, abs(lipSignedDist));
        float glint = (0.88 + 0.10 * smoothstep(0.26, 0.6, x)) * mix(1.0, 0.44, isDarkBag);
        float shade = smoothstep(0.55, 1.6, depth) * (1.0 - smoothstep(1.6, 5.6, depth));
        wallRGB *= 1.0 - mix(0.31, 0.22, isDarkBag) * shade;
        // The cut edge picks up the moving print underneath. Keep the second reflection inside the lip.
        float shoulder = abs(lipInwardNorm.x);
        float bounce = (0.055 + 0.095 * shoulder + 0.045 * rise) * exp(-abs(depth - 1.15) * 1.85);
        wallRGB += seamRGB * bounce;
        float bevelLight = exp(-abs(depth - 3.25) * 0.95) * (0.04 + 0.075 * shoulder);
        wallRGB += mix(transmitted, bagCol, 0.42) * bevelLight;
        wallRGB = mix(wallRGB, float3(1.0, 0.99, 0.98), max(glint * lip, rim * mix(0.66, 0.26, isDarkBag)));
        float grain = (pocketHash21(floor(pLT * pxPerPt)) - 0.5) * mix(0.011, 0.0014, isDarkBag);
        wallRGB = max(float3(0.0), wallRGB + grain);
    }

    // Composite front wall cleanly over exposed upper cards (never shows second sharp card inside wall!)
    float3 finalRGB = mix(sharpRGB, wallRGB, wallMask);
    float finalA = saturate(wallMask + sharpA * (1.0 - wallMask));
    if (finalA <= 1e-4) {
        return float4(0.0);
    }
    float3 mapped = slarchive::shoulderToneMap(finalRGB / max(finalA, 1e-4));
    return float4(mapped * finalA, finalA);
}

