#include <metal_stdlib>
#include <metal_raytracing>
using namespace metal;
using namespace raytracing;

constant float PI = 3.14159265358979;
constant bool TRACED [[function_constant(0)]];      // false on chips that cannot trace rays
constant bool FEW_RAYS [[function_constant(1)]];    // chips that trace without hardware for it
// false for the wheel's own pipeline: it writes no coverage and throws no fragment away, so the chip can skip every
// layer of the wheel that is hidden before running its rays (with either, each layer behind would be traced too)
constant bool ALL_PARTS [[function_constant(2)]];

// ------------------------------------------------------------------ shared structs (mirror Swift)
struct VertexIn { packed_float3 p; packed_float3 n; float2 uv; };

struct FrameU {
    float4x4 viewProj;
    float4x4 view;
    float4x4 shadowViewProj;
    float4 cameraPos;     // xyz, w = time
    float4 keyPos;        // xyz, w = light radius
    float4 keyDir;        // xyz, w = cos outer
    float4 keyColor;      // rgb * intensity, w = cos inner
    float4 fill0Pos, fill0Color, fill1Pos, fill1Color;
    float4 ballPos;       // xyz, w = radius
    float4 params;        // x env intensity, y shadow bias, z ball AO on, w prefilter levels
    float4 look;          // x radiance of the lamp over the wheel
    float4 rotor;         // x rotor angle, y 1 = trace the wheel's own reflections
    float4 slot0;         // slot reel window centre xyz, w half width
    float4 slot1;         // x half height, y reel lamp, z win flicker, w number of reels
    float4 slot2;         // angular speed of reels 0..3
    float4 slot3;         // x angular speed of reel 4
    float4 scr0, scr1, scr2, scr3, scr4, scr5;   // video screen, see FrameU in Support.swift
};

struct ObjectU {
    float4x4 model;
    int4 info;            // x material, y sample mask, z flags
};

struct Material {
    float4 base;          // rgb, a = roughness
    float4 props;         // metallic, clearcoat, coat roughness, texMode
    float4 extra;         // uvScale, ao mode, specular scale, unused
};

struct VOut {
    float4 pos [[position]];
    float3 wpos;
    float3 wnorm;
    float3 lpos;
    float3 lnorm;
    float2 uv;
    float viewZ;
    float ao;
};

struct GOut {
    half4 color [[color(0)]];
    float2 aux [[color(1)]];      // x = view depth * coverage, y = coverage (live geometry)
    uint mask [[sample_mask, function_constant(ALL_PARTS)]];
};

// ------------------------------------------------------------------ helpers
float2 equirectUV(float3 d) {
    return float2(0.5 + atan2(d.x, -d.z) / (2.0 * PI), acos(clamp(d.y, -1.0, 1.0)) / PI);
}
float3 equirectDir(float2 uv) {
    float th = uv.y * PI, ph = (uv.x - 0.5) * 2.0 * PI;
    return float3(sin(th) * sin(ph), cos(th), -sin(th) * cos(ph));
}

float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}
float V_SmithJointApprox(float NoV, float NoL, float a) {
    float gv = NoL * (NoV * (1.0 - a) + a);
    float gl = NoV * (NoL * (1.0 - a) + a);
    return 0.5 / max(gv + gl, 1e-5);
}
float3 F_Schlick(float3 f0, float VoH) {
    float f = pow(1.0 - VoH, 5.0);
    return f0 + (1.0 - f0) * f;
}
// Karis' analytic environment BRDF approximation
float2 EnvBRDFApprox(float rough, float NoV) {
    const float4 c0 = float4(-1, -0.0275, -0.572, 0.022);
    const float4 c1 = float4(1, 0.0425, 1.04, -0.04);
    float4 r = rough * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
    return float2(-1.04, 1.04) * a004 + r.zw;
}

float3 sampleEnv(texture2d<half> env, sampler s, float3 d, float lod) {
    return float3(env.sample(s, equirectUV(d), level(lod)).rgb);
}

// ------------------------------------------------------------------ geometry pass
vertex VOut vs_main(uint vid [[vertex_id]],
                    const device VertexIn* verts [[buffer(0)]],
                    constant FrameU& f [[buffer(1)]],
                    constant ObjectU& o [[buffer(2)]],
                    const device float* bakedAO [[buffer(5)]]) {
    VertexIn v = verts[vid];
    float4 wp = o.model * float4(float3(v.p), 1.0);
    VOut out;
    out.pos = f.viewProj * wp;
    out.wpos = wp.xyz;
    out.wnorm = normalize((o.model * float4(float3(v.n), 0.0)).xyz);
    out.lpos = float3(v.p);
    out.lnorm = float3(v.n);
    out.uv = v.uv;
    out.viewZ = -(f.view * wp).z;
    out.ao = o.info.z == 0 ? bakedAO[vid] : 1.0;     // the wheel's parts carry traced occlusion
    return out;
}

vertex float4 vs_shadow(uint vid [[vertex_id]],
                        const device VertexIn* verts [[buffer(0)]],
                        constant FrameU& f [[buffer(1)]],
                        constant ObjectU& o [[buffer(2)]]) {
    VertexIn v = verts[vid];
    return f.shadowViewProj * (o.model * float4(float3(v.p), 1.0));
}

float shadowPCF(depth2d<float> sm, sampler cmp, float3 wpos, float3 n, constant FrameU& f) {
    float4 sp = f.shadowViewProj * float4(wpos + n * 0.0015, 1.0);
    float3 c = sp.xyz / sp.w;
    float2 uv = float2(c.x * 0.5 + 0.5, 0.5 - c.y * 0.5);
    if (any(uv < 0.0) || any(uv > 1.0)) return 1.0;
    float d = c.z - f.params.y;
    float2 texel = 1.0 / float2(sm.get_width(), sm.get_height());
    float sum = 0.0;
    // soft key light: wide-ish kernel
    for (int y = -2; y <= 2; y++)
        for (int x = -2; x <= 2; x++)
            sum += sm.sample_compare(cmp, uv + float2(x, y) * texel * 1.6, d);
    return sum / 25.0;
}

// ---- material textures
constant float PHOTO_BURL_SCALE = 2.2;   // one tile of the burl photo = 45 cm
constant float PHOTO_GAIN = 0.85;
/// The photographed burl under old lacquer: browner and quieter than the raw photograph.
float3 burlTone(float3 c) {
    float l = dot(c, float3(0.25, 0.65, 0.10));
    return pow(max(mix(float3(l) * float3(1.18, 0.96, 0.78), c, 0.62), 0.0), 1.10) * float3(0.84, 0.86, 0.92);
}
float3 woodAt(texture2d<half> wood, sampler s, float2 uv, thread float& gloss) {
    half4 w = wood.sample(s, uv, bias(-0.6));
    float3 c = float3(w.rgb);
    // darker grain soaks up a little more lacquer -> slightly less glossy
    gloss = float(w.a) * saturate(dot(c, float3(0.2126, 0.7152, 0.0722)) * 4.0 + 0.35);
    return c;
}

// ---- the wheel's own reflections, traced against its real geometry (instances: 0 bowl, 1 rotor, 2 ball)
struct TriData { packed_float3 n0, n1, n2; packed_float2 uv0, uv1, uv2; uint mat; };

struct WheelTex {
    texture2d<half> burl, straight, book, ring, irradiance, prefiltered;
    depth2d<float> shadowMap;
    sampler rep, clampS, cmp;
};

/// The brass-hooded lamp over the wheel: a long opal diffuser, seen only in reflections (the camera looks down).
float3 hoodLamp(float3 o, float3 d, float rough, constant FrameU& f) {
    if (d.y < 0.05) return 0.0;
    float t = (1.30 - o.y) / d.y;
    float2 q = (o + d * t).xz - float2(0.05, -0.10);
    float soft = 0.035 + rough * t * 0.9;
    float2 h = float2(0.17, 0.52), e = smoothstep(h + soft, h - soft, abs(q));
    float level = (h.x * h.y) / ((h.x + soft * 0.5) * (h.y + soft * 0.5));
    return float3(1.0, 0.80, 0.56) * f.look.x * e.x * e.y * level;
}

