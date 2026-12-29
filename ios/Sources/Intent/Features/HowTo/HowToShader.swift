/// The how-to page's Metal code: the room, the lifter and the gear.
///
/// The text between the PICTURE marks also runs in a browser on Windows
/// (docs/training-tutorials/source/app/preview.py), so it only uses what Metal and WebGL
/// share. Sizes are metres. Room space has the lifter's middle at the origin and the camera
/// of the video straight ahead (+z); model space is how the exercise was built.
let howToShaderSource = """
#include <metal_stdlib>
using namespace metal;

#define TEX2D texture2d<float>
#define SHADOW depth2d<float>
#define SAMPLE(t, uv) t.sample(smooth, uv, level(0.0))
#define SAMPLE_LOD(t, uv, l) t.sample(smooth, uv, level(l))
#define LIT(t, uv, z) t.sample_compare(lit, uv, z)
constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
constexpr sampler lit(filter::linear, address::clamp_to_edge, compare_func::less_equal);

struct Frame {
    float4x4 toScreen;      // model space to clip space
    float4x4 toShadow;      // model space to the key light's picture (xy 0...1, z depth)
    float4 eye;             // model space; w: 1 when there is a lifter
    float4 lightTurn;       // cos, sin of the lights' turn; z: strength of the ground shadows; w: half size of the ground picture
    float4 frame;           // width, picture height, y of the lifter's middle (points), seconds
    float4 view;            // yaw, pitch, distance, ray strength
    float4 place;           // camera's target height, model middle x and z, turn between model and room
    float4 pixels;          // pixels per point, height of the sun's middle
};

// PICTURE BEGIN
#define ROOM 6.5
#define SUN_X -0.22
#define SUN_Z 6.1
#define SUN_SIZE 2.62

float h1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float n1(float x) {
    float i = floor(x), f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(h1(i), h1(i + 1.0), f);
}

/// Light from a soft round glow, 0 at the rim.
float glow(float2 p) { float d = clamp(1.0 - length(p), 0.0, 1.0); return d * d * (3.0 - 2.0 * d); }

/// Evens out the steps of long dark gradients.
float grain(float2 frag) { return fract(52.9829189 * fract(dot(frag, float2(0.06711056, 0.00583715)))); }
float dither(float2 frag) { return (grain(frag) - 0.5) / 255.0; }

/// Points spread over a disc. `spin` differs from pixel to pixel, so few points still give a soft edge.
float2 disc(float i, float n, float spin) {
    float a = i * 2.39996323 + spin, r = sqrt((i + 0.5) / n);
    return float2(cos(a), sin(a)) * r;
}

/// How much of the key light reaches a point, with a soft edge `size` wide (shadow picture units).
float keyLight(SHADOW shadow, float3 at, float size, float spin) {
    float sum = 0.0;
    for (int i = 0; i < 12; i++) sum += LIT(shadow, at.xy + disc(float(i), 12.0, spin) * size, at.z);
    return sum / 12.0;
}

/// How dark the floor is right under and next to the body and the gear. `ground` holds how
/// high above the floor the lowest thing is.
float underneath(TEX2D ground, float2 at, float halfSize, float spin) {
    float sum = 0.0;
    for (int i = 0; i < 16; i++) {
        float2 o = disc(float(i), 16.0, spin) * 0.17;
        float h = SAMPLE(ground, (at + o) / (2.0 * halfSize) + 0.5).x;
        sum += exp(-h * 7.0);
    }
    return sum / 16.0;
}

/// The room at one pixel. `frag` counts down from the top left, in points.
float3 room(float2 frag, float4 frame, float4 view, float4 place, float4 lightTurn, float lifter, float sunY, float scale, float4x4 toShadow,
            TEX2D sun, SHADOW shadow, TEX2D ground) {
    float cy = cos(view.x), sy = sin(view.x), cp = cos(view.y), sp = sin(view.y);
    float3 back = float3(sy * cp, sp, cy * cp);
    float3 eye = float3(0.0, place.x, 0.0) + back * view.z;
    float3 ahead = -back, right = float3(cy, 0.0, -sy), upward = cross(right, ahead);
    float focal = frame.y * 0.5 / 0.23087;                       // a 26 degree lens
    float2 q = float2(frag.x - frame.x * 0.5, frame.z - frag.y) / focal;
    float3 dir = normalize(ahead + right * q.x + upward * q.y);

    // The round wall and the floor.
    float a = dot(dir.xz, dir.xz), b = dot(eye.xz, dir.xz), c = dot(eye.xz, eye.xz) - ROOM * ROOM;
    float wallT = (-b + sqrt(max(b * b - a * c, 0.0))) / max(a, 1e-5);
    float floorT = dir.y < -1e-5 ? -eye.y / dir.y : 1e6;
    bool onFloor = floorT < wallT;
    float3 hit = eye + dir * min(floorT, wallT);

    float high = hit.y;
    float3 wall = mix(float3(0.169, 0.173, 0.188), float3(0.102, 0.106, 0.118), smoothstep(0.1, 1.2, high));
    wall = mix(wall, float3(0.0), smoothstep(0.8, 2.5, high));
    float away = length(hit.xz - float2(0.0, 2.2)) / (ROOM + 2.2);
    float3 floorColor = mix(float3(0.375, 0.38, 0.42), float3(0.169, 0.173, 0.188), smoothstep(0.1, 0.98, away));
    float edge = clamp(0.5 + (wallT - floorT) * 0.6, 0.0, 1.0);  // no hard line at the horizon
    float3 col = mix(wall, floorColor, edge);

    // The sun stands on the horizon, far behind the lifter.
    float sunT = (-SUN_Z - eye.z) / dir.z;
    if (sunT > 0.0) {
        float3 s = eye + dir * sunT;
        float2 p = float2(s.x - SUN_X, s.y - sunY);
        if (!onFloor) {
            col += float3(0.90, 0.94, 1.0) * glow(p / float2(3.2, 2.7)) * 0.15;
            float2 uv = float2(p.x, -p.y) / SUN_SIZE + 0.5;
            if (uv.x > 0.0 && uv.x < 1.0 && uv.y > 0.0 && uv.y < 1.0) {
                float4 t = SAMPLE_LOD(sun, uv, 0.6);             // premultiplied
                float k = 0.8 * smoothstep(0.0, 0.10, high);
                col = col * (1.0 - t.a * k) + t.rgb * k;
            }
        }
    }

    // Beams fan out from where the sun is on screen. They are light on the wall and the floor,
    // and the lifter is drawn on top of this picture, so they can never cross them.
    float3 toSun = float3(SUN_X, sunY, -SUN_Z) - eye;
    float depth = dot(toSun, ahead);
    if (depth > 0.5) {
        float2 at = float2(dot(toSun, right), dot(toSun, upward)) / depth * focal;
        float2 v = float2(frag.x - frame.x * 0.5 - at.x, frag.y - frame.z + at.y) / min(frame.x, frame.y * 1.1);
        float r = length(v), ang = atan2(v.x, v.y);
        float beam = 0.62 * n1(ang * 6.5 + frame.w * 0.09 + 20.0) + 0.38 * n1(ang * 15.0 - frame.w * 0.13 + 60.0);
        beam = smoothstep(0.40, 0.86, beam);
        float fall = exp(-r * 2.1) * smoothstep(0.10, 0.24, r);
        float side = (0.35 + 0.65 * exp(-ang * ang * 0.55)) * (1.0 - smoothstep(2.5, 3.14, abs(ang)));
        float off = max(0.0, abs(at.x) / (frame.x * 0.5) - 0.9);
        col += float3(0.90, 0.94, 1.0) * (beam * 0.62 + 0.10) * fall * side * view.w * exp(-off * 1.1);
    }

    if (onFloor) {
        col += float3(0.90, 0.94, 1.0) * glow((hit.xz - float2(SUN_X * 0.8, -4.2)) / float2(2.3, 2.4)) * 0.13;
        if (lifter > 0.0) {
            // The shadows of the lifter and the gear.
            float ct = cos(place.w), st = sin(place.w);
            float2 m = float2(ct * hit.x + st * hit.z, -st * hit.x + ct * hit.z) + place.yz;
            float inside = 1.0 - smoothstep(0.75, 1.0, length(m - place.yz) / lightTurn.w);
            if (inside > 0.0) {
                float spin = grain(frag * scale) * 6.2831853;
                float4 at = toShadow * float4(m.x, 0.0, m.y, 1.0);
                float dark = 1.0 - keyLight(shadow, float3(at.xy, at.z - 0.004), 0.016, spin);
                float under = underneath(ground, m - place.yz, lightTurn.w, spin);
                col *= 1.0 - inside * lifter * (1.0 - (1.0 - 0.34 * dark) * (1.0 - 0.80 * under));
            }
        } else {
            col *= 1.0 - 0.62 * exp(-dot(hit.xz * float2(1.0, 1.7), hit.xz * float2(1.0, 1.7)) * 5.5);
        }
    }
    return col + dither(frag * scale);
}

// ---- The lifter and the gear, lit like the videos (three.js: RoomEnvironment and four lamps) ----

float3 linearColor(float3 c) { return mix(c / 12.92, pow((c + 0.055) / 1.055, float3(2.4)), step(float3(0.04045), c)); }
float3 screenColor(float3 c) { return mix(c * 12.92, 1.055 * pow(max(c, float3(0.0)), float3(1.0 / 2.4)) - 0.055, step(float3(0.0031308), c)); }

/// Khronos' neutral tone mapping.
float3 toneMap(float3 c) {
    float start = 0.8 - 0.04, low = min(c.r, min(c.g, c.b));
    float offset = low < 0.08 ? low - 6.25 * low * low : 0.04;
    c -= offset;
    float peak = max(c.r, max(c.g, c.b));
    if (peak < start) return c;
    float d = 1.0 - start, now = 1.0 - d * d / (peak + d - start);
    c *= now / peak;
    float g = 1.0 - 1.0 / (0.15 * (peak - now) + 1.0);
    return mix(c, float3(now), g);
}

/// Skin with the worked muscles in red, dark shorts and short hair. `paint`: main and helping
/// muscles, fibre direction, distance to the muscle's edge. `dress`: shorts and hair.
float3 skinColor(float4 paint, float2 dress) {
    float work = smoothstep(-0.35, 0.30, paint.x), help = smoothstep(-0.35, 0.30, paint.y) * (1.0 - work);
    float line = 0.5 + 0.5 * sin(paint.z * 30.0), inner = smoothstep(0.05, 0.45, paint.w);
    float cloth = smoothstep(-0.0012, 0.0012, dress.x), hair = smoothstep(-0.012, 0.016, dress.y) * 0.93;
    float3 c = linearColor(float3(0.498, 0.510, 0.533));
    c = mix(c, linearColor(float3(0.149, 0.153, 0.169)), hair);
    c = mix(c, linearColor(float3(0.110, 0.114, 0.129)), cloth);
    float hem = 1.0 - smoothstep(0.0, 0.0025, abs(dress.x - 0.006));
    c *= 1.0 - 0.35 * hem * cloth;
    c = mix(c, linearColor(float3(0.659, 0.337, 0.294)), help * mix(0.62, 0.34, cloth));
    c = mix(c, linearColor(float3(0.898, 0.157, 0.110)), work * mix(0.94, 0.72, cloth));
    return c * (1.0 - 0.30 * max(work, help) * line * inner);
}

float3 lamp(float3 n, float3 v, float3 l, float3 light, float3 diffuse, float3 f0, float rough) {
    float nl = clamp(dot(n, l), 0.0, 1.0);
    if (nl <= 0.0) return float3(0.0);
    float3 h = normalize(l + v);
    float nv = clamp(dot(n, v), 0.0, 1.0), nh = clamp(dot(n, h), 0.0, 1.0), vh = clamp(dot(v, h), 0.0, 1.0);
    float a = rough * rough, a2 = a * a;
    float d = nh * nh * (a2 - 1.0) + 1.0;
    float vis = 0.5 / max(nl * sqrt(a2 + (1.0 - a2) * nv * nv) + nv * sqrt(a2 + (1.0 - a2) * nl * nl), 1e-6);
    float3 f = f0 + (1.0 - f0) * exp2((-5.55473 * vh - 6.98316) * vh);
    return light * nl * (diffuse * 0.31830989 + f * (vis * a2 / (3.14159265 * d * d)));
}

/// The surroundings, blurred for a surface this rough. The picture holds 6 of them on top of
/// each other, each 64 by 32: the smoothest first, the light on a matte surface last.
float3 around(TEX2D env, float3 d, float level) {
    float2 uv = float2(atan2(d.z, d.x) * 0.15915494 + 0.5, acos(clamp(d.y, -1.0, 1.0)) * 0.31830989);
    uv.x = (0.5 + uv.x * 64.0) / 66.0;
    uv.y = clamp(uv.y * 32.0, 0.5, 31.5) / 32.0;
    float i = floor(min(level, 4.0));
    float3 a = SAMPLE(env, float2(uv.x, (uv.y + i) / 6.0)).rgb;
    return mix(a, SAMPLE(env, float2(uv.x, (uv.y + i + 1.0) / 6.0)).rgb, level - i);
}

float3 shade(float3 at, float3 normal, float3 color, float metal, float rough, float3 eye, float2 turn,
             float4x4 toShadow, SHADOW shadow, TEX2D env, float2 frag) {
    float3 v = normalize(eye - at), n = normalize(normal);
    float3 diffuse = color * (1.0 - metal), f0 = mix(float3(0.04), color, metal);
    // The lamps turn along with the camera, so the lifter is lit well from every side.
    #define LAMP(lx, ly, lz) normalize(float3(turn.x * (lx) + turn.y * (lz), ly, -turn.y * (lx) + turn.x * (lz)))
    float3 key = LAMP(2.4, 4.0, 2.6);
    float4 s = toShadow * float4(at + n * 0.012, 1.0);
    float seen = keyLight(shadow, float3(s.xy, s.z - 0.0012), 0.0040, grain(frag) * 6.2831853);
    float3 c = lamp(n, v, key, float3(2.5) * seen, diffuse, f0, rough);
    c += lamp(n, v, LAMP(-3.0, 2.6, -3.2), float3(0.737, 0.815, 1.0) * 3.2, diffuse, f0, rough);
    c += lamp(n, v, LAMP(3.2, 1.6, -3.0), float3(1.3), diffuse, f0, rough);
    c += lamp(n, v, LAMP(-2.0, 1.5, 4.0), float3(0.45), diffuse, f0, rough);
    // The surroundings.
    float nv = clamp(dot(n, v), 0.0, 1.0);
    float4 r = rough * float4(-1.0, -0.0275, -0.572, 0.022) + float4(1.0, 0.0425, 1.04, -0.04);
    float a004 = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y;
    float2 fab = float2(-1.04, 1.04) * a004 + r.zw;
    float3 bounce = normalize(mix(reflect(-v, n), n, rough * rough * rough * rough));
    c += 0.42 * (around(env, bounce, clamp((rough - 0.2) / 0.2, 0.0, 4.0) * 0.999) * (f0 * fab.x + fab.y)
        + around(env, n, 5.0) * diffuse * (1.0 - (f0 * fab.x + fab.y)));
    return screenColor(toneMap(c));
}
// PICTURE END

struct RoomOut { float4 pos [[position]]; };

vertex RoomOut room_vertex(uint vid [[vertex_id]]) {
    const float2 corners[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
    RoomOut o;
    o.pos = float4(corners[vid], 1.0, 1.0);
    return o;
}

fragment float4 room_fragment(RoomOut in [[stage_in]], constant Frame& u [[buffer(0)]], TEX2D sun [[texture(0)]],
                              SHADOW shadow [[texture(1)]], TEX2D ground [[texture(2)]]) {
    return float4(room(in.pos.xy / u.pixels.x, u.frame, u.view, u.place, u.lightTurn, u.eye.w, u.pixels.y, u.pixels.x, u.toShadow, sun, shadow, ground), 1.0);
}

/// Position and direction of a point of the skin or the gear.
struct Point { packed_float3 at; packed_float3 normal; };
struct Paint { packed_float4 paint; packed_float2 dress; };
struct GearPoint { packed_float3 at; packed_float3 normal; ushort node; ushort material; };
struct Node { float4x4 place; float4x4 turn; };
struct Material { float4 color; float4 surface; };   // surface: metal, roughness, 1 when seen from both sides

struct LifterOut {
    float4 pos [[position]];
    float3 at;
    float3 normal;
    float4 paint;
    float2 dress;
};

vertex LifterOut skin_vertex(uint vid [[vertex_id]], constant Frame& u [[buffer(0)]],
                             const device Point* points [[buffer(1)]], const device Paint* paints [[buffer(2)]]) {
    LifterOut o;
    o.at = float3(points[vid].at);
    o.normal = float3(points[vid].normal);
    o.pos = u.toScreen * float4(o.at, 1.0);
    o.paint = float4(paints[vid].paint);
    o.dress = float2(paints[vid].dress);
    return o;
}

fragment float4 skin_fragment(LifterOut in [[stage_in]], constant Frame& u [[buffer(0)]],
                              SHADOW shadow [[texture(1)]], TEX2D env [[texture(3)]]) {
    float3 c = shade(in.at, in.normal, skinColor(in.paint, in.dress), 0.0, 0.56, u.eye.xyz, u.lightTurn.xy, u.toShadow, shadow, env, in.pos.xy);
    return float4(c + dither(in.pos.xy), 1.0);
}

struct GearOut {
    float4 pos [[position]];
    float3 at;
    float3 normal;
    float3 color [[flat]];
    float3 surface [[flat]];
};

vertex GearOut gear_vertex(uint vid [[vertex_id]], constant Frame& u [[buffer(0)]], const device GearPoint* points [[buffer(1)]],
                           const device Node* nodes [[buffer(2)]], const device Material* materials [[buffer(3)]]) {
    const device GearPoint& p = points[vid];
    const device Node& n = nodes[p.node];
    GearOut o;
    float4 at = n.place * float4(float3(p.at), 1.0);
    o.at = at.xyz;
    o.normal = (n.turn * float4(float3(p.normal), 0.0)).xyz;
    o.pos = u.toScreen * at;
    o.color = materials[p.material].color.rgb;
    o.surface = materials[p.material].surface.xyz;
    return o;
}

fragment float4 gear_fragment(GearOut in [[stage_in]], constant Frame& u [[buffer(0)]],
                              SHADOW shadow [[texture(1)]], TEX2D env [[texture(3)]]) {
    float3 n = in.normal;
    if (in.surface.z > 0.5 && dot(n, u.eye.xyz - in.at) < 0.0) n = -n;
    float3 c = shade(in.at, n, linearColor(in.color), in.surface.x, in.surface.y, u.eye.xyz, u.lightTurn.xy, u.toShadow, shadow, env, in.pos.xy);
    return float4(c + dither(in.pos.xy), 1.0);
}

// ---- Shadows: the key light's view, and the floor seen from below ----

struct ShadowOut { float4 pos [[position]]; float height; };

static ShadowOut shadowPoint(float4 at, constant Frame& u, uint pass) {
    ShadowOut o;
    o.height = max(at.y, 0.0);
    if (pass == 0) {
        float4 s = u.toShadow * at;
        o.pos = float4(s.x * 2.0 - 1.0, 1.0 - s.y * 2.0, s.z, 1.0);
    } else {
        float2 m = (at.xz - u.place.yz) / u.lightTurn.w;
        o.pos = float4(m.x, -m.y, clamp(at.y * 0.4 + 0.02, 0.0, 1.0), 1.0);
    }
    return o;
}

vertex ShadowOut skin_shadow(uint vid [[vertex_id]], constant Frame& u [[buffer(0)]],
                             const device Point* points [[buffer(1)]], constant uint& pass [[buffer(4)]]) {
    return shadowPoint(float4(float3(points[vid].at), 1.0), u, pass);
}

vertex ShadowOut gear_shadow(uint vid [[vertex_id]], constant Frame& u [[buffer(0)]], const device GearPoint* points [[buffer(1)]],
                             const device Node* nodes [[buffer(2)]], constant uint& pass [[buffer(4)]]) {
    return shadowPoint(nodes[points[vid].node].place * float4(float3(points[vid].at), 1.0), u, pass);
}

fragment float ground_fragment(ShadowOut in [[stage_in]]) { return in.height; }
"""
