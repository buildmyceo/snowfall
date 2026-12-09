import Foundation

enum MetalShaderSource {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float2 viewportSize;
    float time;
    float scaleFactor;
};

// MARK: - Terrain & Icicles

struct TerrainVertex {
    float2 position;
    float2 uv;
    float edgeFactor;
    float kind; // 0 = snowbank/cap, 1 = icicle
};

struct TerrainOut {
    float4 position [[position]];
    float2 worldPos;
    float2 uv;
    float edgeFactor;
    float kind;
};

vertex TerrainOut terrainVertex(
    const device TerrainVertex *vertices [[buffer(0)]],
    constant Uniforms &u [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    TerrainVertex v = vertices[vid];
    float2 ndc = (v.position / u.viewportSize) * 2.0 - 1.0;
    TerrainOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.worldPos = v.position;
    out.uv = v.uv;
    out.edgeFactor = v.edgeFactor;
    out.kind = v.kind;
    return out;
}

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

fragment float4 terrainFragment(TerrainOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    if (in.kind > 0.5) {
        // Translucent icy icicle
        float ridge = 1.0 - abs(in.uv.x * 2.0 - 1.0);
        float tipAlpha = smoothstep(0.0, 0.25, in.edgeFactor);
        float3 iceCol = mix(float3(0.75, 0.90, 1.0), float3(0.97, 0.99, 1.0), pow(ridge, 2.2));
        float alpha = (0.48 + 0.36 * ridge) * tipAlpha;
        return float4(iceCol * alpha, alpha);
    }

    // Smooth snowbank / window-top snow cap
    float e = clamp(in.edgeFactor, 0.0, 1.0);
    float3 deepSnow = float3(0.83, 0.91, 0.98);
    float3 midSnow  = float3(0.94, 0.97, 1.00);
    float3 rimSnow  = float3(1.00, 1.00, 1.00);

    float3 col = mix(deepSnow, midSnow, smoothstep(0.0, 0.72, e));
    col = mix(col, rimSnow, smoothstep(0.74, 0.96, e));

    // Subtle frosty crystalline sparkle in snow
    float2 cell = floor(in.worldPos * 0.45);
    float rnd = hash21(cell);
    float glint = pow(max(0.0, sin(u.time * 2.4 + rnd * 40.0)), 14.0) * step(0.93, rnd);
    col += float3(0.18, 0.22, 0.28) * glint;

    // Soft top anti-aliasing & bottom fade
    float topAA = 1.0 - smoothstep(0.94, 1.0, e);
    float bottomSoft = smoothstep(0.0, 0.08, e);
    float alpha = 0.94 * mix(0.85, 1.0, e) * mix(1.0, topAA, step(0.94, e)) * mix(0.65, 1.0, bottomSoft);
    return float4(col * alpha, alpha);
}

// MARK: - Snowflakes & Burst Particles

struct FlakeInstance {
    float2 center;
    float radius;
    float rotation;
    float opacity;
    float kind; // 0 = puff, 1 = 6-pt crystal, 2 = bokeh, 3 = sparkle
    float depth;
    float pad;
};

struct FlakeOut {
    float4 position [[position]];
    float2 localUV;
    float opacity;
    float kind;
    float depth;
    float radius;
};

vertex FlakeOut flakeVertex(
    const device FlakeInstance *instances [[buffer(0)]],
    constant Uniforms &u [[buffer(1)]],
    uint vid [[vertex_id]],
    uint iid [[instance_id]]
) {
    const float2 quad[6] = {
        float2(-1, -1), float2(1, -1), float2(-1, 1),
        float2(-1, 1),  float2(1, -1), float2(1, 1)
    };
    FlakeInstance inst = instances[iid];
    float2 q = quad[vid];
    float c = cos(inst.rotation);
    float s = sin(inst.rotation);
    float2 rotQ = float2(q.x * c - q.y * s, q.x * s + q.y * c);
    float2 world = inst.center + rotQ * inst.radius * 1.35;
    float2 ndc = (world / u.viewportSize) * 2.0 - 1.0;

    FlakeOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.localUV = q * 1.35;
    out.opacity = inst.opacity;
    out.kind = inst.kind;
    out.depth = inst.depth;
    out.radius = inst.radius;
    return out;
}

fragment float4 flakeFragment(FlakeOut in [[stage_in]]) {
    float2 p = in.localUV;
    float r = length(p);
    if (r > 1.3) discard_fragment();

    float alpha = 0.0;
    float3 col = float3(0.96, 0.985, 1.0);

    if (in.kind < 0.5) {
        // Soft fluffy puff snowflake
        float core = exp(-r * r * 3.8);
        float crisp = smoothstep(0.62, 0.15, r) * 0.45;
        alpha = clamp(core + crisp, 0.0, 1.0) * in.opacity;
    } else if (in.kind < 1.5) {
        // Procedural 6-pointed crystalline snowflake
        float angle = atan2(p.y, p.x);
        float sector = 3.14159265 / 3.0;
        float a = abs(fmod(angle + 6.2831853, sector) - sector * 0.5);
        float2 fp = float2(cos(a), sin(a)) * r;

        // Main stem along +X
        float stem = smoothstep(0.095, 0.025, abs(fp.y)) * smoothstep(1.02, 0.85, fp.x);
        // Two V-shaped branches
        float2 b1 = fp - float2(0.42, 0.0);
        float b1Dist = abs(b1.y - b1.x * 0.82);
        float branch1 = smoothstep(0.075, 0.02, b1Dist) * step(0.0, b1.x) * smoothstep(0.36, 0.25, b1.x);

        float2 b2 = fp - float2(0.68, 0.0);
        float b2Dist = abs(b2.y - b2.x * 0.82);
        float branch2 = smoothstep(0.065, 0.018, b2Dist) * step(0.0, b2.x) * smoothstep(0.24, 0.16, b2.x);

        float centerDot = smoothstep(0.22, 0.06, r);
        float halo = exp(-r * r * 3.2) * 0.24;
        float shape = max(max(stem, centerDot), max(branch1, branch2));
        alpha = clamp(shape + halo, 0.0, 1.0) * in.opacity;
        col = float3(0.98, 0.995, 1.0);
    } else if (in.kind < 2.5) {
        // Dreamy foreground bokeh snow orb
        float ring = smoothstep(0.98, 0.65, r) * (0.65 + 0.35 * smoothstep(0.35, 0.78, r));
        alpha = ring * in.opacity;
        col = float3(0.94, 0.98, 1.0);
    } else {
        // 4-point twinkling magic sparkle
        float star = max(
            exp(-abs(p.x) * 8.0) * exp(-abs(p.y) * 1.8),
            exp(-abs(p.y) * 8.0) * exp(-abs(p.x) * 1.8)
        );
        float glow = exp(-r * r * 4.5) * 0.5;
        alpha = clamp(star + glow, 0.0, 1.0) * in.opacity;
        col = float3(0.95, 0.99, 1.0);
    }

    return float4(col * alpha, alpha);
}

// MARK: - 3D Lit Snowball & Snap Guide Ring

struct SnowballInstance {
    float2 center;
    float2 radii;       // radiusX, radiusY
    float rotation;
    float opacity;
    float isPreview;    // > 0.5 = magnetic snap guide ring
    float blush;        // subtle pink blush tint when hit or happy
};

struct SnowballOut {
    float4 position [[position]];
    float2 localUV;
    float rotation;
    float opacity;
    float isPreview;
    float blush;
};

vertex SnowballOut snowballVertex(
    const device SnowballInstance *instances [[buffer(0)]],
    constant Uniforms &u [[buffer(1)]],
    uint vid [[vertex_id]],
    uint iid [[instance_id]]
) {
    const float2 quad[6] = {
        float2(-1, -1), float2(1, -1), float2(-1, 1),
        float2(-1, 1),  float2(1, -1), float2(1, 1)
    };
    SnowballInstance inst = instances[iid];
    float2 q = quad[vid];
    float2 world = inst.center + q * inst.radii * 1.18;
    float2 ndc = (world / u.viewportSize) * 2.0 - 1.0;

    SnowballOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.localUV = q * 1.18;
    out.rotation = inst.rotation;
    out.opacity = inst.opacity;
    out.isPreview = inst.isPreview;
    out.blush = inst.blush;
    return out;
}

fragment float4 snowballFragment(SnowballOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    float2 p = in.localUV;
    float r = length(p);

    if (in.isPreview > 0.5) {
        // Pulsing dashed snap guide ring
        float angle = atan2(p.y, p.x) + u.time * 1.8;
        float dash = step(0.0, sin(angle * 10.0));
        float ring = smoothstep(0.09, 0.02, abs(r - 0.96));
        float fill = smoothstep(1.0, 0.0, r) * 0.14;
        float alpha = (ring * dash * 0.9 + fill) * in.opacity;
        float3 guideCol = float3(0.55, 0.90, 1.0);
        return float4(guideCol * alpha, alpha);
    }

    // Subtle soft ground/drop shadow around bottom edge
    float2 sp = p - float2(0.04, -0.09);
    float shadowDist = length(sp);
    float dropShadow = smoothstep(1.12, 0.72, shadowDist) * 0.24 * (1.0 - smoothstep(0.95, 1.02, r));

    if (r > 1.12) discard_fragment();

    float ballMask = 1.0 - smoothstep(0.96, 1.01, r);
    if (ballMask <= 0.001) {
        float3 sh = float3(0.08, 0.15, 0.28);
        float a = dropShadow * in.opacity;
        return float4(sh * a, a);
    }

    // 3D sphere normal
    float z = sqrt(max(0.0, 1.0 - min(1.0, r * r)));
    float3 N = normalize(float3(p.x, p.y, z));
    float3 L = normalize(float3(-0.42, 0.62, 0.66));
    float diff = max(0.0, dot(N, L));

    // Ambient blue sky shadow & warm snow highlight
    float3 shadowCol = float3(0.76, 0.86, 0.96);
    float3 midCol    = float3(0.95, 0.975, 1.0);
    float3 litCol    = float3(1.0, 1.0, 1.0);

    float3 col = mix(shadowCol, midCol, smoothstep(0.0, 0.55, diff));
    col = mix(col, litCol, smoothstep(0.55, 0.98, diff));

    // Fresnel winter rim light
    float rim = pow(1.0 - z, 2.6);
    col += float3(0.08, 0.12, 0.18) * rim * 0.65;

    // Rotating granular snow texture so rolling is visibly tactile!
    float c = cos(in.rotation);
    float s = sin(in.rotation);
    float2 rp = float2(p.x * c - p.y * s, p.x * s + p.y * c);
    float grain = hash21(floor(rp * 14.0));
    col -= float3(0.04, 0.03, 0.01) * step(0.82, grain) * (1.0 - diff * 0.6);

    // Subtle rosy blush when hit by snowball
    if (in.blush > 0.01) {
        col = mix(col, float3(1.0, 0.82, 0.86), in.blush * 0.25);
    }

    float finalAlpha = ballMask * in.opacity;
    return float4(col * finalAlpha, finalAlpha);
}

// MARK: - Textured Sprite Atlas Quads (Hats, Scarves, Faces, Arms, Splats)

struct SpriteInstance {
    float2 center;
    float2 size;
    float rotation;
    float opacity;
    float2 pad;
    float4 uvRect;      // u0, v0, u1, v1
    float4 tint;
};

struct SpriteOut {
    float4 position [[position]];
    float2 uv;
    float4 tint;
    float opacity;
};

vertex SpriteOut spriteVertex(
    const device SpriteInstance *instances [[buffer(0)]],
    constant Uniforms &u [[buffer(1)]],
    uint vid [[vertex_id]],
    uint iid [[instance_id]]
) {
    // Cocoa screen Y+ is UP; Atlas UV v0 is TOP (0.0) and v1 is BOTTOM (1.0)
    const float2 quad[6] = {
        float2(-0.5, -0.5), float2(0.5, -0.5), float2(-0.5, 0.5),
        float2(-0.5, 0.5),  float2(0.5, -0.5), float2(0.5, 0.5)
    };
    const float2 uvCoords[6] = {
        float2(0, 1), float2(1, 1), float2(0, 0),
        float2(0, 0), float2(1, 1), float2(1, 0)
    };

    SpriteInstance inst = instances[iid];
    float2 q = quad[vid] * inst.size;
    float c = cos(inst.rotation);
    float s = sin(inst.rotation);
    float2 rotQ = float2(q.x * c - q.y * s, q.x * s + q.y * c);
    float2 world = inst.center + rotQ;
    float2 ndc = (world / u.viewportSize) * 2.0 - 1.0;

    float2 rawUV = uvCoords[vid];
    float2 uv = mix(inst.uvRect.xy, inst.uvRect.zw, rawUV);

    SpriteOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.uv = uv;
    out.tint = inst.tint;
    out.opacity = inst.opacity;
    return out;
}

fragment float4 spriteFragment(
    SpriteOut in [[stage_in]],
    texture2d<float> atlas [[texture(0)]],
    sampler atlasSampler [[sampler(0)]]
) {
    float4 tex = atlas.sample(atlasSampler, in.uv);
    float4 tinted = float4(tex.rgb * in.tint.rgb * in.tint.a, tex.a * in.tint.a) * in.opacity;
    return tinted;
}
"""#
}
