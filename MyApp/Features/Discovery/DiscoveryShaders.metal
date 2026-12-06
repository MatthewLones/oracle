#include <metal_stdlib>
using namespace metal;

// Curved paper displacement applied before the native perspective transform.
[[ stitchable ]] float2 discoveryCardWarp(float2 position, float4 bounds, float amount) {
    float2 uv = (position - bounds.xy) / max(bounds.zw, float2(1));
    float bend = sin(uv.x * M_PI_F) * amount;
    return position + float2(bend * (uv.y - 0.5) * 22.0,
                             bend * sin(uv.y * M_PI_F) * 13.0);
}