float3 traceWheel(float3 P, float3 R, float rough, constant FrameU& f, constant Material* mats, WheelTex T,
                  instance_acceleration_structure scene, float lamp) {
    float3 thr = 1.0;
    float levels = f.params.w;
    float3 o = P, d = R;
    float spread = 0.02 + rough;
    const float ca = cos(f.rotor.x), sa = sin(f.rotor.x);
    for (int b = 0; b < 3; b++) {
        intersector<triangle_data, instancing> it;
        it.assume_geometry_type(geometry_type::triangle);
        it.force_opacity(forced_opacity::opaque);
        ray r(o, d, 0.0002, 1.5);
        auto h = it.intersect(r, scene, 0xFF);
        if (h.type == intersection_type::none) break;
        const device TriData& t = *(const device TriData*)h.primitive_data;
        float2 bc = h.triangle_barycentric_coord;
        float3 bw = float3(1.0 - bc.x - bc.y, bc.x, bc.y);
        float3 ln = normalize(float3(t.n0) * bw.x + float3(t.n1) * bw.y + float3(t.n2) * bw.z);
        float2 uv = float2(t.uv0) * bw.x + float2(t.uv1) * bw.y + float2(t.uv2) * bw.z;
        float3 H = o + d * h.distance;
        float3 lp = H, N = ln;
        if (h.instance_id == 1) {      // into and out of rotor space
            lp = float3(ca * H.x + sa * H.z, H.y, -sa * H.x + ca * H.z);
            N = float3(ca * ln.x - sa * ln.z, ln.y, sa * ln.x + ca * ln.z);
        }
        if (dot(N, d) > 0.0) N = -N;
        Material m = mats[t.mat];
        float3 alb = m.base.rgb;
        int mode = int(m.props.w);
        float lod = clamp(log2(1.0 + h.distance * spread * 900.0), 0.0, 6.0);
        float lr = length(lp.xz), la = atan2(lp.z, lp.x);
        float ao = 1.0;
        if (mode == 1) alb *= burlTone(float3(T.burl.sample(T.rep, lp.xz * PHOTO_BURL_SCALE + 0.5, level(lod)).rgb)) * PHOTO_GAIN;
        else if (mode == 2) alb *= float3(T.straight.sample(T.rep, float2(la / (2.0 * PI) * 4.0, lp.y * 3.0), level(lod)).rgb) * 0.85;
        else if (mode == 3) alb *= float3(T.ring.sample(T.clampS, float2(fract(uv.x), uv.y), level(lod)).rgb);
        else if (mode == 4) { alb *= float3(T.ring.sample(T.clampS, float2(fract(la / (2.0 * PI) + 1.0), 0.88), level(min(lod, 3.0))).rgb); ao = 0.45; }
        else if (mode == 5) { alb *= float3(T.book.sample(T.clampS, lp.xz * (0.5 / 0.205) + 0.5, level(lod)).rgb); ao = mix(0.25, 1.0, smoothstep(0.060, 0.125, lr)); }
        if (mode == 6 || mode == 7) ao = mix(0.35, 1.0, smoothstep(0.010, 0.026, lp.y));
        if (m.props.x > 0.5) {         // metal: carry on to what it reflects
            thr *= alb * ao;
            o = H + N * 0.0002; d = reflect(d, N);
            spread += 0.3;
            continue;
        }
        float3 irr = float3(T.irradiance.sample(T.clampS, equirectUV(N)).rgb);
        float3 Lv = f.keyPos.xyz - H;
        float dl = length(Lv);
        float3 L = Lv / dl;
        float spot = smoothstep(f.keyDir.w, f.keyColor.w, dot(-L, f.keyDir.xyz));
        float sh = shadowPCF(T.shadowMap, T.cmp, H, N, f);
        float3 key = f.keyColor.rgb * spot * sh * saturate(dot(N, L)) / (dl * dl) / PI;
        float3 col = alb * (irr * ao + key);
        if (m.props.y > 0.0) {         // its lacquer shows the room
            float3 R2 = reflect(d, N);
            float F = (0.04 + 0.96 * pow(1.0 - saturate(dot(-d, N)), 5.0)) * m.props.y;
            col = col * (1.0 - F) + sampleEnv(T.prefiltered, T.clampS, R2, 1.5) * F * ao;
        }
        return thr * col;
    }
    return thr * (sampleEnv(T.prefiltered, T.clampS, d, max(rough, 0.24) * (levels - 1.0)) + lamp * hoodLamp(o, d, rough, f));
}

/// Cosine-weighted visibility per vertex, short range, traced once at launch with the rotor at rest.
kernel void k_bake_ao(const device VertexIn* verts [[buffer(0)]], device float* out [[buffer(1)]],
                      instance_acceleration_structure scene [[buffer(2)]], uint id [[thread_position_in_grid]]) {
    float3 N = normalize(float3(verts[id].n)), P = float3(verts[id].p) + N * 0.0006;
    float3 up = abs(N.y) < 0.99 ? float3(0, 1, 0) : float3(1, 0, 0);
    float3 T = normalize(cross(up, N)), B = cross(N, T);
    const uint COUNT = 192;
    const float reach = 0.09;
    float open = 0.0;
    intersector<triangle_data, instancing> it;
    it.assume_geometry_type(geometry_type::triangle);
    it.force_opacity(forced_opacity::opaque);
    for (uint i = 0; i < COUNT; i++) {
        float2 xi = float2((float(i) + 0.5) / float(COUNT), float(reverse_bits(i)) * 2.3283064365386963e-10);
        float ph = 2.0 * PI * xi.x, ct = sqrt(1.0 - xi.y), st = sqrt(xi.y);
        ray r(P, T * (st * cos(ph)) + B * (st * sin(ph)) + N * ct, 0.0, reach);
        auto h = it.intersect(r, scene, 0x3);        // not the ball
        open += h.type == intersection_type::none ? 1.0 : 0.85 * smoothstep(0.0, 1.0, h.distance / reach);
    }
    out[id] = open / float(COUNT);
}

