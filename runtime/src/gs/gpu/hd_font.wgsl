struct GlyphQuad {
    pos: vec4<f32>,
    uv: vec4<f32>,
    fg: vec4<f32>,
    edge: vec4<f32>,
};

struct Vary {
    @builtin(position) pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
    @location(1) fg: vec4<f32>,
    @location(2) edge: vec4<f32>,
};

@group(0) @binding(0) var<storage, read> quads: array<GlyphQuad>;
@group(0) @binding(1) var atlas_tex: texture_2d<f32>;
@group(0) @binding(2) var atlas_smp: sampler;

@vertex
fn vs(@builtin(vertex_index) vid: u32) -> Vary {
    let q = quads[vid / 6u];
    let c = vid % 6u;
    var cx = 0.0;
    var cy = 0.0;
    if (c == 1u || c == 4u) {
        cy = 1.0;
    } else if (c == 2u) {
        cx = 1.0;
    } else if (c == 3u) {
        cx = 1.0;
    } else if (c == 5u) {
        cx = 1.0;
        cy = 1.0;
    }
    var out: Vary;
    out.pos = vec4<f32>(mix(q.pos.x, q.pos.z, cx), mix(q.pos.y, q.pos.w, cy), 0.0, 1.0);
    out.uv = vec2<f32>(mix(q.uv.x, q.uv.z, cx), mix(q.uv.y, q.uv.w, cy));
    out.fg = q.fg;
    out.edge = q.edge;
    return out;
}

@fragment
fn fs(in: Vary) -> @location(0) vec4<f32> {
    let s = textureSample(atlas_tex, atlas_smp, in.uv);
    let fill_a = s.r;
    let edge_a = s.g;
    let out_a = max(fill_a, edge_a);
    if (out_a < 0.004) {
        discard;
    }
    let premul_rgb = in.fg.rgb * fill_a + in.edge.rgb * (edge_a * (1.0 - fill_a));
    return vec4<f32>(premul_rgb / out_a, out_a * in.fg.a);
}
