#include <metal_stdlib>
using namespace metal;

struct Raster {
    float4 position [[position]];
    float2 uv;
};

struct Camera {
    float4 u, v, intrinsics;
    float4x4 pose;
    float4 effects;
};

vertex Raster scanVertex(uint index [[vertex_id]], constant Camera &camera [[buffer(0)]]) {
    float2 xy = float2((index << 1) & 2, index & 2);
    float3 p = float3(xy, 1);
    return {float4(xy * float2(2, -2) + float2(-1, 1), 0, 1),
            float2(dot(p, camera.u.xyz), dot(p, camera.v.xyz))};
}

constexpr sampler linearFilter(address::clamp_to_edge, filter::linear);
constexpr sampler nearest(address::clamp_to_edge, filter::nearest);

static float3 cartoon(float3 rgb, float y, float2 uv, texture2d<float> luma,
                      float silhouette, float occlusion) {
    float2 stepSize = 2.2 / float2(luma.get_width(), luma.get_height());
    float2 dx = float2(stepSize.x, 0);
    float2 dy = float2(0, stepSize.y);
    float4 around = float4(luma.sample(linearFilter, uv-dx, level(0)).r, luma.sample(linearFilter, uv+dx, level(0)).r,
                           luma.sample(linearFilter, uv-dy, level(0)).r, luma.sample(linearFilter, uv+dy, level(0)).r);
    // Simplify flat colours while preserving edges, especially against bright windows.
    float4 weights = 1.0 - smoothstep(0.04, 0.15, abs(around-y));
    float light = (2.0*y + dot(weights, around)) / (2.0 + dot(weights, float4(1)));
    float ramp = saturate(light * 1.09 + 0.045) * 6.0;
    float bands = (floor(ramp) + smoothstep(0.36, 0.64, fract(ramp))) / 6.0;
    float tone = mix(ramp / 6.0, bands, 0.66);
    float3 shade = mix(float3(0.016, 0.065, 0.135), float3(0.080, 0.024, -0.055), light);
    float3 paint = saturate(tone + shade + (rgb - y) * 1.64);
    float edge = smoothstep(0.09, 0.31, length(around.xz - around.yw));
    float ink = max(silhouette * 0.78, edge * 0.88);
    return mix(paint * (1.0 - 0.21 * occlusion), float3(0.034, 0.095, 0.183), ink);
}

fragment half4 scanPaint(Raster input [[stage_in]], texture2d<float> luma [[texture(0)]],
                         texture2d<float> chroma [[texture(1)]], texture2d<float> depth [[texture(2)]],
                         constant Camera &camera [[buffer(0)]]) {
    float2 uv = input.uv;
    float y = luma.sample(linearFilter, uv).r;
    float2 c = chroma.sample(linearFilter, uv).rg - 0.5;
    float3 rgb = saturate(y + float3(1.402*c.y, -0.3441*c.x - 0.7141*c.y, 1.772*c.x));
    float2 hit = depth.sample(nearest, uv).rg;
    float2 soft = depth.sample(linearFilter, uv).rg;
    float z = abs(hit.x - soft.x) < 0.12 ? soft.x : hit.x;
    float2 ray = (uv - camera.intrinsics.zw) / camera.intrinsics.xy;
    float3 tile = (camera.pose * float4(ray.x*z, -ray.y*z, -z, 1)).xyz / 0.30;
    float3 grad = clamp(fwidth(tile), 0.0001, 0.5);
    float3 dist = abs(fract(tile - 0.5) - 0.5);
    float3 pixel = min(dist / grad, 32.0) + 16.0 * (1.0 - smoothstep(0.001, 0.004, grad));
    float line = 1.0 - smoothstep(0.0, 1.9, min(pixel.x, min(pixel.y, pixel.z)));
    float corner = min(pixel.x + pixel.y, min(pixel.x + pixel.z, pixel.y + pixel.z));
    float pin = 1.0 - smoothstep(2.6, 4.0, corner);
    float stable = 1.0 - smoothstep(0.016, 0.11, fwidth(z));

    // Missing or low-confidence depth never inherits colour from adjacent returns.
    if (hit.y == 0) return half4(half3(rgb), 1);
    if (hit.y < 0.75) {
        float3 gold = float3(1.0, 0.72, 0.08);
        float strength = saturate(0.075 + stable * (line*0.49 + pin*0.63));
        return half4(half3(mix(rgb, gold, strength * smoothstep(0.08, 0.39, soft.y))), 1);
    }
    float2 dx = float2(1.0 / depth.get_width(), 0);
    float2 dy = float2(0, 1.0 / depth.get_height());
    float4 neighbours = float4(depth.sample(nearest, uv-dx, level(0)).r, depth.sample(nearest, uv+dx, level(0)).r,
                               depth.sample(nearest, uv-dy, level(0)).r, depth.sample(nearest, uv+dy, level(0)).r);
    float4 delta = (neighbours - hit.x) * step(0.2, neighbours);
    float rim = smoothstep(0.10, 0.28, max(max(delta.x, delta.y), max(delta.z, delta.w)));
    float contact = smoothstep(0.10, 0.28, -min(min(delta.x, delta.y), min(delta.z, delta.w)));
    float3 mint = float3(0.18, 1.0, 0.88);
    float3 painted = cartoon(rgb, y, uv, luma, rim, contact);
    float progress = camera.effects.x;
    float wave = 1.0 - smoothstep(0.0, 0.21, abs(progress - input.position.x * camera.effects.y));
    float flare = wave * camera.effects.z;
    float sparkle = 1.0 - smoothstep(2.4, 4.2 + 7.0 * flare, corner);
    float trim = 0.06 + stable * (sparkle * 0.76 + line * 0.09) + rim * 0.28;
    float3 result = mix(painted, mint, saturate(trim + flare * 0.23));
    result += flare * (0.10 + sparkle * 0.60);
    return half4(half3(mix(rgb, result, smoothstep(0.17, 0.73, soft.y))), 1);
}