// cheap value noise for surface imperfections (smudges, clay grain, wear)
float hash13(float3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
float vnoise3(float3 p) {
    float3 i = floor(p), u = fract(p); u = u * u * (3.0 - 2.0 * u);
    float a = mix(mix(hash13(i), hash13(i + float3(1, 0, 0)), u.x), mix(hash13(i + float3(0, 1, 0)), hash13(i + float3(1, 1, 0)), u.x), u.y);
    float b = mix(mix(hash13(i + float3(0, 0, 1)), hash13(i + float3(1, 0, 1)), u.x), mix(hash13(i + float3(0, 1, 1)), hash13(i + float3(1, 1, 1)), u.x), u.y);
    return mix(a, b, u.z);
}
float fbm3(float3 p) { return 0.5 * vnoise3(p) + 0.25 * vnoise3(p * 2.03) + 0.125 * vnoise3(p * 4.11) + 0.125 * vnoise3(p * 8.3); }

fragment GOut fs_main(VOut in [[stage_in]],
                      constant FrameU& f [[buffer(1)]],
                      constant ObjectU& o [[buffer(2)]],
                      constant Material* mats [[buffer(3)]],
                      texture2d<half> wood [[texture(0)]],
                      texture2d<half> ring [[texture(1)]],
                      texture2d<half> prefiltered [[texture(2)]],
                      texture2d<half> irradiance [[texture(3)]],
                      depth2d<float> shadowMap [[texture(4)]],
                      texture2d<half> woodBurl [[texture(5)]],
                      texture2d<half> woodStraight [[texture(6)]],
                      texture2d<half> woodBook [[texture(7)]],
                      texture2d<half> chipAtlas [[texture(8)]],
                      texture2d<half> cardAtlas [[texture(9)]],
                      texture2d<half> reelStrip [[texture(10)]],
                      texture2d<half> screenStrip [[texture(11)]],
                      texture2d<half> screenOverlay [[texture(12)]],
                      texture2d<half> wheelPrint [[texture(13)]],
                      instance_acceleration_structure wheelScene [[buffer(6), function_constant(TRACED)]],
                      sampler linearRepeat [[sampler(0)]],
                      sampler linearClamp [[sampler(1)]],
                      sampler shadowCmp [[sampler(2)]]) {
    Material m = mats[o.info.x];
    int texMode = int(m.props.w);
    if (ALL_PARTS && texMode == 10) {
        // Slot reel seen through the machine's glass. Only what the window shows is drawn: the ray from the
        // eye through this point must cross the glass plane (x = slot0.x, facing -x) inside the window.
        float3 e = f.cameraPos.xyz;
        float3 d = in.wpos - e;
        float3 h = e + d * ((f.slot0.x - e.x) / d.x);
        float2 q = float2(h.z - f.slot0.z, h.y - f.slot0.y);          // across, up on the glass
        if (abs(q.x) > f.slot0.w || abs(q.y) > f.slot1.x) discard_fragment();
        // printed strip, smeared along the direction of travel by the shutter (1/60 s)
        int ri = clamp(o.info.w, 0, 4);
        float speed = ri < 4 ? f.slot2[ri] : f.slot3.x;
        float blur = speed * (1.0 / 60.0) / (2.0 * PI);
        float2 base = float2((float(ri) + clamp(in.uv.x, 0.01, 0.99)) / f.slot1.w, in.uv.y);
        float2 gx = dfdx(base), gy = dfdy(base);
        float3 strip = 0.0;
        for (int k = 0; k < 8; k++) {
            float2 uv = float2(base.x, fract(base.y + blur * ((float(k) + 0.5) / 8.0 - 0.5)));
            strip += float3(reelStrip.sample(linearRepeat, uv, gradient2d(gx, gy + float2(0.0, blur * 0.25))).rgb);
        }
        strip /= 8.0;
        // lit by the lamps behind the top bezel: the drum darkens as it curves away, and under the bezel
        float3 N = normalize(in.wnorm);
        float facing = saturate(-N.x);
        float lamp = (0.18 + 0.82 * pow(facing, 1.8)) * f.slot1.y;
        lamp *= mix(0.50, 1.0, smoothstep(f.slot1.x + 0.002, f.slot1.x - 0.030, q.y));
        lamp *= mix(0.72, 1.0, smoothstep(-f.slot1.x, -f.slot1.x + 0.022, q.y));
        float3 col = strip * lamp * float3(1.0, 0.92, 0.78);
        // while a win is paid the lamps behind the reels flicker, as they do on the real thing
        col *= 1.0 + 0.30 * f.slot1.z;
        // payline: a hairline printed on the inside of the glass
        col = mix(col, float3(0.34, 0.012, 0.010), 0.85 * (1.0 - smoothstep(0.00045, 0.00095, abs(q.y))));
        // the glass itself: a faint reflection of the room, stronger at grazing angles
        float3 V = normalize(e - h);
        float c = saturate(-V.x);
        float Fg = 0.04 + 0.96 * pow(1.0 - c, 5.0);
        float3 Rg = reflect(-V, float3(-1.0, 0.0, 0.0));
        col = col * (1.0 - Fg) + sampleEnv(prefiltered, linearClamp, Rg, 1.5) * Fg * f.params.x;
        GOut out;
        out.color = half4(half3(min(col, 6e4)), 1.0);
        out.aux = float2(in.viewZ, 1.0);
        if (ALL_PARTS) out.mask = uint(o.info.y);
        return out;
    }
    if (texMode == 12) {
        // Video slot / video poker screen behind glass. Reels scroll from the symbol strip; the CG overlay
        // (frame, meters, lines, cards) is composited over them; then the LCD's own look and the glass.
        float2 uv = in.uv;
        float3 col = 0.0;
        float4 R = f.scr0;
        float2 lr = (uv - R.xy) / R.zw;
        if (f.scr5.y > 0.5 && all(lr >= 0.0) && all(lr <= 1.0)) {
            int r = min(int(lr.x * 5.0), 4);
            float fx = lr.x * 5.0 - float(r);
            float pos = r < 4 ? f.scr1[r] : f.scr4.x;
            float spd = r < 4 ? f.scr2[r] : f.scr4.y;
            float len = r < 4 ? f.scr3[r] : f.scr4.z;
            float rows = f.scr4.w;
            float s0 = pos + lr.y * 3.0;
            float2 gx = dfdx(float2(fx / 5.0, s0 / rows)), gy = dfdy(float2(fx / 5.0, s0 / rows));
            float blur = spd / 60.0;
            for (int k = 0; k < 8; k++) {
                float sr = fmod(s0 + blur * ((float(k) + 0.5) / 8.0 - 0.5) + len * 4.0, len);
                float2 t = float2((float(r) + clamp(fx, 0.004, 0.996)) / 5.0, sr / rows);
                col += float3(screenStrip.sample(linearClamp, t, gradient2d(gx, gy)).rgb);
            }
            col /= 8.0;
            int row = min(int(lr.y * 3.0), 2);
            uint mask = uint(f.scr5.x + 0.5);
            if (mask != 0u) {
                bool lit = (mask >> uint(r * 3 + row)) & 1u;
                float pulse = 0.5 + 0.5 * sin(f.cameraPos.w * 7.0);
                col *= lit ? (1.05 + 0.35 * pulse) : 0.42;
            }
            // a soft shadow under the top and over the bottom edge of the reel window
            col *= mix(0.55, 1.0, smoothstep(0.0, 0.07, lr.y)) * mix(0.55, 1.0, smoothstep(1.0, 0.93, lr.y));
        }
        float4 ov = float4(screenOverlay.sample(linearClamp, uv));
        col = col * (1.0 - ov.a) + ov.rgb;
        // the film curve greys saturated light; a real panel's primaries stay pure
        col = max(mix(float3(dot(col, float3(0.2126, 0.7152, 0.0722))), col, 1.10), 0.0);
        // the panel: emissive, slightly cooler and dimmer towards the corners, a fine pixel grid up close
        float2 cv = uv - 0.5;
        col *= f.scr5.w * (1.0 - 0.22 * dot(cv, cv) * 2.0);
        float2 px = fract(uv * float2(1920.0, 1080.0));
        col *= 0.93 + 0.07 * smoothstep(0.0, 0.25, min(px.x, px.y));
        // glass: Fresnel reflection of the room, broken by fingerprints and dust
        float3 e = f.cameraPos.xyz;
        float3 V = normalize(e - in.wpos);
        float3 N = normalize(in.wnorm);
        float c = saturate(dot(V, N));
        float smear = fbm3(in.wpos * 31.0);
        float Fg = (0.04 + 0.96 * pow(1.0 - c, 5.0)) * (0.8 + 0.6 * smear);
        float3 Rg = reflect(-V, N);
        col = col * (1.0 - Fg) + sampleEnv(prefiltered, linearClamp, Rg, 1.0 + 3.0 * smear) * Fg * f.params.x;
        col += 0.006 * smoothstep(0.55, 0.8, smear) * f.params.x;
        GOut out;
        out.color = half4(half3(min(col, 6e4)), 1.0);
        out.aux = float2(in.viewZ, 1.0);
        if (ALL_PARTS) out.mask = uint(o.info.y);
        return out;
    }
    float3 albedo = m.base.rgb;
    float rough = m.base.a;
    float metal = m.props.x;
    float coat = m.props.y;
    float coatRough = m.props.z;
    float ao = 1.0;
    float gloss = 0.5;
    float3 lp = in.lpos;
    float lr = length(lp.xz);
    float lang = atan2(lp.z, lp.x);   // rotor/stator local angle
    float3 nOff = 0.0;                // world-space normal perturbation (surface relief)

    bool photo = m.extra.w > 0.5;
    if (texMode == 1) {            // wood, planar on local xz
        if (photo) {
            // flat parts: project from above; steep walls: wrap around the wheel instead, so the grain isn't smeared
            float steep = smoothstep(0.55, 0.30, abs(normalize(in.wnorm).y));
            float g0 = 0, g1 = 0;
            float3 top = woodAt(woodBurl, linearRepeat, lp.xz * PHOTO_BURL_SCALE + 0.5, g0);
            float3 wall = woodAt(woodBurl, linearRepeat, float2(lang * lr, lp.y) * PHOTO_BURL_SCALE + float2(0.31, 0.17), g1);
            albedo *= burlTone(mix(top, wall, steep)) * PHOTO_GAIN;
            gloss = mix(g0, g1, steep);
        }
        else albedo *= woodAt(wood, linearRepeat, lp.xz * m.extra.x + 0.5, gloss);
    } else if (texMode == 2) {     // wood, cylindrical wall
        if (photo) {
            float2 uv = float2(lang / (2.0 * PI) * 4.0, lp.y * 3.0);
            albedo *= woodAt(woodStraight, linearRepeat, uv, gloss) * PHOTO_GAIN;
        } else {
            float2 uv = float2(lang / (2.0 * PI) * 3.0, lp.y * m.extra.x);
            albedo *= woodAt(wood, linearRepeat, uv, gloss);
        }
    } else if (texMode == 3) {     // number ring
        albedo *= float3(ring.sample(linearClamp, float2(fract(in.uv.x), in.uv.y)).rgb);
        // thin gold edges at the ring boundaries
    } else if (texMode == 4) {     // pocket floor: colour band + AO towards the frets and walls
        albedo *= float3(ring.sample(linearClamp, float2(fract(lang / (2.0 * PI) + 1.0), 0.88)).rgb);
    } else if (texMode == 5) {     // rotor: eight leaves of figured walnut (k_veneer), parted by ebony stringing
        half4 w = woodBook.sample(linearClamp, lp.xz * (0.5 / 0.205) + 0.5, bias(-0.5));
        albedo *= float3(w.rgb);
        gloss = 0.75;
    } else if (texMode == 8) {     // clay chip: face from the atlas, edge inserts through the rim, moulded relief
        const float R = 0.0195, Hc = 0.0033;
        float tile = float(o.info.w);
        float3 cpos = o.model[3].xyz;
        float chipRand = hash13(floor(cpos * 4000.0));
        float2 fuv;
        bool face = abs(in.lnorm.y) > 0.7;
        float rr = length(lp.xz) / R;
        if (face) {
            fuv = lp.xz / (2.0 * R) + 0.5;
            // clay grain and the inlay sitting a touch lower than the moulded ring
            float g = vnoise3(float3(lp.xz * 9000.0, chipRand * 50.0)) - 0.5;
            float g2 = vnoise3(float3(lp.xz * 2600.0, chipRand * 13.0)) - 0.5;
            nOff += float3(g + g2, 0.0, g2 - g) * (rr > 0.63 ? 0.10 : 0.03);
            rough = rr < 0.62 ? 0.40 + 0.08 * g2 : 0.60 + 0.10 * g;
            ao *= mix(1.0, 0.82, smoothstep(0.66, 0.62, rr) * smoothstep(0.58, 0.62, rr));   // grime in the recess edge
        } else {
            float ang = atan2(lp.z, lp.x);
            fuv = 0.5 + 0.495 * float2(cos(ang), sin(ang));
            // the rim: fine vertical ridges from the mould, scuffed
            float3 radial = normalize(float3(in.wpos.x - cpos.x, 0.0, in.wpos.z - cpos.z));
            float3 tang = float3(-radial.z, 0.0, radial.x);
            float ridge = sin(ang * 180.0) * 0.5 + (vnoise3(float3(ang * 60.0, lp.y * 3000.0, chipRand * 9.0)) - 0.5);
            nOff += tang * ridge * 0.12;
            rough = 0.66 + 0.08 * ridge;
            // a thin dark seam where chips touch in a stack
            ao *= mix(0.55, 1.0, smoothstep(0.0, 0.00035, lp.y)) * mix(0.55, 1.0, smoothstep(0.0, 0.00035, Hc - lp.y));
        }
        fuv = clamp(fuv, 0.004, 0.996);
        albedo *= float3(chipAtlas.sample(linearClamp, float2((tile + fuv.x) / 8.0, fuv.y)).rgb);
        albedo *= 0.95 + 0.10 * chipRand;                                  // no two chips quite the same
        if (o.info.w >= 6) { rough = 0.45; }                               // the puck is smoother plastic
    } else if (texMode == 9) {     // playing card: face (+y) or back from the 8 x 7 atlas, rounded corners cut out
        float tile = in.lnorm.y > 0.0 ? float(o.info.w) : 52.0;
        float2 cuv = clamp(float2(lp.x / 0.063 + 0.5, lp.z / 0.088 + 0.5), 0.002, 0.998);
        float2 auv = (float2(fmod(tile, 8.0), floor(tile / 8.0)) + cuv) / float2(8.0, 7.0);
        half4 cs = cardAtlas.sample(linearClamp, auv);
        albedo *= abs(in.lnorm.y) > 0.5 ? float3(cs.rgb) / max(float(cs.a), 0.001) : float3(0.62, 0.59, 0.53);
        // the cut edge rolls over and picks up wear: a hairline that parts one white card from the next
        float2 ec = abs(lp.xz) - float2(0.031 - 0.0051, 0.0435 - 0.0051);
        float ed = 0.0051 - (length(max(ec, 0.0)) + min(max(ec.x, ec.y), 0.0));
        albedo *= mix(0.60, 1.0, smoothstep(0.0, 0.00045, ed));
    } else if (texMode == 13) {    // printed wheel face (Big Six): albedo from the print, lacquered
        albedo *= float3(wheelPrint.sample(linearRepeat, in.uv).rgb);
    } else if (texMode == 11) {    // die: pips by face, 1 +y, 6 -y, 2 +x, 5 -x, 3 +z, 4 -z (CrapsScene DiceThrow)
        const float A = 0.0095;
        float3 an = abs(lp);
        float2 uv; int face;
        if (an.y >= an.x && an.y >= an.z) { face = lp.y > 0.0 ? 1 : 6; uv = lp.xz; }
        else if (an.x >= an.z) { face = lp.x > 0.0 ? 2 : 5; uv = lp.zy; }
        else { face = lp.z > 0.0 ? 3 : 4; uv = lp.xy; }
        uv /= A;
        float d = 10.0;
        const float o = 0.52;
        if (face == 1 || face == 3 || face == 5) d = min(d, length(uv));
        if (face >= 2) { d = min(d, length(uv - float2(o, o))); d = min(d, length(uv + float2(o, o))); }
        if (face >= 4) { d = min(d, length(uv - float2(o, -o))); d = min(d, length(uv + float2(o, -o))); }
        if (face == 6) { d = min(d, length(uv - float2(o, 0.0))); d = min(d, length(uv + float2(o, 0.0))); }
        float pr = face == 1 ? 0.24 : 0.17;
        float pip = 1.0 - smoothstep(pr - 0.02, pr + 0.01, d);
        albedo = mix(albedo, float3(0.86, 0.84, 0.80), pip);
        ao *= mix(1.0, 0.55, (1.0 - smoothstep(pr, pr + 0.05, d)) * (1.0 - pip));     // drilled rim
    }
    ao *= in.ao * in.ao;                                     // traced per vertex; squared for the light it also blocks
    if (texMode == 1 || texMode == 2 || texMode == 5) {
        coatRough = mix(coatRough * 1.4, coatRough, gloss);   // subtle lacquer wear
    }

    // nothing in a real room is optically clean: handling smudges, wax, uneven lacquer, worn metal
    {
        float smudge = fbm3(in.wpos * 23.0);
        float fine = vnoise3(in.wpos * 700.0);
        if (coat > 0.0) {
            coatRough = max(coatRough, 0.035) * (0.75 + 1.2 * smudge) + 0.02 * fine;
            nOff += (float3(vnoise3(in.wpos * 55.0), 0.0, vnoise3(in.wpos * 55.0 + 17.0)) - 0.5) * 0.012;   // orange peel
        }
        if (metal > 0.5) rough = clamp(rough * (0.8 + 0.6 * smudge) + 0.03 * fine, 0.05, 0.9);
        else if (texMode != 8) rough = clamp(rough * (0.9 + 0.25 * smudge), 0.02, 1.0);
    }
    bool traced = TRACED && f.rotor.y > 0.5 && o.info.z < 2;           // the wheel and the ball, at the wheel's cameras
    // nothing traced (a chip without it, or one that cannot afford it at this size): without the room in the way,
    // the lamp would lie on the lacquer as a wide haze
    float calm = !TRACED && o.info.z < 2 ? 0.15 : 1.0;
    if (traced && coat > 0.0) { coatRough = 0.03 + 0.25 * max(coatRough - 0.05, 0.0); nOff *= 0.35; }
    float3 N = normalize(normalize(in.wnorm) + nOff);
    float3 V = normalize(f.cameraPos.xyz - in.wpos);
    if (dot(N, V) < 0.0) N = normalize(N + V * (-dot(N, V) + 0.01));
    float NoV = clamp(dot(N, V), 1e-4, 1.0);
    {
        float3 dx = dfdx(N), dy = dfdy(N);
        float kVar = min(0.5 * (dot(dx, dx) + dot(dy, dy)), 0.20);
        float al = rough * rough;
        rough = sqrt(sqrt(saturate(al * al + kVar)));
        float ac = coatRough * coatRough;
        coatRough = sqrt(sqrt(saturate(ac * ac + kVar)));
    }

    // ball contact occlusion (analytic sphere occlusion)
    if (f.params.z > 0.5 && o.info.z == 0) {
        float3 di = f.ballPos.xyz - in.wpos;
        float l = length(di);
        float nl = dot(N, di / l);
        float r = f.ballPos.w;
        ao *= 1.0 - clamp(nl, 0.0, 1.0) * (r * r) / (l * l) * 0.95;
    }

    float a = max(rough * rough, 0.002);
    float3 f0 = mix(float3(0.04) * m.extra.z, albedo, metal);
    float3 diffColor = albedo * (1.0 - metal);
    float3 color = 0.0;

    // ---- key light (spot, sphere-light specular, shadowed)
    {
        float3 Lv = f.keyPos.xyz - in.wpos;
        float d = length(Lv);
        float3 L = Lv / d;
        float spot = smoothstep(f.keyDir.w, f.keyColor.w, dot(-L, f.keyDir.xyz));
        float NoL = saturate(dot(N, L));
        float sh = shadowPCF(shadowMap, shadowCmp, in.wpos, N, f);
        float3 radiance = f.keyColor.rgb * spot * sh / (d * d);
        float3 H = normalize(L + V);
        float NoH = saturate(dot(N, H)), VoH = saturate(dot(V, H));
        float aL = saturate(a + f.keyPos.w / (2.0 * d));
        float norm = (a / aL) * (a / aL);
        float3 spec = D_GGX(NoH, aL) * norm * V_SmithJointApprox(NoV, NoL, a) * F_Schlick(f0, VoH) * calm;
        bool satin = metal > 0.5 && m.base.a > 0.2;
        if (traced && !satin) spec = 0.0;                              // the lamp is in the traced reflection already
        if (traced && satin) spec += f0 * (m.base.a - 0.2) * 3.0 / PI;         // brushed metal scatters: never a perfect mirror
        float3 base = (diffColor / PI + spec) * NoL;
        if (coat > 0.0 && !traced) {
            float ac = max(coatRough * coatRough, 0.002);
            float acL = saturate(ac + f.keyPos.w / (2.0 * d));
            float Fc = 0.04 + 0.96 * pow(1.0 - VoH, 5.0);
            float cs = D_GGX(NoH, acL) * (ac / acL) * (ac / acL) * V_SmithJointApprox(NoV, NoL, ac) * Fc * coat * calm;
            base = base * (1.0 - Fc * coat) + cs * NoL;
        }
        color += base * radiance;
    }
    // ---- fill lights (unshadowed points)
    for (int i = 0; i < 2; i++) {
        float4 lpos = i == 0 ? f.fill0Pos : f.fill1Pos;
        float3 lcol = (i == 0 ? f.fill0Color : f.fill1Color).rgb;
        float3 Lv = lpos.xyz - in.wpos;
        float d = length(Lv);
        float3 L = Lv / d;
        float NoL = saturate(dot(N, L));
        float3 H = normalize(L + V);
        float NoH = saturate(dot(N, H)), VoH = saturate(dot(V, H));
        float aL = saturate(a + lpos.w / (2.0 * d));
        float3 spec = D_GGX(NoH, aL) * (a / aL) * (a / aL) * V_SmithJointApprox(NoV, NoL, a) * F_Schlick(f0, VoH) * calm;
        float3 base = (diffColor / PI + spec) * NoL;
        if (coat > 0.0) {
            float ac = max(coatRough * coatRough, 0.002);
            float acL = saturate(ac + lpos.w / (2.0 * d));
            float Fc = 0.04 + 0.96 * pow(1.0 - VoH, 5.0);
            base = base * (1.0 - Fc * coat) + D_GGX(NoH, acL) * (ac / acL) * (ac / acL) * V_SmithJointApprox(NoV, NoL, ac) * Fc * coat * NoL * calm;
        }
        color += base * lcol / (d * d) * ao;
    }

    // ---- image-based lighting from the Blender probe
    float levels = f.params.w;
    float3 R = reflect(-V, N);
    float3 irr = float3(irradiance.sample(linearClamp, equirectUV(N)).rgb);
    float2 ab = EnvBRDFApprox(rough, NoV);
    float3 envR = sampleEnv(prefiltered, linearClamp, R, rough * (levels - 1.0));
    WheelTex WT = { woodBurl, woodStraight, woodBook, ring, irradiance, prefiltered, shadowMap, linearRepeat, linearClamp, shadowCmp };
    float3 tr = 0.0;
    if (traced && (metal > 0.5 || coat > 0.0)) {
        // rays spread over the pixel and over the lobe, so that fine turned edges reflect as lines, not as dots
        float lobe = metal > 0.5 ? rough : coatRough;
        float3 px = dfdx(in.wpos), py = dfdy(in.wpos), rx = dfdx(R), ry = dfdy(R);
        rx *= min(1.0, 0.25 / max(length(rx), 1e-5)); ry *= min(1.0, 0.25 / max(length(ry), 1e-5));
        float3 tu = normalize(cross(R, abs(R.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0))), tv = cross(R, tu);
        float turn = hash13(float3(in.pos.xy, 7.0)) * 2.0 * PI;
        // as many as this chip affords at this size (the renderer measures it): 14 and 6 at most
        const int RAYS = min(int(metal > 0.5 ? f.look.y : f.look.z), FEW_RAYS ? (metal > 0.5 ? 5 : 2) : 14);
        for (int k = 0; k < RAYS; k++) {
            float an = turn + float(k) * 2.39996, ra = sqrt((float(k) + 0.5) / float(RAYS));
            float2 j = float2(cos(an), sin(an)) * ra;
            float3 Rk = normalize(R + (rx * j.x + ry * j.y) * 0.6 + (tu * j.y - tv * j.x) * lobe * lobe * 1.4);
            if (dot(Rk, N) < 0.02) Rk = normalize(Rk + N * (0.04 - dot(Rk, N)));
            float3 c = traceWheel(in.wpos + N * 0.0003 + (px * j.x + py * j.y) * 0.4 * min(1.0, 0.002 / max(length(px) + length(py), 1e-6)), Rk, lobe, f, mats, WT, wheelScene, metal > 0.5 ? 1.0 : 0.35);
            tr += c / (1.0 + 0.15 * max(c.r, max(c.g, c.b)));                  // keep one bright ray from speckling
        }
        tr /= float(RAYS); tr = tr / max(1.0 - 0.15 * max(tr.r, max(tr.g, tr.b)), 0.1);
        if (metal > 0.5) envR = mix(tr, irr * 1.5, saturate((m.base.a - 0.2) * 5.5));
    }
    float3 specIBL = envR * (f0 * ab.x + ab.y);
    float specAO = saturate(pow(NoV + ao, exp2(-16.0 * a - 1.0)) - 1.0 + ao);
    if (traced) specAO = 1.0;                                // the rays already know what is in the way
    float3 ibl = diffColor * irr * ao + specIBL * specAO;
    if (coat > 0.0) {
        float Fc = 0.04 + 0.96 * pow(1.0 - NoV, 5.0);
        float3 coatEnv = sampleEnv(prefiltered, linearClamp, R, max(coatRough * (levels - 1.0), 1.0));
        if (traced) coatEnv = tr;
        float3 coatIBL = coatEnv * Fc * coat * specAO;
        ibl = ibl * (1.0 - Fc * coat) + coatIBL;
    }
    color += ibl * f.params.x;

    GOut out;
    out.color = half4(half3(min(color, 6e4)), 1.0);
    out.aux = float2(in.viewZ, 1.0);
    if (ALL_PARTS) out.mask = uint(o.info.y);
    return out;
}

// ------------------------------------------------------------------ fullscreen
struct FSOut { float4 pos [[position]]; float2 uv; };

vertex FSOut vs_fullscreen(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    FSOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

struct PlateU { float4 uvTransform; float4 params; };  // xy scale, zw offset; params.x exposure of plate

struct POut { half4 color [[color(0)]]; float2 aux [[color(1)]]; };

fragment POut fs_plate(FSOut in [[stage_in]], constant PlateU& u [[buffer(0)]],
                       texture2d<half> plate [[texture(0)]], sampler s [[sampler(0)]]) {
    float2 uv = in.uv * u.uvTransform.xy + u.uvTransform.zw;
    POut o;
    o.color = half4(plate.sample(s, uv).rgb * half(u.params.x), 1.0h);
    o.aux = float2(0.0, 0.0);
    return o;
}

// ------------------------------------------------------------------ post: depth of field
struct PostU {
    float4 dof;      // x coc scale (px radius at this res * |d-s|/d), y focus distance, z max radius (half-res px), w rad scale
    float4 res;      // full w, h, half w, h
    float4 tone;     // x exposure, y bloom strength, z time, w crossfade
    float4 look;     // x vignette, y grain, z chromatic aberration, w saturation
};

inline float cocRadius(float depth, constant PostU& u) {   // signed, full-res pixels
    if (depth > 12.0) return 0.0;                              // the plate, already blurred (nothing live is this far)
    return u.dof.x * (depth - u.dof.y) / depth;
}

// half-res: rgb colour, a = view depth (1000 = pre-blurred plate)
kernel void k_dof_prep(texture2d<half> hdr [[texture(0)]], texture2d<float> aux [[texture(1)]],
                       texture2d<half, access::write> outT [[texture(2)]],
                       uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= outT.get_width() || gid.y >= outT.get_height()) return;
    uint2 p = gid * 2;
    half3 c = 0; float dsum = 0, cov = 0;
    for (uint j = 0; j < 2; j++) for (uint i = 0; i < 2; i++) {
        uint2 q = min(p + uint2(i, j), uint2(hdr.get_width() - 1, hdr.get_height() - 1));
        c += hdr.read(q).rgb;
        float2 a = aux.read(q).xy;
        dsum += a.x; cov += a.y;
    }
    float depth = cov > 0.5 ? dsum / cov : 1000.0;
    outT.write(half4(c * 0.25h, half(min(depth, 1000.0))), gid);
}

constant float GOLDEN_ANGLE = 2.39996323;

// max |CoC| (half-res px) per 16x16 tile of the half-res image
kernel void k_tilemax(texture2d<half> src [[texture(0)]], texture2d<half, access::write> tiles [[texture(1)]],
                      constant PostU& u [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= tiles.get_width() || gid.y >= tiles.get_height()) return;
    float m = 0.0;
    uint2 o = gid * 16;
    for (uint y = 0; y < 16; y += 2) for (uint x = 0; x < 16; x += 2) {
        uint2 q = min(o + uint2(x, y), uint2(src.get_width() - 1, src.get_height() - 1));
        m = max(m, abs(cocRadius(float(src.read(q).a), u)) * 0.5);
    }
    tiles.write(half4(half(m)), gid);
}

kernel void k_dof_gather(texture2d<half> src [[texture(0)]],
                         texture2d<half, access::write> outT [[texture(1)]],
                         constant PostU& u [[buffer(0)]],
                         sampler s [[sampler(0)]],
                         texture2d<half> tiles [[texture(2)]],
                         uint2 gid [[thread_position_in_grid]]) {
    float2 size = float2(outT.get_width(), outT.get_height());
    if (gid.x >= uint(size.x) || gid.y >= uint(size.y)) return;
    float2 texel = 1.0 / size;
    float2 uv = (float2(gid) + 0.5) * texel;
    half4 c0 = src.sample(s, uv);
    float centerDepth = float(c0.a);
    float centerSize = abs(cocRadius(centerDepth, u)) * 0.5;   // half-res px
    float3 color = float3(c0.rgb);
    float tot = 1.0;
    float bleed = 0.0;
    float radius = u.dof.w;
    // largest blur that can reach this pixel: dilate the tile max over neighbouring tiles
    int2 tc0 = int2(gid / 16);
    float tmax = 0.0;
    for (int ty = -2; ty <= 2; ty++) for (int tx = -2; tx <= 2; tx++) {
        int2 tq = clamp(tc0 + int2(tx, ty), int2(0), int2(tiles.get_width() - 1, tiles.get_height() - 1));
        tmax = max(tmax, float(tiles.read(uint2(tq)).r));
    }
    float maxR = min(u.dof.z, tmax + 1.0);
    if (tmax < 0.6) { outT.write(half4(c0.rgb, 0.0h), gid); return; }
    for (float ang = 0.0; radius < maxR; ang += GOLDEN_ANGLE) {
        float2 tc = uv + float2(cos(ang), sin(ang)) * texel * radius;
        half4 sc = src.sample(s, tc, level(0));
        float sd = float(src.read(min(uint2(max(tc, 0.0) * size), uint2(size) - 1)).a);      // depth is never blended across an edge
        float sSize = abs(cocRadius(sd, u)) * 0.5;
        if (sd > centerDepth) sSize = clamp(sSize, 0.0, centerSize * 2.0);
        float m = smoothstep(radius - 0.5, radius + 0.5, sSize);
        color += mix(color / tot, float3(sc.rgb), m);
        tot += 1.0;
        if (sd < centerDepth - 0.02) bleed = max(bleed, m);
        radius += u.dof.w / radius;
    }
    float blend = max(smoothstep(0.35, 1.2, centerSize), bleed);
    outT.write(half4(half3(color / tot), half(blend)), gid);
}

kernel void k_composite(texture2d<half> hdr [[texture(0)]], texture2d<half> dof [[texture(1)]],
                        texture2d<half, access::write> outT [[texture(2)]],
                        sampler s [[sampler(0)]],
                        uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= outT.get_width() || gid.y >= outT.get_height()) return;
    float2 uv = (float2(gid) + 0.5) / float2(outT.get_width(), outT.get_height());
    half3 sharp = hdr.read(gid).rgb;
    half4 blurred = dof.sample(s, uv);
    outT.write(half4(mix(sharp, blurred.rgb, blurred.a), 1.0h), gid);
}

