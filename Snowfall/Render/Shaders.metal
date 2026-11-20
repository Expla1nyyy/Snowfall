#include <metal_stdlib>
using namespace metal;

// layout совпадает со Swift Instance: 4 × float4 = 64 байта
struct Instance {
    float4 quad;    // cx, cy, quadHalfW, quadHalfH  (квад с запасом под ореол)
    float4 body;    // coreHalfW, coreHalfH, corner, alpha
    float4 fx;      // glow, softness, -, -
    float4 color;   // r, g, b, -
};

struct Uniforms { float2 viewport; };

struct VOut {
    float4 pos [[position]];
    float2 px;
    float2 coreHalf;
    float  corner;
    float  alpha;
    float  glow;
    float  soft;
    float3 color;
};

constant float2 kCorners[4] = {
    float2(-1.0, -1.0), float2(1.0, -1.0),
    float2(-1.0,  1.0), float2(1.0,  1.0)
};

vertex VOut snowVertex(uint vid [[vertex_id]],
                       uint iid [[instance_id]],
                       const device Instance* instances [[buffer(0)]],
                       constant Uniforms& u [[buffer(1)]])
{
    Instance s = instances[iid];
    float2 c = kCorners[vid];
    float2 p = s.quad.xy + c * s.quad.zw;

    VOut o;
    o.pos      = float4(p.x / u.viewport.x * 2.0 - 1.0,
                        1.0 - p.y / u.viewport.y * 2.0, 0.0, 1.0);
    o.px       = c * s.quad.zw;
    o.coreHalf = s.body.xy;
    o.corner   = s.body.z;
    o.alpha    = s.body.w;
    o.glow     = s.fx.x;
    o.soft     = max(s.fx.y, 0.5);
    o.color    = s.color.rgb;
    return o;
}

fragment float4 snowFragment(VOut v [[stage_in]])
{
    float  r = min(v.corner, min(v.coreHalf.x, v.coreHalf.y));
    float2 d = abs(v.px) - (v.coreHalf - r);
    float  dist = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;

    float core = clamp(0.5 - dist / v.soft, 0.0, 1.0);
    float halo = exp(-max(dist, 0.0) * (0.55 / v.soft)) * v.glow;
    float a = clamp(core + halo * 0.5, 0.0, 1.0) * v.alpha;
    return float4(v.color * a, a);   // premultiplied
}
