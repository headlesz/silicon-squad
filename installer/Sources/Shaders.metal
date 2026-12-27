// Ray traces the scene of Scene.m at low resolution, cuts it down to few colours, and enlarges it.
// Compiled when the installer starts, so that building the installer needs no Metal toolchain.
#include <metal_raytracing>
#include <metal_stdlib>
using namespace metal;
using namespace raytracing;

struct Tri { packed_float3 n, na, nb, nc, u, v; uint mat, cap; };
struct Mat { uint off, w, h, flags; float4 tint, misc; };
struct Cap { float4 x, y, uv; uint off, w, h; float bevel; };
struct Light { float4 pos, col; };
struct View { float4 o, x, y, z, amb, fog; uint w, h, lights, opaque; uint skyoff, skyw, skyh, levels; float4 fade; };
enum { SMOOTH = 1, CHROME = 2, FACE = 4 };

struct Room {
	primitive_acceleration_structure as;
	device const Tri *tris; device const Mat *mats; device const Cap *caps; device const Light *lights;
	device const uchar4 *texels; device const uchar4 *face; device const float *stencil;
	constant View &view;
};

static float3 texel(device const uchar4 *t, uint off, uint w, uint h, float u, float v) {
	int x = int(floor(u * w)) % int(w), y = int(floor(v * h)) % int(h);
	return float3(t[off + (y < 0 ? y + h : y) * w + (x < 0 ? x + w : x)].rgb) / 255;
}
static float inside(thread const Room &r, uint id, float2 b) { // how deep inside the letter, below 0 outside
	device const Tri &t = r.tris[id]; device const Cap &c = r.caps[t.cap];
	float w = 1 - b.x - b.y; float2 p = float2(dot(float3(w, b), float3(t.u)), dot(float3(w, b), float3(t.v)));
	int X = clamp(int(p.x * c.w), 0, int(c.w) - 1), Y = clamp(int(c.h) - 1 - int(p.y * c.h), 0, int(c.h) - 1);
	return r.stencil[c.off + Y * c.w + X];
}
struct Found { bool hit; float t; uint id; float2 b; };
static Found cast(thread const Room &r, float3 o, float3 d, float far, bool any) {
	intersection_params p;
	p.accept_any_intersection(any);
	p.assume_geometry_type(geometry_type::triangle);
	intersection_query<triangle_data> q(ray(o, d, 1e-4, far), r.as, p);
	while (q.next())
		if (q.get_candidate_intersection_type() == intersection_type::triangle && inside(r, r.view.opaque + q.get_candidate_primitive_id(), q.get_candidate_triangle_barycentric_coord()) >= 0) q.commit_triangle_intersection();
	Found f; f.hit = q.get_committed_intersection_type() == intersection_type::triangle;
	if (f.hit) { f.t = q.get_committed_distance(); f.b = q.get_committed_triangle_barycentric_coord(); f.id = q.get_committed_primitive_id() + (q.get_committed_geometry_id() ? r.view.opaque : 0); }
	return f;
}