// ------------------------------------------------------------------ post: bloom (dual filter)
kernel void k_bloom_down(texture2d<half> src [[texture(0)]], texture2d<half, access::write> dst [[texture(1)]],
                         sampler s [[sampler(0)]], constant float& firstPass [[buffer(0)]],
                         uint2 gid [[thread_position_in_grid]]) {
    float2 size = float2(dst.get_width(), dst.get_height());
    if (gid.x >= uint(size.x) || gid.y >= uint(size.y)) return;
    float2 t = 1.0 / float2(src.get_width(), src.get_height());
    float2 uv = (float2(gid) + 0.5) / size;
    half3 a = src.sample(s, uv + t * float2(-2, -2)).rgb, b = src.sample(s, uv + t * float2(0, -2)).rgb, c = src.sample(s, uv + t * float2(2, -2)).rgb;
    half3 d = src.sample(s, uv + t * float2(-2, 0)).rgb, e = src.sample(s, uv).rgb, f = src.sample(s, uv + t * float2(2, 0)).rgb;
    half3 g = src.sample(s, uv + t * float2(-2, 2)).rgb, h = src.sample(s, uv + t * float2(0, 2)).rgb, i = src.sample(s, uv + t * float2(2, 2)).rgb;
    half3 j = src.sample(s, uv + t * float2(-1, -1)).rgb, k = src.sample(s, uv + t * float2(1, -1)).rgb;
    half3 l = src.sample(s, uv + t * float2(-1, 1)).rgb, m = src.sample(s, uv + t * float2(1, 1)).rgb;
    half3 r = e * 0.125h + (a + c + g + i) * 0.03125h + (b + d + f + h) * 0.0625h + (j + k + l + m) * 0.125h;
    if (firstPass > 0.5) r = min(r, half3(200.0h));   // tame fireflies
    dst.write(half4(r, 1.0h), gid);
}

