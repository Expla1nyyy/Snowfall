#include <metal_stdlib>
using namespace metal;

//layout должен совпадать со структурой instance (3 × float4 = 48 байт)
struct Instance {
    float4 rect;
    float4 shape;
    float4 color;
};

struct Uniforms {
    float2 viewport;
};

struct VOut {
    float4 pos [[position]];
    float2 uv;
    float2 halfSize;
    float  corner;
    float  alpha;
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
    float2 p = s.rect.xy + c * s.rect.zw;

    VOut o;
    o.pos      = float4(p.x / u.viewport.x * 2.0 - 1.0,
                        1.0 - p.y / u.viewport.y * 2.0,
                        0.0, 1.0);
    o.uv       = c;
    o.halfSize = s.rect.zw;
    o.corner   = s.shape.x;
    o.alpha    = s.shape.y;
    o.color    = s.color.rgb;
    return o;
}

fragment float4 snowFragment(VOut vin [[stage_in]])
{
    // corner == halfSize -> круг (снежинка), corner < halfSize -> капсула (сугроб)
    float2 p = vin.uv * vin.halfSize;
    float  r = min(vin.corner, min(vin.halfSize.x, vin.halfSize.y));
    float2 d = abs(p) - (vin.halfSize - r);
    float  dist = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;

    float a = clamp(0.5 - dist, 0.0, 1.0) * vin.alpha;   // ~1px антиалиасинг
    return float4(vin.color * a, a);                     // premultiplied alpha
}