kernel void trace(primitive_acceleration_structure as [[buffer(0)]], device const Tri *tris [[buffer(1)]], device const Mat *mats [[buffer(2)]], device const Cap *caps [[buffer(3)]],
		device const Light *lights [[buffer(4)]], device const uchar4 *texels [[buffer(5)]], device const uchar4 *face [[buffer(6)]], device const float *stencil [[buffer(7)]],
		constant View &view [[buffer(8)]], texture2d<float, access::write> out [[texture(0)]], uint2 at [[thread_position_in_grid]]) {
	if (at.x >= view.w || at.y >= view.h) return;
	Room r = { as, tris, mats, caps, lights, texels, face, stencil, view };
	float sx = ((at.x + 0.5) / view.w * 2 - 1) * view.o.w * view.w / view.h, sy = (1 - (at.y + 0.5) / view.h * 2) * view.o.w;
	float3 o = view.o.xyz, d = normalize(view.x.xyz * sx + view.y.xyz * sy - view.z.xyz), sum = 0, left = 1;
	for (int depth = 0; depth < 4; depth++) {
		Found f = cast(r, o, d, 1e6, false);
		if (!f.hit) {
			sum += left * texel(texels, view.skyoff, view.skyw, view.skyh, atan2(d.x, -d.z) / (2 * M_PI_F) * 2 + 0.5, clamp(0.80 - d.y * 0.95, 0.0, 0.999));
			break;
		}
		device const Tri &t = tris[f.id]; device const Mat &m = mats[t.mat];
		float3 b = float3(1 - f.b.x - f.b.y, f.b), n = float3(t.n), g = n;
		float u = dot(b, float3(t.u)), v = dot(b, float3(t.v));
		if (m.flags & SMOOTH) n = normalize(b.x * float3(t.na) + b.y * float3(t.nb) + b.z * float3(t.nc));
		if (f.id >= view.opaque) { // the face of a letter: its edges are rounded off
			device const Cap &c = caps[t.cap];
			int X = clamp(int(u * c.w), 2, int(c.w) - 3), Y = clamp(int(c.h) - 1 - int(v * c.h), 2, int(c.h) - 3);
			g = n = normalize(cross(c.x.xyz, c.y.xyz));
			if (stencil[c.off + Y * c.w + X] < c.bevel) {
				float2 s = float2(max(0.0f, stencil[c.off + Y * c.w + X + 2]) - max(0.0f, stencil[c.off + Y * c.w + X - 2]), max(0.0f, stencil[c.off + (Y - 2) * c.w + X]) - max(0.0f, stencil[c.off + (Y + 2) * c.w + X]));
				if (length(s) > 1e-6) { s = 0.95 * normalize(s); n = normalize(n - c.x.xyz * s.x - c.y.xyz * s.y); }
			}
			u = c.uv.x + u * c.uv.z; v = -(c.uv.y + v * c.uv.w);
		}
		if (dot(g, d) > 0) g = -g;
		if (dot(n, d) > 0) n = -n;
		float3 p = o + d * f.t, q = p + g * 2e-3, base = m.tint.xyz * ((m.flags & FACE) ? texel(face, 0, m.w, m.h, u, v) : texel(texels, m.off, m.w, m.h, u, v)), lit = view.amb.xyz, shine = 0, rd = reflect(d, n);
		for (uint i = 0; i < view.lights; i++) {
			float3 l = lights[i].pos.xyz - q; float dist = length(l); l /= dist;
			float nl = dot(n, l), a = max(0.0, 1 - dist / lights[i].pos.w);
			if (nl <= 0 || a <= 0 || (lights[i].col.w > 0 && depth < 2 && cast(r, q, l, dist, true).hit)) continue;
			lit += lights[i].col.xyz * nl * a;
			shine += lights[i].col.xyz * m.misc.y * a * pow(max(0.0, dot(rd, l)), 24);
		}
		float3 c = base * mix(lit, float3(1), m.tint.w) + shine;
		float fog = exp(-f.t / view.fog.w), mirror = m.misc.x > 0 && depth < 3 ? m.misc.x + (1 - m.misc.x) * 0.6 * pow(1 - abs(dot(d, n)), 4.0) : 0;
		sum += left * (view.fog.xyz * (1 - fog) + fog * (1 - mirror) * c);
		left *= fog * mirror * mix(float3(1), base, (m.flags & CHROME) ? 0.0 : 0.4);
		if (max3(left.x, left.y, left.z) < 0.02) break;
		o = q; d = rd;
	}
	sum = mix(sum, view.fade.xyz, view.fade.w);
	const int B[16] = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 };
	float dither = ((B[(at.y & 3) * 4 + (at.x & 3)] + 0.5) / 16 - 0.5) * 0.95, k = view.levels - 1;
	out.write(float4(clamp(round(clamp(sum, 0.0, 1.0) * k + dither), 0.0, k) / k, 1), at);
}

struct Corner { float4 p [[position]]; float2 uv; };
vertex Corner corner(uint i [[vertex_id]]) { float2 a = float2((i << 1) & 2, i & 2); return { float4(a * float2(2, -2) + float2(-1, 1), 0, 1), a }; }
fragment float4 enlarge(Corner c [[stage_in]], texture2d<float> t [[texture(0)]]) { return t.sample(sampler(filter::nearest), c.uv); }