kernel void k_bloom_up(texture2d<half> low [[texture(0)]], texture2d<half> cur [[texture(1)]],
                       texture2d<half, access::write> dst [[texture(2)]], sampler s [[sampler(0)]],
                       uint2 gid [[thread_position_in_grid]]) {
    float2 size = float2(dst.get_width(), dst.get_height());
    if (gid.x >= uint(size.x) || gid.y >= uint(size.y)) return;
    float2 t = 1.0 / float2(low.get_width(), low.get_height());
    float2 uv = (float2(gid) + 0.5) / size;
    half3 r = low.sample(s, uv).rgb * 4.0h;
    r += (low.sample(s, uv + t * float2(-1, 0)).rgb + low.sample(s, uv + t * float2(1, 0)).rgb +
          low.sample(s, uv + t * float2(0, -1)).rgb + low.sample(s, uv + t * float2(0, 1)).rgb) * 2.0h;
    r += low.sample(s, uv + t * float2(-1, -1)).rgb + low.sample(s, uv + t * float2(1, -1)).rgb +
         low.sample(s, uv + t * float2(-1, 1)).rgb + low.sample(s, uv + t * float2(1, 1)).rgb;
    dst.write(half4(r / 16.0h + cur.read(gid).rgb, 1.0h), gid);
}

