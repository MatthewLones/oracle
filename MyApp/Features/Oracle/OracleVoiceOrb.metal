// Ported from https://beui.dev/components/agents/voice-orb
#include <metal_stdlib>
using namespace metal;

[[ stitchable ]] half4 oracleEdgeVignette(float2 position, half4 inputColor, float2 size) {
  float2 edge = min(position, size - position);
  float distance = min(edge.x, edge.y);
  float shadow = exp(-max(0.0, distance) / 38.0) * 0.075;
  return half4(0.0, 0.0, 0.0, half(shadow));
}

float oracleHash(float3 p) {
  p = fract(p * 0.1031);
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}
float oracleNoise(float3 p) {
  float3 i = floor(p);
  float3 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(mix(oracleHash(i), oracleHash(i + float3(1,0,0)), f.x),
                 mix(oracleHash(i + float3(0,1,0)), oracleHash(i + float3(1,1,0)), f.x), f.y),
             mix(mix(oracleHash(i + float3(0,0,1)), oracleHash(i + float3(1,0,1)), f.x),
                 mix(oracleHash(i + float3(0,1,1)), oracleHash(i + float3(1,1,1)), f.x), f.y), f.z);
}
float oracleFbm(float3 p) {
  return oracleNoise(p) * 0.57 + oracleNoise(p * 2.03 + 7.2) * 0.28 + oracleNoise(p * 4.07 + 3.1) * 0.15;
}
[[ stitchable ]] half4 oracleVoiceOrb(float2 position, half4 inputColor, float2 u_resolution, float u_time, float u_activity, float u_discovery) {
  float2 fragCoord = float2(position.x, u_resolution.y - position.y);
  float3 u_base = mix(float3(0.90980392, 0.45882353, 0.30196078), float3(0.38, 0.48, 0.70), u_discovery);
  float3 u_light = mix(float3(1.0, 0.87843137, 0.67450980), float3(0.88, 0.91, 1.0), u_discovery);
  float3 u_dark = mix(float3(0.20392157, 0.41960784, 0.32156863), float3(0.22, 0.25, 0.48), u_discovery);
  float2 p = (fragCoord * 2.0 - u_resolution) / min(u_resolution.x, u_resolution.y);
  float t = u_time * 0.38;
  float angle = atan2(p.y, p.x);
  float breath = sin(u_time * 1.4) * 0.008;
  float ripple = sin(angle * 3.0 + t * 2.1) * 0.55
               + sin(angle * 5.0 - t * 1.7) * 0.30
               + sin(angle * 2.0 + t) * 0.15;
  p /= 0.91 + breath + u_activity * 0.025
       + ripple * (0.004 + u_activity * 0.024);
  float r2 = dot(p, p);
  float aa = 3.0 / min(u_resolution.x, u_resolution.y);
  float alpha = 1.0 - smoothstep(1.0 - aa, 1.0, r2);
  if (alpha <= 0.0) { return half4(0.0); }
  float3 normal = float3(p, sqrt(max(0.0, 1.0 - r2)));
  float3 flow = float3(normal.xy * 1.65, normal.z * 1.4);
  flow.xy += float2(sin(normal.y * 2.6 + t), cos(normal.x * 2.3 - t * 0.8))
             * (0.25 + u_activity * 0.22);
  float3 warp = float3(oracleNoise(flow + float3(0.0, t, t * 0.3)),
                   oracleNoise(flow + float3(4.7, -t * 0.7, t)),
                   oracleNoise(flow + float3(t * 0.5, 9.2, -t))) - 0.5;
  float pigment = oracleFbm(flow + warp * 1.4 + float3(t * 0.3, -t * 0.2, t * 0.4));
  float fold = normal.x * 0.50 + normal.y * 0.32
             + sin(normal.y * 2.6 - t) * 0.30 + (pigment - 0.5) * 0.65;
  float shadow = smoothstep(-0.30, 0.42, fold);
  float3 color = mix(u_dark, u_base, shadow);
  color = mix(color, u_light, smoothstep(0.40, 0.82, pigment) * 0.34);
  float diffuse = max(0.0, dot(normal, normalize(float3(-0.4, 0.65, 1.0))));
  color *= 0.64 + 0.46 * diffuse;
  float shine = exp(-pow((fold + 0.06) * 8.0, 2.0)) * pow(normal.z, 0.65);
  float innerLight = exp(-pow((fold - 0.28) * 4.0, 2.0)) * normal.z;
  color = mix(color, u_light, innerLight * (0.18 + u_activity * 0.16));
  color = mix(color, mix(u_light, float3(1.0), 0.55), shine * 0.78);
  float gleam = pow(max(0.0, dot(normal, normalize(float3(-0.45, 0.55, 1.0)))), 24.0);
  color += gleam * 0.16;
  float rim = pow(1.0 - normal.z, 3.0);
  color = mix(color, u_light, rim * (0.36 + 0.25 * max(0.0, -normal.x)));
  float grain = oracleHash(float3(fragCoord, 1.0)) - 0.5;
  color += grain * 0.032;
  return half4(half3(clamp(color, 0.0, 1.0)), half(alpha));
}