// ------------------------------------------------------------------ final: tone map + lens
float3 RRTAndODTFit(float3 v) {
    float3 a = v * (v + 0.0245786) - 0.000090537;
    float3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
    return a / b;
}
float3 ACESFitted(float3 c) {
    const float3x3 inM = float3x3(float3(0.59719, 0.07600, 0.02840), float3(0.35458, 0.90834, 0.13383), float3(0.04823, 0.01566, 0.83777));
    const float3x3 outM = float3x3(float3(1.60475, -0.10208, -0.00327), float3(-0.53108, 1.10813, -0.07276), float3(-0.07367, -0.00605, 1.07602));
    c = inM * c;
    c = RRTAndODTFit(c);
    return saturate(outM * c);
}
float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

fragment float4 fs_final(FSOut in [[stage_in]], constant PostU& u [[buffer(0)]],
                         texture2d<half> comp [[texture(0)]], texture2d<half> bloom [[texture(1)]],
                         texture2d<half> prev [[texture(2)]], sampler s [[sampler(0)]]) {
    float2 uv = in.uv;
    float2 dc = uv - 0.5;
    float ca = u.look.z;
    float3 c;
    c.r = float(comp.sample(s, uv - dc * ca).r);
    c.g = float(comp.sample(s, uv).g);
    c.b = float(comp.sample(s, uv + dc * ca).b);
    if (u.tone.w > 0.0) c = mix(c, float3(prev.sample(s, uv).rgb), u.tone.w);
    c += float3(bloom.sample(s, uv).rgb) * u.tone.y;
    c *= u.tone.x;
    // vignette (optical, before the curve)
    float v = 1.0 - u.look.x * dot(dc * float2(1.0, 0.8), dc * float2(1.0, 0.8)) * 2.2;
    c *= max(v, 0.0);
    float3 t = ACESFitted(c);
    float lum = dot(t, float3(0.2126, 0.7152, 0.0722));
    t = saturate(mix(float3(lum), t, u.look.w));
    // film grain (luma-weighted, animated)
    float g = hash12(in.pos.xy + fract(u.tone.z * 13.7) * 1000.0) - 0.5;
    t += g * u.look.y * (0.35 + 0.65 * sqrt(lum));
    // output is linear; the drawable is sRGB
    return float4(max(t, 0.0), 1.0);
}

// ------------------------------------------------------------------ precompute: environment
kernel void k_prefilter(texture2d<half> env [[texture(0)]],
                        texture2d<half, access::write> dst [[texture(1)]],
                        constant float& rough [[buffer(0)]],
                        sampler s [[sampler(0)]],
                        uint2 gid [[thread_position_in_grid]]) {
    uint w = dst.get_width(), h = dst.get_height();
    if (gid.x >= w || gid.y >= h) return;
    float2 uv = (float2(gid) + 0.5) / float2(w, h);
    float3 N = equirectDir(uv);
    if (rough < 0.01) { dst.write(env.sample(s, uv, level(0)), gid); return; }
    float3 up = abs(N.y) < 0.999 ? float3(0, 1, 0) : float3(1, 0, 0);
    float3 T = normalize(cross(up, N)), B = cross(N, T);
    float a = rough * rough;
    float srcTexel = 4.0 * PI / float(env.get_width() * env.get_height());
    float3 acc = 0; float wsum = 0;
    const uint COUNT = 256;
    for (uint i = 0; i < COUNT; i++) {
        float2 xi = float2(float(i) / float(COUNT), float(reverse_bits(i)) * 2.3283064365386963e-10);
        float phi = 2.0 * PI * xi.x;
        float ct = sqrt((1.0 - xi.y) / (1.0 + (a * a - 1.0) * xi.y));
        float st = sqrt(1.0 - ct * ct);
        float3 H = T * (st * cos(phi)) + B * (st * sin(phi)) + N * ct;
        float3 L = 2.0 * dot(N, H) * H - N;
        float NoL = dot(N, L);
        if (NoL > 0.0) {
            float D = D_GGX(ct, a);
            float pdf = D * 0.25 + 1e-4;
            float sa = 1.0 / (float(COUNT) * pdf);
            float lod = max(0.5 * log2(sa / srcTexel) + 1.0, 0.0);
            acc += float3(env.sample(s, equirectUV(L), level(lod)).rgb) * NoL;
            wsum += NoL;
        }
    }
    dst.write(half4(half3(acc / max(wsum, 1e-4)), 1.0h), gid);
}

kernel void k_irradiance(texture2d<half> env [[texture(0)]],
                         texture2d<half, access::write> dst [[texture(1)]],
                         sampler s [[sampler(0)]],
                         uint2 gid [[thread_position_in_grid]]) {
    uint w = dst.get_width(), h = dst.get_height();
    if (gid.x >= w || gid.y >= h) return;
    float3 N = equirectDir((float2(gid) + 0.5) / float2(w, h));
    float3 up = abs(N.y) < 0.999 ? float3(0, 1, 0) : float3(1, 0, 0);
    float3 T = normalize(cross(up, N)), B = cross(N, T);
    float3 acc = 0;
    const uint COUNT = 1024;
    for (uint i = 0; i < COUNT; i++) {
        float2 xi = float2(float(i) / float(COUNT), float(reverse_bits(i)) * 2.3283064365386963e-10);
        float phi = 2.0 * PI * xi.x;
        float ct = sqrt(1.0 - xi.y), st = sqrt(xi.y);
        float3 L = T * (st * cos(phi)) + B * (st * sin(phi)) + N * ct;
        acc += float3(env.sample(s, equirectUV(L), level(4.0)).rgb);
    }
    dst.write(half4(half3(acc / float(COUNT)), 1.0h), gid);   // cosine-weighted mean = E/pi
}

// ------------------------------------------------------------------ precompute: burl walnut
float hashI(int2 p) {
    uint h = uint(p.x) * 1597334677u ^ uint(p.y) * 3812015801u;
    h = (h ^ (h >> 16)) * 2246822519u;
    h ^= h >> 13;
    return float(h & 0xffffffu) / 16777215.0;
}
float vnoiseP(float2 p, int period) {
    int2 i = int2(floor(p));
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    int2 i00 = ((i % period) + period) % period;
    int2 i11 = (((i + 1) % period) + period) % period;
    float a = hashI(i00), b = hashI(int2(i11.x, i00.y)), c = hashI(int2(i00.x, i11.y)), d = hashI(i11);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float fbmP(float2 p, int period, int oct) {
    float s = 0, amp = 0.5;
    for (int i = 0; i < oct; i++) { s += amp * vnoiseP(p, period); p *= 2.0; period *= 2; amp *= 0.5; }
    return s;
}
float voronoiP(float2 p, int period, thread float& cellRand) {
    int2 i = int2(floor(p));
    float2 f = fract(p);
    float best = 9.0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        int2 c = i + int2(x, y);
        int2 cw = ((c % period) + period) % period;
        float2 o = float2(hashI(cw), hashI(cw + 17));
        float d = length(float2(x, y) + o - f);
        if (d < best) { best = d; cellRand = hashI(cw + 41); }
    }
    return best;
}

kernel void k_wood(texture2d<half, access::write> dst [[texture(0)]], uint2 gid [[thread_position_in_grid]]) {
    uint W = dst.get_width();
    if (gid.x >= W || gid.y >= dst.get_height()) return;
    float2 uv = (float2(gid) + 0.5) / float(W);
    // Burl walnut. Built like the real thing: soft colour variation underneath, many fine flowing grain
    // lines on top, and the lines curl into rings around clusters of small knots ("eyes").
    const int P = 6;
    float2 p = uv * float(P);
    float2 q = float2(fbmP(p, P, 4), fbmP(p + float2(3.1, 7.7) * float(P), P, 4));
    float2 r = float2(fbmP(p * 1.5 + 2.0 * q, P * 3 / 2, 4), fbmP(p * 1.5 + 2.0 * q + float2(5.3, 1.9) * float(P), P * 3 / 2, 4));

    // knots: voronoi cells; the field 'vd' bends the grain into rings around them
    float cr = 0;
    float vd = voronoiP(p * 5.0 + r * 1.2, P * 5, cr);
    float cluster = smoothstep(0.45, 0.70, fbmP(p * 1.2 + 7.0, P, 3));
    float knotted = cluster * (cr > 0.3 ? 1.0 : 0.0);

    // tightly warped, curly figure at 2-5 cm: dark heartwood with golden flames, high contrast
    float2 pc = uv * 10.0;
    float2 w1 = float2(fbmP(pc, 10, 4), fbmP(pc + 13.7, 10, 4));
    float2 w2 = float2(fbmP(pc * 1.3 + 3.8 * w1, 13, 4), fbmP(pc * 1.3 + 3.8 * w1 + 7.1, 13, 4));
    float f = fbmP(pc + 4.2 * w2, 10, 5) + knotted * vd * 0.9;
    float band = 0.5 + 0.5 * sin(f * 26.0);
    float flame = smoothstep(0.05, 0.85, band);
    float g = f * 3.0 + q.x;
    float l2 = abs(fract(g * 21.0) - 0.5) * 2.0;
    float fine = (1.0 - smoothstep(0.0, 0.16, l2)) * 0.5;

    float tone = smoothstep(0.30, 0.70, fbmP(p * 0.7 + q * 0.8, P, 4));
    float3 deep  = float3(0.060, 0.021, 0.008);
    float3 amber = float3(0.250, 0.098, 0.028);
    float3 gold  = float3(0.480, 0.220, 0.068);
    float3 darkFig = mix(deep, amber, 0.38);
    float3 col = mix(darkFig, mix(amber, gold, tone), flame);
    col = mix(col, deep * 1.3, smoothstep(0.6, 0.85, fbmP(p * 0.9 + r, P, 4)) * 0.30);
    col = mix(col, deep, fine * flame);

    // the knot itself: dark pip with a slightly lighter halo
    float eye = knotted * (1.0 - smoothstep(0.03, 0.09, vd));
    float halo = knotted * smoothstep(0.08, 0.12, vd) * (1.0 - smoothstep(0.12, 0.20, vd));
    col = mix(col, deep * 0.6, eye * 0.9);
    col = mix(col, gold, halo * 0.25);

    float pores = vnoiseP(uv * float(W) * 0.5, int(float(W) * 0.5));
    col *= 0.90 + 0.10 * pores;
    float gloss = 0.5 + 0.5 * fbmP(p * 3.0, P * 3, 3);
    dst.write(half4(half3(col), half(gloss)), gid);
}

// The rotor's cone: one unbroken sheet of the same burl as the bowl, at the same scale (another part of the log),
// closed by a fine ebony line inside the nickel band.
kernel void k_veneer(texture2d<half, access::write> dst [[texture(0)]], texture2d<half> burl [[texture(1)]],
                     sampler rep [[sampler(0)]], uint2 gid [[thread_position_in_grid]]) {
    uint W = dst.get_width();
    if (gid.x >= W || gid.y >= W) return;
    float2 q = ((float2(gid) + 0.5) / float(W) * 2.0 - 1.0) * 0.205;      // metres on the cone, seen from above
    float2 p = float2(q.x * 0.809 - q.y * 0.588, q.x * 0.588 + q.y * 0.809);
    float3 col = burlTone(float3(burl.sample(rep, p * PHOTO_BURL_SCALE + float2(0.13, 0.71), level(0.0)).rgb)) * PHOTO_GAIN * 0.46;
    float r = length(q);
    col = mix(col, float3(0.008, 0.006, 0.005), smoothstep(0.0004, 0.0, abs(r - 0.1830) - 0.0007));
    dst.write(half4(half3(col), 0.7h), gid);
}

// ------------------------------------------------------------------ decals on the felt
struct DecalU { float4 center; float4 size; float4 color; };
struct DOut { float4 pos [[position]]; float2 q; };

vertex DOut vs_decal(uint vid [[vertex_id]], constant FrameU& f [[buffer(1)]], constant DecalU& d [[buffer(4)]]) {
    float2 c = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
    float2 e = c * d.size.xy;
    if (d.center.w > 1.5) e = float2(e.x * d.color.x + e.y * d.color.y, -e.x * d.color.y + e.y * d.color.x);   // turned with the card
    float3 p = d.center.xyz + float3(e.x, 0.0, e.y);
    DOut o;
    o.pos = f.viewProj * float4(p, 1.0);
    o.q = c;
    return o;
}

struct DecalOut { half4 color [[color(0)]]; };

fragment DecalOut fs_decal(DOut in [[stage_in]], constant DecalU& d [[buffer(4)]]) {
    DecalOut o;
    if (d.center.w < 0.5) {
        // contact shadow: dense under the chip, fading out (multiplied over the plate)
        float r = length(in.q);
        float s = d.size.z * (1.0 - smoothstep(0.25, 1.0, r));
        o.color = half4(half3(1.0 - s), 1.0);
    } else if (d.center.w > 1.5) {
        // soft rectangular shadow under a card lying on the felt (multiplied)
        float2 e = (1.0 - abs(in.q)) * d.size.xy;
        float2 k = max(d.size.w * 1.4 - e, 0.0);
        float edge = d.size.w * 1.4 - length(k);                    // rounded at the corners
        float s = d.size.z * smoothstep(0.0, d.size.w, edge);
        o.color = half4(half3(1.0 - s), 1.0);
    } else {
        // soft rectangle glow over a layout cell (added)
        float2 e = 1.0 - abs(in.q);
        float edge = min(e.x * d.size.x, e.y * d.size.y);           // metres to the nearest edge
        float a = smoothstep(0.0, d.size.w, edge);
        float rim = 1.0 - smoothstep(0.0, d.size.w * 0.6, edge);    // brighter right at the border
        o.color = half4(half3(d.color.rgb * d.size.z * (0.35 * a + 0.9 * rim * step(0.0, edge))), 1.0);
    }
    return o;
}
