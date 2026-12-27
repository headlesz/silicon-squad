// The live picture behind the installer: models, textures and movement.
//
// Everything is made here at start-up or once per frame, from noise and a few dozen boxes and balls,
// and handed to the ray tracer in Shaders.metal. The textures and models are those of the README's
// pictures (tools/readme_art.m). Nothing is taken from the game.

#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include "Scene.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

// ------------------------------------------------------------------ vectors

typedef struct { float x, y, z; } V;
static inline V v3(float x, float y, float z) { V r = { x, y, z }; return r; }
static inline V add(V a, V b) { return v3(a.x + b.x, a.y + b.y, a.z + b.z); }
static inline V sub(V a, V b) { return v3(a.x - b.x, a.y - b.y, a.z - b.z); }
static inline V mul(V a, float k) { return v3(a.x * k, a.y * k, a.z * k); }
static inline V had(V a, V b) { return v3(a.x * b.x, a.y * b.y, a.z * b.z); }
static inline float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static inline V cross(V a, V b) { return v3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x); }
static inline float len(V a) { return sqrtf(dot(a, a)); }
static inline V norm(V a) { float l = len(a); return l > 0 ? mul(a, 1 / l) : a; }
static inline V lerpv(V a, V b, float t) { return add(mul(a, 1 - t), mul(b, t)); }
static inline float clampf(float x, float a, float b) { return x < a ? a : (x > b ? b : x); }
static inline float smooth(float a, float b, float x) { x = clampf((x - a) / (b - a), 0, 1); return x * x * (3 - 2 * x); }
static inline float mixf(float a, float b, float t) { return a + (b - a) * t; }
static V hex(uint32_t c) { return v3(((c >> 16) & 255) / 255.f, ((c >> 8) & 255) / 255.f, (c & 255) / 255.f); }

// A frame of reference: an origin and three axes.
typedef struct { V o, x, y, z; } F;
static F frame0(void) { F f = { { 0, 0, 0 }, { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }; return f; }
static V fp(F f, float x, float y, float z) { return add(f.o, add(mul(f.x, x), add(mul(f.y, y), mul(f.z, z)))); }
static V fd(F f, V d) { return add(mul(f.x, d.x), add(mul(f.y, d.y), mul(f.z, d.z))); }
static F at(F f, float x, float y, float z) { f.o = fp(f, x, y, z); return f; }
static F rotx(F f, float a) { a *= M_PI / 180; float c = cosf(a), s = sinf(a); V y = add(mul(f.y, c), mul(f.z, s)), z = sub(mul(f.z, c), mul(f.y, s)); f.y = y; f.z = z; return f; }
static F roty(F f, float a) { a *= M_PI / 180; float c = cosf(a), s = sinf(a); V z = add(mul(f.z, c), mul(f.x, s)), x = sub(mul(f.x, c), mul(f.z, s)); f.x = x; f.z = z; return f; }
static F rotz(F f, float a) { a *= M_PI / 180; float c = cosf(a), s = sinf(a); V x = add(mul(f.x, c), mul(f.y, s)), y = sub(mul(f.y, c), mul(f.x, s)); f.x = x; f.y = y; return f; }
static F scl(F f, float a, float b, float c) { f.x = mul(f.x, a); f.y = mul(f.y, b); f.z = mul(f.z, c); return f; }

// ------------------------------------------------------------------ noise

static float h2(int x, int y, int s) {
	uint32_t n = (uint32_t)x * 374761393u + (uint32_t)y * 668265263u + (uint32_t)s * 1442695041u + 0x9E3779B9u;
	n = (n ^ (n >> 13)) * 1274126177u;
	n ^= n >> 16;
	return (n & 0xFFFFFF) / (float)0x1000000;
}
static int wrapi(int a, int p) { return p ? ((a % p) + p) % p : a; }
static float vn(float x, float y, int s, int p) {
	int xi = (int)floorf(x), yi = (int)floorf(y);
	float u = x - xi, v = y - yi;
	u = u * u * (3 - 2 * u);
	v = v * v * (3 - 2 * v);
	int x0 = wrapi(xi, p), x1 = wrapi(xi + 1, p), y0 = wrapi(yi, p), y1 = wrapi(yi + 1, p);
	return mixf(mixf(h2(x0, y0, s), h2(x1, y0, s), u), mixf(h2(x0, y1, s), h2(x1, y1, s), u), v);
}
static float fbm(float x, float y, int s, int oct, int p) {
	float r = 0, a = 0.5f, t = 0;
	for (int i = 0; i < oct; i++) {
		r += a * vn(x, y, s + i * 17, p);
		t += a;
		a *= 0.55f;
		x *= 2; y *= 2;
		p *= 2;
	}
	return r / t;
}
// Distances to the nearest two of a set of scattered points, and the number of the nearest.
static void cells(float x, float y, int s, int p, float jitter, float *f1, float *f2, float *id) {
	int xi = (int)floorf(x), yi = (int)floorf(y);
	*f1 = *f2 = 9;
	for (int j = -2; j <= 2; j++) {
		for (int i = -2; i <= 2; i++) {
			int cx = wrapi(xi + i, p), cy = wrapi(yi + j, p);
			float px = xi + i + 0.5f + jitter * (h2(cx, cy, s) - 0.5f), py = yi + j + 0.5f + jitter * (h2(cx, cy, s + 1) - 0.5f);
			float d = hypotf(px - x, py - y);
			if (d < *f1) { *f2 = *f1; *f1 = d; *id = h2(cx, cy, s + 2); }
			else if (d < *f2) *f2 = d;
		}
	}
}

// ------------------------------------------------------------------ pictures and textures

typedef struct { int w, h; V *px; } Img;
static Img *img_new(int w, int h, V c) {
	Img *i = malloc(sizeof(Img));
	i->w = w; i->h = h;
	i->px = malloc(sizeof(V) * w * h);
	for (int k = 0; k < w * h; k++) i->px[k] = c;
	return i;
}
static inline V *P(Img *i, int x, int y) { return &i->px[y * i->w + x]; }
static const int BAY[4][4] = { { 0, 8, 2, 10 }, { 12, 4, 14, 6 }, { 3, 11, 1, 9 }, { 15, 7, 13, 5 } };
static float bay(int x, int y) { return (BAY[y & 3][x & 3] + 0.5f) / 16 - 0.5f; }

typedef V (*Paint)(float u, float v, float *height); // u, v in 0..1; height is lit from the upper left

// Paints a texture, lights its relief, and cuts it down to n colours with an ordered dither.
static Img *tex(int w, int h, Paint f, float relief, int n, float dither) {
	Img *t = img_new(w, h, v3(0, 0, 0));
	float *H = calloc(w * h, sizeof(float));
	for (int y = 0; y < h; y++)
		for (int x = 0; x < w; x++) *P(t, x, y) = f((x + 0.5f) / w, (y + 0.5f) / h, &H[y * w + x]);
	for (int y = 0; y < h && relief > 0; y++) {
		for (int x = 0; x < w; x++) {
			float dx = H[y * w + (x + 1) % w] - H[y * w + (x + w - 1) % w], dy = H[((y + 1) % h) * w + x] - H[((y + h - 1) % h) * w + x];
			V nn = norm(v3(-dx * relief, -dy * relief, 1));
			float l = dot(nn, norm(v3(-0.5f, -0.62f, 0.6f))) / 0.6f;
			float s = powf(fmaxf(0, dot(nn, norm(v3(-0.35f, -0.42f, 0.84f)))), 40) * 0.25f;
			V *c = P(t, x, y);
			*c = add(mul(*c, clampf(l, 0.12f, 2.2f)), v3(s, s, s));
		}
	}
	free(H);
	// k-means palette
	V *pal = malloc(sizeof(V) * n), *acc = malloc(sizeof(V) * n);
	int *cnt = malloc(sizeof(int) * n);
	for (int i = 0; i < n; i++) pal[i] = t->px[(int)(h2(i, 5, 99) * w * h)];
	for (int it = 0; it < 14; it++) {
		for (int i = 0; i < n; i++) { acc[i] = v3(0, 0, 0); cnt[i] = 0; }
		for (int k = 0; k < w * h; k++) {
			int b = 0; float bd = 1e9;
			for (int i = 0; i < n; i++) { V d = sub(t->px[k], pal[i]); float q = dot(d, d); if (q < bd) { bd = q; b = i; } }
			acc[b] = add(acc[b], t->px[k]); cnt[b]++;
		}
		for (int i = 0; i < n; i++) if (cnt[i]) pal[i] = mul(acc[i], 1.f / cnt[i]);
	}
	for (int y = 0; y < h; y++) {
		for (int x = 0; x < w; x++) {
			float o = bay(x, y) * dither;
			V c = add(*P(t, x, y), v3(o, o, o));
			int b = 0; float bd = 1e9;
			for (int i = 0; i < n; i++) { V d = sub(c, pal[i]); float q = dot(d, d); if (q < bd) { bd = q; b = i; } }
			*P(t, x, y) = pal[b];
		}
	}
	free(pal); free(acc); free(cnt);
	return t;
}

static V grad(const uint32_t *c, int n, float t) {
	t = clampf(t, 0, 0.9999f) * (n - 1);
	int i = (int)t;
	return lerpv(hex(c[i]), hex(c[i + 1]), t - i);
}
#define GRAD(t, ...) ({ static const uint32_t g_[] = { __VA_ARGS__ }; grad(g_, sizeof(g_) / 4, t); })

static V p_cobble(float u, float v, float *h) {
	float a, b, id;
	float wx = u * 6 + 0.35f * (fbm(u * 8, v * 8, 3, 3, 8) - 0.5f), wy = v * 6 + 0.35f * (fbm(u * 8, v * 8, 9, 3, 8) - 0.5f);
	cells(wx, wy, 4, 6, 0.8f, &a, &b, &id);
	float e = smooth(0.02f, 0.30f, b - a);
	float n = fbm(u * 24, v * 24, 7, 4, 24);
	*h = e * (0.8f + 0.5f * id) + 0.55f * n;
	V c = GRAD(id * 0.6f + n * 0.55f, 0x2a2a1c, 0x4b5230, 0x77704a, 0x8a7f76, 0xb0a88a);
	return mul(c, 0.14f + 0.9f * e);
}
static V p_blocks(float u, float v, float *h) {
	float y = v * 4; int r = (int)y;
	float x = u * 2 + (r & 1) * 0.5f; int c = wrapi((int)floorf(x), 2);
	float fx = x - floorf(x), fy = y - r;
	float n = fbm(u * 10, v * 10, 21, 5, 10), m = fbm(u * 5 + 3, v * 5, 25, 2, 5);
	float d = fminf(fminf(fx, 1 - fx) * 2, fminf(fy, 1 - fy)) - 0.10f * (n - 0.3f);
	float e = smooth(0.0f, 0.12f, d);
	*h = e * 0.9f + n * 2.0f + 0.5f * h2(c, r, 5);
	V k = GRAD(n * 0.75f + 0.35f * h2(c, r, 6), 0x3b2a22, 0x7a624a, 0xa58d6a, 0xc9b48c, 0xe2d6b8);
	if (m > 0.60f) k = lerpv(k, hex(0x4a6e3a), smooth(0.60f, 0.72f, m));
	return mul(k, 0.18f + 0.82f * e);
}
static V p_flesh(float u, float v, float *h) {
	float w = fbm(u * 3, v * 3, 31, 4, 3), n = fbm(u * 4 + 1.6f * w, v * 4 + w, 33, 5, 0), k = fbm(u * 5, v * 5, 39, 3, 5);
	float ve = fabsf(2 * fbm(u * 3 + w, v * 3 - w, 35, 3, 0) - 1);
	V c = GRAD(n * 1.25f - 0.1f, 0x4a1020, 0xa23a34, 0xd77f5a, 0xf2b78a, 0xffe8cf, 0xffffff);
	c = lerpv(c, hex(0x5d2a6e), 0.85f * smooth(0.10f, 0.02f, ve));
	c = lerpv(c, hex(0xd8c22c), 0.8f * smooth(0.58f, 0.72f, k));
	*h = n * 2.2f - 0.6f * smooth(0.10f, 0.0f, ve);
	return c;
}
static V p_die(float u, float v, float *h) { // the surface of a chip under a microscope
	float x = u, y = v; int id = 1;
	float x0 = 0, y0 = 0, x1 = 1, y1 = 1;
	for (int i = 0; i < 7; i++) {
		float c = 0.3f + 0.4f * h2(id, i, 51);
		if ((x1 - x0) > (y1 - y0)) { float m = x0 + (x1 - x0) * c; if (x < m) { x1 = m; id = id * 2; } else { x0 = m; id = id * 2 + 1; } }
		else { float m = y0 + (y1 - y0) * c; if (y < m) { y1 = m; id = id * 2; } else { y0 = m; id = id * 2 + 1; } }
	}
	float e = fminf(fminf(x - x0, x1 - x), fminf(y - y0, y1 - y));
	float k = h2(id, 3, 52), s = h2(id, 4, 52);
	int px = (int)(u * 128), py = (int)(v * 128);
	V c = GRAD(h2(id, 7, 53), 0x1c7a4a, 0xd03a86, 0x2b48c8, 0xe0a020, 0x7a22b8, 0x30d0b0, 0xd84a20);
	int on = s < 0.35f ? (px / 2) % 2 : (s < 0.7f ? (py / 2) % 2 : (((px / 3) ^ (py / 3)) & 1));
	c = mul(c, on ? 1.15f : 0.45f + 0.3f * k);
	c = lerpv(c, hex(0xfff0a0), 0.5f * (h2(px / 2, py / 2, 57) > 0.93f));
	if (e < 0.010f) c = hex(0x0a0a14);
	else if (e < 0.020f) c = hex(0xe8d070);
	float sheen = fbm(u * 3, v * 3, 58, 2, 3);
	*h = 0;
	return mul(c, 0.55f + 0.9f * sheen);
}
static V p_wall(float u, float v, float *h) { // stained plaster over something green
	float n = fbm(u * 6, v * 6, 61, 5, 6), m = fbm(u * 3 + 0.8f * n, v * 2, 65, 4, 0), d = fbm(u * 14, v * 2, 66, 3, 14);
	V c = GRAD(n * 0.8f + 0.25f * d, 0x31453c, 0x6d8a74, 0xa9bca2, 0xd8dcc8);
	c = lerpv(c, hex(0x7a1420), smooth(0.52f, 0.66f, m));
	*h = n * 1.6f + 1.2f * smooth(0.5f, 0.6f, m);
	return c;
}
static V p_micro(float u, float v, float *h) { // ribbed things under a microscope
	float wx = fbm(u * 3, v * 3, 71, 3, 3) * 2.2f, wy = fbm(u * 3, v * 3, 75, 3, 3) * 2.2f;
	float a = (u * 2 + v * 4 + wx) * 1.0f, r = fabsf(sinf(a * (float)M_PI));
	float along = (u * 26 - v * 9 + wy * 6);
	float rib = 0.5f + 0.5f * sinf(along * (float)M_PI);
	float body = smooth(0.35f, 0.95f, r), n = fbm(u * 9, v * 9, 77, 4, 9);
	*h = body * (0.8f + 0.8f * rib) + 0.4f * n;
	V c = GRAD(body * (0.35f + 0.55f * rib) + 0.25f * (n - 0.4f), 0x1a0a20, 0x4a2430, 0x7a3a5a, 0xb85a9a, 0xe8b0f0);
	float s = fbm(u * 5, v * 5, 79, 2, 5);
	return lerpv(c, had(c, v3(0.6f, 1.35f, 0.35f)), smooth(0.42f, 0.55f, s));
}
static V p_sky(float u, float v, float *h) {
	float w = fbm(u * 5, v * 2.4f, 81, 2, 5), n = fbm(u * 5 + 2.2f * w, v * 3 + 1.8f * w, 83, 3, 0);
	*h = 0;
	V c = GRAD(n * 1.8f - 0.42f, 0x04010a, 0x1c0440, 0x5a0a6a, 0xa01450, 0x8a7a20, 0xb8d838);
	return mul(c, 0.10f + 1.0f * smooth(0.18f, 0.80f, v));
}
static V p_wood(float u, float v, float *h) {
	float n = fbm(u * 3, v * 22, 91, 4, 0), r = 0.5f + 0.5f * sinf((u * 2 + 2.5f * n) * 14);
	*h = n * 1.5f;
	V c = GRAD(0.65f * r + 0.45f * n, 0x1c0f08, 0x4a2810, 0x8a4a1a, 0xb87838);
	return c;
}
static V p_eye(float u, float v, float *h) { // v = 0 at the front of the ball
	float a = u * 2 * (float)M_PI, n = fbm(cosf(a) * 5 + 9, sinf(a) * 5 + 9, 101, 3, 0), f = fbm(u * 40, v * 6, 103, 2, 40);
	*h = 0;
	if (v < 0.085f) return hex(0x000000);
	if (v < 0.20f) return mul(GRAD((v - 0.085f) / 0.115f, 0xffe040, 0xe07010, 0x7a2008, 0x200400), 0.65f + 0.8f * f);
	V c = GRAD((v - 0.2f) * 1.6f, 0xfffbea, 0xf4d8c0, 0xe08a80, 0xa03038);
	float ve = fabsf(2 * fbm(u * 14 + 2 * n, v * 5, 105, 3, 14) - 1);
	return lerpv(c, hex(0xc01020), 0.9f * smooth(0.10f, 0.02f, ve) * smooth(0.22f, 0.4f, v));
}
static float ell(float x, float y, float cx, float cy, float rx, float ry) { return hypotf((x - cx) / rx, (y - cy) / ry); }
static V p_suit(float u, float v, float *h) { // the front of a suit: lapels, shirt, tie
	float x = fabsf(u - 0.5f), n = fbm(u * 20, v * 20, 121, 3, 20);
	V c = mul(hex(0x2a3a6a), 0.55f + 0.8f * n);
	if (((int)(u * 40)) % 5 == 0) c = add(c, v3(0.10f, 0.12f, 0.18f));
	float w = 0.20f * (0.72f - v);
	*h = 0;
	if (x < w) {
		c = mul(hex(0xe8e4d0), 0.75f + 0.4f * n);
		if (x < 0.035f + 0.03f * v) c = ((int)((u + v) * 26)) & 1 ? hex(0xe01818) : hex(0xf0d020);
		if (v < 0.07f && x < 0.05f) c = hex(0xb00808);
	} else if (x < w + 0.07f && v < 0.72f) c = mul(c, 0.55f);
	return c;
}
static V p_cloth(float u, float v, float *h) {
	float n = fbm(u * 20, v * 20, 125, 3, 20);
	*h = 0;
	V c = mul(hex(0x2a3a6a), 0.5f + 0.8f * n);
	if (((int)(u * 40)) % 5 == 0) c = add(c, v3(0.10f, 0.12f, 0.18f));
	return c;
}
static V p_metal(float u, float v, float *h) {
	float n = fbm(u * 3, v * 30, 131, 4, 0);
	*h = 0;
	return GRAD(n, 0x3a3630, 0x8a8478, 0xd8d0b8, 0xffffff);
}
static V p_plastic(float u, float v, float *h) { // old beige plastic
	float n = fbm(u * 7, v * 7, 141, 5, 7), s = fbm(u * 3, v * 5, 143, 3, 0);
	*h = n * 0.9f;
	V c = GRAD(n * 0.7f + 0.25f, 0x5a4a30, 0xa8986c, 0xd4c69a, 0xece4c4);
	return lerpv(c, hex(0x6a3a14), 0.7f * smooth(0.54f, 0.7f, s));
}
static V p_chrome(float u, float v, float *h) { *h = 0; return v3(0.9f, 0.9f, 0.9f); }
static V p_slime(float u, float v, float *h) {
	float n = fbm(u * 4, v * 4, 151, 5, 4), w = fbm(u * 5 + 2 * n, v * 5, 155, 4, 0);
	*h = w * 2.6f;
	return GRAD(w * 1.2f - 0.05f, 0x0a1c02, 0x2c6a06, 0x70c010, 0xd8f040, 0xffffd0);
}
static V p_marble(float u, float v, float *h) {
	float n = fbm(u * 4, v * 4, 161, 5, 4), w = fbm(u * 2 + 3 * n, v * 5 + 2 * n, 165, 4, 0);
	*h = 0;
	V c = GRAD(w * 1.3f - 0.1f, 0x1a2a5a, 0x3a7ac0, 0xd0c8d8, 0xe89ac0, 0xb02a70);
	return lerpv(c, hex(0x080818), smooth(0.05f, 0.0f, fabsf(n - 0.5f)));
}
static V p_rust(float u, float v, float *h) {
	float n = fbm(u * 6, v * 6, 171, 5, 6), m = fbm(u * 3, v * 3, 175, 4, 3);
	*h = n * 2;
	V c = GRAD(n * 0.9f + 0.1f, 0x2a0a04, 0x7a2408, 0xc05a14, 0xe8a040);
	return lerpv(c, GRAD(n, 0x083a4a, 0x28a0a0, 0xa0f0d0), smooth(0.48f, 0.56f, m));
}

static Img *T_cobble, *T_blocks, *T_flesh, *T_die, *T_wall, *T_micro, *T_sky, *T_wood, *T_eye, *T_suit, *T_cloth, *T_metal, *T_plastic, *T_chrome, *T_slime, *T_marble, *T_rust;

static void textures(void) {
	T_cobble = tex(128, 128, p_cobble, 1.5f, 20, 0.10f);
	T_blocks = tex(128, 128, p_blocks, 1.3f, 20, 0.10f);
	T_flesh = tex(96, 96, p_flesh, 1.6f, 18, 0.20f);
	T_die = tex(128, 128, p_die, 0, 24, 0.10f);
	T_wall = tex(96, 96, p_wall, 1.2f, 16, 0.14f);
	T_micro = tex(256, 256, p_micro, 1.2f, 22, 0.10f);
	T_sky = tex(256, 128, p_sky, 0, 14, 0.16f);
	T_wood = tex(64, 128, p_wood, 1.0f, 14, 0.08f);
	T_eye = tex(96, 64, p_eye, 0, 20, 0.08f);
	T_suit = tex(64, 64, p_suit, 0, 14, 0.06f);
	T_cloth = tex(64, 64, p_cloth, 0, 8, 0.06f);
	T_metal = tex(32, 32, p_metal, 0, 6, 0.10f);
	T_plastic = tex(64, 64, p_plastic, 1.0f, 14, 0.12f);
	T_chrome = tex(4, 4, p_chrome, 0, 1, 0);
	T_slime = tex(96, 96, p_slime, 1.2f, 14, 0.14f);
	T_marble = tex(96, 96, p_marble, 0, 14, 0.18f);
	T_rust = tex(96, 96, p_rust, 1.4f, 16, 0.14f);
}

// ------------------------------------------------------------------ the one in the monitor

static struct { float open, lookx, looky, blink, brow, chew; } FACE = { 0, 0, 0, 0, 0, 0 };

static V p_face(float u, float v, float *h) {
	float x = u * 2 - 1, y = v * 2 - 1, op = FACE.open;
	float n = fbm(u * 8, v * 8, 111, 4, 0);
	float d = ell(x, y, 0, -0.02f + 0.06f * op, 0.74f - 0.03f * op, 0.90f + 0.05f * op);
	float H = d < 1 ? sqrtf(1 - d * d) * 2.6f : 0;
	for (int s = -1; s <= 1; s += 2) {
		float e = ell(x, y, s * 0.31f, -0.26f, 0.21f, 0.16f);
		H -= 1.5f * smooth(1.25f, 0.55f, e);
		H += 0.9f * smooth(0.62f, 0.2f, e);
		H += (0.5f + 0.3f * FACE.chew * (s > 0)) * smooth(1, 0.3f, ell(x, y, s * 0.45f, 0.16f, 0.2f, 0.16f));
		H += 0.55f * smooth(1, 0.2f, ell(x + s * 0.02f, y - FACE.brow * s * (x - s * 0.31f) * 0.9f, s * 0.31f, -0.47f + 0.05f * fabsf(FACE.brow), 0.24f, 0.07f));
	}
	H += 1.5f * smooth(1.0f, 0.1f, ell(x, y, 0, 0.02f, 0.15f, 0.25f));
	float half = 0.12f + 0.24f * op, mid = 0.43f + 0.13f * op, wide = 0.50f - 0.06f * op;
	float my = y - mid + 0.34f * x * x * (1 - 0.7f * op) * (FACE.brow > 0.5f ? -0.8f : 1);
	float m = fmaxf(fabsf(x) / wide, fabsf(my) / half);
	if (op > 0.05f) m = mixf(m, powf(powf(fabsf(x) / wide, 4) + powf(fabsf(my) / half, 4), 0.25f), smooth(0.05f, 0.4f, op));
	V c = GRAD(0.15f + 0.25f * n + 0.28f * fmaxf(0, H), 0x021206, 0x0e4a1c, 0x2aa03a, 0x9cf050, 0xf4ffb0);
	if (d >= 1) { c = mul(hex(0x0a2a3a), 0.5f + n); H = 0; }
	else if (m < 1) {
		float tx = x * 9, fx = tx - floorf(tx), tooth = 0.115f, gap = half - tooth;
		c = mul(hex(0xf0ecc0), 0.75f + 0.4f * n);
		H = 1.2f + 0.5f * sinf(fx * (float)M_PI);
		if (fx < 0.13f || (op < 0.04f && fabsf(my) < 0.014f)) c = hex(0x140604);
		if (gap > 0.012f && fabsf(my) < gap) { // the throat
			float t = 1 - fabsf(my) / gap;
			c = lerpv(hex(0x8a1020), hex(0x080002), smooth(0, 0.7f, t));
			if (my > 0 && ell(x, my, 0, gap * 0.95f, 0.24f, gap * 0.75f) < 1) c = mul(hex(0xd84060), 0.7f + 0.5f * n);
			H = 0.4f;
		}
		if (m > 0.93f) c = hex(0x7a1018);
	}
	for (int s = -1; s <= 1; s += 2) {
		float ey = -0.26f, lid = (1 - FACE.blink) * 0.105f;
		float e = ell(x, y, s * 0.31f, ey, 0.125f, 0.105f);
		float slant = FACE.brow * s * (x - s * 0.31f) * 0.55f;
		if (e < 1 && fabsf(y - ey) < lid && y - ey > -lid + (FACE.brow != 0 ? 0.035f + slant : 0)) {
			c = hex(0xfff8d8);
			if (ell(x, y, s * 0.31f + 0.062f * FACE.lookx, ey - 0.05f * FACE.looky, 0.045f, 0.045f) < 1) c = hex(0xc00000);
			if (ell(x, y, s * 0.31f + 0.062f * FACE.lookx, ey - 0.05f * FACE.looky, 0.018f, 0.018f) < 1) c = hex(0x100000);
		}
	}
	*h = H * 2.2f;
	return c;
}

static V FPAL[40]; static int nFPAL;
static void face_palette(void) {
	for (int k = 0; k < 2; k++) {
		FACE.open = k;
		Img *t = tex(SS_FACE_W, SS_FACE_H, p_face, 0.55f, 16, 0);
		for (int i = 0; i < t->w * t->h; i++) {
			bool have = false;
			for (int j = 0; j < nFPAL && !have; j++) { V d = sub(FPAL[j], t->px[i]); have = dot(d, d) < 0.0009f; }
			if (!have && nFPAL < 40) FPAL[nFPAL++] = t->px[i];
		}
		free(t->px); free(t);
	}
	FACE.open = 0;
}
static uint32_t rgba(V c) {
	uint32_t r = (uint32_t)(clampf(c.x, 0, 1) * 255 + 0.5f), g = (uint32_t)(clampf(c.y, 0, 1) * 255 + 0.5f), b = (uint32_t)(clampf(c.z, 0, 1) * 255 + 0.5f);
	return r | g << 8 | b << 16 | 0xff000000u;
}
static void face_paint(uint32_t *out) {
	enum { W = SS_FACE_W, HH = SS_FACE_H };
	static V px[W * HH]; static float H[W * HH];
	dispatch_apply(HH, dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^(size_t y) {
		for (int x = 0; x < W; x++) px[y * W + x] = p_face((x + 0.5f) / W, (y + 0.5f) / HH, &H[y * W + x]);
	});
	V L = norm(v3(-0.5f, -0.62f, 0.6f)), S = norm(v3(-0.35f, -0.42f, 0.84f));
	for (int y = 0; y < HH; y++)
		for (int x = 0; x < W; x++) {
			float dx = H[y * W + (x + 1) % W] - H[y * W + (x + W - 1) % W], dy = H[((y + 1) % HH) * W + x] - H[((y + HH - 1) % HH) * W + x];
			V nn = norm(v3(-dx * 0.55f, -dy * 0.55f, 1));
			float l = dot(nn, L) / 0.6f, s = powf(fmaxf(0, dot(nn, S)), 40) * 0.25f, o = bay(x, y) * 0.12f + s;
			V c = add(mul(px[y * W + x], clampf(l, 0.12f, 2.2f)), v3(o, o, o));
			int b = 0; float bd = 1e9;
			for (int i = 0; i < nFPAL; i++) { V d = sub(c, FPAL[i]); float q = dot(d, d); if (q < bd) { bd = q; b = i; } }
			out[y * W + x] = rgba(FPAL[b]);
		}
}

// ------------------------------------------------------------------ handing things to the ray tracer

static uint32_t *ATLAS; static int nATLAS;
static uint32_t offset_of(Img *t) { // every texture is put into one long list of texels once
	static struct { Img *t; uint32_t o; } seen[32]; static int n;
	for (int i = 0; i < n; i++) if (seen[i].t == t) return seen[i].o;
	ATLAS = realloc(ATLAS, sizeof(uint32_t) * (nATLAS + t->w * t->h));
	for (int i = 0; i < t->w * t->h; i++) ATLAS[nATLAS + i] = rgba(t->px[i]);
	seen[n].t = t; seen[n].o = nATLAS; nATLAS += t->w * t->h;
	return seen[n++].o;
}

static SSOut *O; static int nT, nM, nC, nL;
static struct { V p[4]; int m, c; } FACES[SS_MAX_CAPS];

static int mat(Img *t, V tint, float glow, float mirror, float spec, uint32_t flags) {
	SSMat m = { t ? offset_of(t) : 0, t ? t->w : SS_FACE_W, t ? t->h : SS_FACE_H, flags | (t ? 0 : SS_FACE), { tint.x, tint.y, tint.z, glow }, { mirror, spec, 0, 0 } };
	O->mats[nM] = m;
	return nM++;
}
static void light(V p, V c, float reach, bool shadow) { SSLight l = { { p.x, p.y, p.z, reach }, { c.x, c.y, c.z, shadow } }; O->lights[nL++] = l; }
#define PUT(a, v) (a)[0] = (v).x, (a)[1] = (v).y, (a)[2] = (v).z
static SSTri *tri(V a, V b, V c, float ua, float va, float ub, float vb, float uc, float vc, int m) {
	if (nT >= SS_MAX_TRIS) return NULL;
	float *p = O->pos + nT * 9; PUT(p, a); PUT(p + 3, b); PUT(p + 6, c);
	V n = norm(cross(sub(b, a), sub(c, a)));
	SSTri *t = &O->tris[nT++];
	PUT(t->n, n); PUT(t->na, n); PUT(t->nb, n); PUT(t->nc, n);
	t->u[0] = ua; t->u[1] = ub; t->u[2] = uc; t->v[0] = va; t->v[1] = vb; t->v[2] = vc; t->mat = m; t->cap = 0;
	return t;
}
// a: upper left, b: upper right, c: lower right, d: lower left
static void quad(V a, V b, V c, V d, float u0, float v0, float u1, float v1, int m) {
	tri(a, b, c, u0, v0, u1, v0, u1, v1, m);
	tri(a, c, d, u0, v0, u1, v1, u0, v1, m);
}
// A box standing on y = 0 of its frame, h high, narrowing from (bx, bz) to (tx, tz) (half sizes).
// front: material of the +z side, stretched over it once (or -1).
static void taper(F f, float h, float bx, float bz, float tx, float tz, int m, float density, int front) {
	V b[4] = { fp(f, -bx, 0, bz), fp(f, bx, 0, bz), fp(f, bx, 0, -bz), fp(f, -bx, 0, -bz) };
	V t[4] = { fp(f, -tx, h, tz), fp(f, tx, h, tz), fp(f, tx, h, -tz), fp(f, -tx, h, -tz) };
	for (int i = 0; i < 4; i++) {
		int j = (i + 1) & 3;
		float w = len(sub(b[j], b[i])) * density, hh = h * len(f.y) * density, o = 0.37f * i;
		if (i == 0 && front >= 0) quad(t[0], t[1], b[1], b[0], 0, 0, 1, 1, front);
		else quad(t[i], t[j], b[j], b[i], o, 0, o + w, hh, m);
	}
	quad(t[3], t[2], t[1], t[0], 0, 0, 2 * tx * density, 2 * tz * density, m);
	quad(b[0], b[1], b[2], b[3], 0, 0, 2 * bx * density, 2 * bz * density, m);
}
static void box(F f, float x, float y, float z, int m, float density) { taper(at(f, 0, -y, 0), 2 * y, x, z, x, z, m, density, -1); }
// A ball; its texture has v = 0 at +z.
static void ball(F f, float r, int seg, int rings, int m, float ru, float rv) {
	for (int j = 0; j < rings; j++) {
		for (int i = 0; i < seg; i++) {
			V p[4]; float uu[4], vv[4];
			for (int k = 0; k < 4; k++) {
				int ii = i + (k == 1 || k == 2), jj = j + (k >= 2);
				float a = ii * 2 * M_PI / seg, b = jj * M_PI / rings;
				p[k] = v3(sinf(b) * cosf(a), sinf(b) * sinf(a), cosf(b));
				uu[k] = ii / (float)seg * ru; vv[k] = jj / (float)rings * rv;
			}
			for (int q = 0; q < 2; q++) {
				int A = 0, B = q ? 2 : 1, C = q ? 3 : 2;
				if ((j == 0 && q == 0) || (j == rings - 1 && q == 1)) continue;
				SSTri *t = tri(fp(f, p[A].x * r, p[A].y * r, p[A].z * r), fp(f, p[C].x * r, p[C].y * r, p[C].z * r), fp(f, p[B].x * r, p[B].y * r, p[B].z * r),
						uu[A], vv[A], uu[C], vv[C], uu[B], vv[B], m);
				if (t) { V a = norm(fd(f, p[A])), b = norm(fd(f, p[C])), c = norm(fd(f, p[B])); PUT(t->na, a); PUT(t->nb, b); PUT(t->nc, c); }
			}
		}
	}
}

// ---- extruded letters

static CTFontRef font(NSString *name, float size) { return CTFontCreateWithName((CFStringRef)name, size, NULL); }
typedef struct { CGPoint p[4096]; int n, start[256], ns; CGPoint cur; int steps; } Flat;
static void flat_pt(Flat *f, CGPoint p) { if (f->n < 4095) f->p[f->n++] = p; f->cur = p; }
static void flat_cb(void *info, const CGPathElement *e) {
	Flat *f = info;
	CGPoint c = f->cur; const CGPoint *q = e->points;
	switch (e->type) {
		case kCGPathElementMoveToPoint: f->start[f->ns++] = f->n; flat_pt(f, q[0]); break;
		case kCGPathElementAddLineToPoint: flat_pt(f, q[0]); break;
		case kCGPathElementAddQuadCurveToPoint:
			for (int i = 1; i <= f->steps; i++) { float t = i / (float)f->steps, s = 1 - t; flat_pt(f, CGPointMake(s * s * c.x + 2 * s * t * q[0].x + t * t * q[1].x, s * s * c.y + 2 * s * t * q[0].y + t * t * q[1].y)); }
			break;
		case kCGPathElementAddCurveToPoint:
			for (int i = 1; i <= f->steps; i++) { float t = i / (float)f->steps, s = 1 - t; flat_pt(f, CGPointMake(s * s * s * c.x + 3 * s * s * t * q[0].x + 3 * s * t * t * q[1].x + t * t * t * q[2].x, s * s * s * c.y + 3 * s * s * t * q[0].y + 3 * s * t * t * q[1].y + t * t * t * q[2].y)); }
			break;
		default: break;
	}
}
typedef struct { unichar ch; Flat fl; CGRect box; float advance, unit; uint32_t off; int w, h; } Glyph;
static Glyph *GL[64]; static int nGL; static float *STENCIL; static int nSTENCIL;
#define BEVEL 0.07f

// The outline of a letter, and how far inside it every point is (for the bevel).
static Glyph *glyph(NSString *face, unichar ch) {
	for (int i = 0; i < nGL; i++) if (GL[i]->ch == ch) return GL[i];
	Glyph *g = calloc(1, sizeof(Glyph)); GL[nGL++] = g; g->ch = ch;
	CTFontRef ft = font(face, 100);
	g->unit = 1.f / CTFontGetCapHeight(ft);
	CGGlyph id; CTFontGetGlyphsForCharacters(ft, &ch, &id, 1);
	CGSize a; CTFontGetAdvancesForGlyphs(ft, kCTFontOrientationDefault, &id, &a, 1);
	g->advance = a.width * g->unit;
	CGPathRef path = CTFontCreatePathForGlyph(ft, id, NULL);
	if (path) {
		Flat *fl = &g->fl; fl->steps = 4;
		CGPathApply(path, fl, flat_cb);
		fl->start[fl->ns] = fl->n;
		CGMutablePathRef poly = CGPathCreateMutable();
		for (int s = 0; s < fl->ns; s++) {
			for (int i = fl->start[s]; i < fl->start[s + 1]; i++) { if (i == fl->start[s]) CGPathMoveToPoint(poly, NULL, fl->p[i].x, fl->p[i].y); else CGPathAddLineToPoint(poly, NULL, fl->p[i].x, fl->p[i].y); }
			CGPathCloseSubpath(poly);
		}
		g->box = CGRectInset(CGPathGetBoundingBox(poly), -2, -2);
		int W = 160, H = (int)(W * g->box.size.height / g->box.size.width); if (H > 400) H = 400;
		uint8_t *buf = calloc(W * H, 1);
		CGColorSpaceRef gs = CGColorSpaceCreateDeviceGray();
		CGContextRef cx = CGBitmapContextCreate(buf, W, H, 8, W, gs, (CGBitmapInfo)kCGImageAlphaNone);
		CGContextScaleCTM(cx, W / g->box.size.width, H / g->box.size.height);
		CGContextTranslateCTM(cx, -g->box.origin.x, -g->box.origin.y);
		CGContextSetGrayFillColor(cx, 1, 1); CGContextAddPath(cx, poly); CGContextFillPath(cx);
		STENCIL = realloc(STENCIL, sizeof(float) * (nSTENCIL + W * H));
		float *D = STENCIL + nSTENCIL, ppu = W / (g->box.size.width * g->unit);
		int R = (int)ceilf(BEVEL * ppu) + 2;
		for (int y = 0; y < H; y++)
			for (int x = 0; x < W; x++) {
				if (buf[y * W + x] < 128) { D[y * W + x] = -1; continue; }
				float best = R;
				for (int j = -R; j <= R; j++) for (int i = -R; i <= R; i++) {
					int X = x + i, Y = y + j;
					if (X < 0 || Y < 0 || X >= W || Y >= H || buf[Y * W + X] < 128) { float q = hypotf(i, j); if (q < best) best = q; }
				}
				D[y * W + x] = best / ppu;
			}
		g->off = nSTENCIL; g->w = W; g->h = H; nSTENCIL += W * H;
		CGContextRelease(cx); CGColorSpaceRelease(gs); free(buf); CGPathRelease(poly); CGPathRelease(path);
	}
	CFRelease(ft);
	return g;
}
static void letter(F f, Glyph *g, float depth, int mface, int mside, float uoff, float ts) {
	Flat *fl = &g->fl; float unit = g->unit, run = 0;
	if (!fl->n || nC >= SS_MAX_CAPS) return;
	for (int s = 0; s < fl->ns; s++) {
		int b = fl->start[s], e = fl->start[s + 1];
		for (int i = b; i < e; i++) {
			CGPoint p = fl->p[i], q = fl->p[i + 1 < e ? i + 1 : b];
			float l = hypotf(q.x - p.x, q.y - p.y) * unit;
			if (l < 1e-5f) continue;
			quad(fp(f, p.x * unit, p.y * unit, 0), fp(f, q.x * unit, q.y * unit, 0), fp(f, q.x * unit, q.y * unit, -depth), fp(f, p.x * unit, p.y * unit, -depth), run * ts, 0, (run + l) * ts, depth * ts, mside);
			run += l;
		}
	}
	float x0 = g->box.origin.x * unit, y0 = g->box.origin.y * unit, w = g->box.size.width * unit, h = g->box.size.height * unit;
	V x = norm(f.x), y = norm(f.y);
	SSCap c = { { x.x, x.y, x.z, 0 }, { y.x, y.y, y.z, 0 }, { uoff + x0 * ts, y0 * ts, w * ts, h * ts }, g->off, g->w, g->h, BEVEL };
	O->caps[nC] = c;
	FACES[nC].p[0] = fp(f, x0, y0 + h, 0); FACES[nC].p[1] = fp(f, x0 + w, y0 + h, 0); FACES[nC].p[2] = fp(f, x0 + w, y0, 0); FACES[nC].p[3] = fp(f, x0, y0, 0);
	FACES[nC].m = mface; FACES[nC].c = nC;
	nC++;
}

// ------------------------------------------------------------------ models

typedef struct { int cloth, suit, skin, chip, die, pin, eye, shoe; } Squad;
static Squad squad_mats(void) {
	Squad s;
	s.cloth = mat(T_cloth, v3(1, 1, 1), 0, 0, 0, 0);
	s.suit = mat(T_suit, v3(1, 1, 1), 0, 0, 0, 0);
	s.skin = mat(T_flesh, v3(1, 1, 1), 0, 0, 0.2f, 0);
	s.chip = mat(T_metal, v3(0.13f, 0.13f, 0.16f), 0, 0.06f, 0.5f, 0);
	s.die = mat(T_die, v3(1.3f, 1.3f, 1.3f), 0.35f, 0.1f, 0.4f, 0);
	s.pin = mat(T_metal, v3(1.2f, 1.1f, 0.8f), 0, 0.25f, 0.8f, 0);
	s.eye = mat(T_eye, v3(1.2f, 1.2f, 1.2f), 0.15f, 0.05f, 0.9f, SS_SMOOTH);
	s.shoe = mat(T_metal, v3(0.15f, 0.08f, 0.05f), 0, 0.1f, 0.6f, 0);
	return s;
}
static F facing(V at_, V to) { // a frame whose z axis points at something
	F f; f.o = at_; f.z = norm(sub(to, at_)); f.x = norm(cross(v3(0, 1, 0), f.z)); f.y = cross(f.z, f.x);
	return f;
}
typedef struct { float swing, arms, yaw, tilt, squat; } Pose; // degrees, except arms (0 down, 1 up) and squat
// A man in a suit with a chip for a head and an eye that follows you.
static void agent(F f, Squad s, Pose p, V look) {
	f = at(f, 0, -0.10f * p.squat, 0);
	for (int k = -1; k <= 1; k += 2) {
		float sw = k * p.swing, up = p.arms;
		F leg = rotx(at(f, k * 0.13f, 0.88f, 0), sw - 24 * p.squat);
		taper(at(leg, 0, -0.46f, 0), 0.46f, 0.075f, 0.085f, 0.105f, 0.11f, s.cloth, 1.4f, -1);
		F shin = rotx(at(leg, 0, -0.46f, 0), (sw > 0 ? 0.3f * -sw : -1.1f * sw) + 44 * p.squat);
		taper(at(shin, 0, -0.42f, 0), 0.42f, 0.06f, 0.07f, 0.075f, 0.085f, s.cloth, 1.4f, -1);
		taper(at(shin, 0, -0.48f, 0.06f), 0.08f, 0.065f, 0.16f, 0.05f, 0.09f, s.shoe, 1, -1);
		F arm = rotz(rotx(at(f, k * 0.30f, 1.40f, 0), -sw * 1.1f * (1 - up)), k * (9 + 150 * up));
		taper(at(arm, 0, -0.36f, 0), 0.38f, 0.055f, 0.06f, 0.075f, 0.08f, s.cloth, 1.4f, -1);
		F fore = rotx(at(arm, 0, -0.35f, 0), -38 * (1 - up));
		taper(at(fore, 0, -0.30f, 0), 0.31f, 0.045f, 0.05f, 0.055f, 0.06f, s.cloth, 1.4f, -1);
		taper(at(fore, 0, -0.42f, 0), 0.13f, 0.035f, 0.05f, 0.04f, 0.035f, s.skin, 2, -1);
	}
	taper(at(f, 0, 0.84f, 0), 0.62f, 0.185f, 0.12f, 0.275f, 0.14f, s.cloth, 1.4f, s.suit);
	taper(at(f, 0, 1.45f, 0), 0.12f, 0.06f, 0.06f, 0.055f, 0.055f, s.skin, 2, -1);
	F h = rotz(roty(at(f, 0, 1.80f, 0.02f), p.yaw), p.tilt);
	box(h, 0.25f, 0.27f, 0.055f, s.chip, 1);
	quad(fp(h, -0.16f, 0.17f, 0.057f), fp(h, 0.16f, 0.17f, 0.057f), fp(h, 0.16f, -0.17f, 0.057f), fp(h, -0.16f, -0.17f, 0.057f), 0, 0, 1, 1, s.die);
	for (int k = -1; k <= 1; k += 2)
		for (int i = 0; i < 6; i++) {
			F q = at(h, k * 0.285f, 0.21f - i * 0.084f, 0);
			box(q, 0.042f, 0.014f, 0.022f, s.pin, 2);
			box(at(q, k * 0.036f, 0, -0.05f), 0.010f, 0.014f, 0.05f, s.pin, 2);
		}
	V e = fp(h, 0, 0.02f, 0.075f), d = norm(sub(look, e)), n = norm(h.z);
	if (dot(d, n) < 0.55f) d = norm(add(d, mul(n, 0.9f - dot(d, n)))); // an eye turns only so far
	F ef = facing(e, add(e, d));
	ball(ef, 0.115f * len(h.x), 14, 12, s.eye, 1, 1);
}
static void monitor(F f, int shell, int screen, int dark) {
	taper(f, 0.10f, 0.42f, 0.36f, 0.30f, 0.26f, shell, 1.2f, -1);
	F b = at(f, 0, 0.10f, 0);
	taper(rotx(at(b, 0, 0.5f, -0.02f), -90), 0.62f, 0.60f, 0.50f, 0.34f, 0.28f, shell, 1.2f, -1);
	for (int k = -1; k <= 1; k += 2) { box(at(b, k * 0.55f, 0.5f, 0.06f), 0.07f, 0.52f, 0.09f, shell, 1.2f); box(at(b, 0, 0.5f + k * 0.45f, 0.06f), 0.49f, 0.07f, 0.09f, shell, 1.2f); }
	quad(fp(b, -0.49f, 0.89f, 0.05f), fp(b, 0.49f, 0.89f, 0.05f), fp(b, 0.49f, 0.11f, 0.05f), fp(b, -0.49f, 0.11f, 0.05f), 0, 0, 1, 1, screen);
	for (int i = 0; i < 3; i++) box(at(b, 0.30f + i * 0.07f, 0.05f, 0.155f), 0.02f, 0.02f, 0.02f, dark, 1);
}

// ------------------------------------------------------------------ one frame

void ss_init(void) {
	textures();
	face_palette();
	Img *all[] = { T_cobble, T_blocks, T_flesh, T_die, T_wall, T_sky, T_wood, T_eye, T_suit, T_cloth, T_metal, T_plastic, T_chrome, T_slime, T_marble, T_rust };
	for (int i = 0; i < 16; i++) offset_of(all[i]);
	NSString *s = @"SILICONQUAD";
	for (NSUInteger i = 0; i < s.length; i++) glyph(@"Rockwell-Bold", [s characterAtIndex:i]);
}
const uint32_t *ss_texels(int *count) { *count = nATLAS; return ATLAS; }
const float *ss_stencils(int *count) { *count = nSTENCIL; return STENCIL; }

static float ease(float now, float to, float speed, float dt) { return to + (now - to) * expf(-speed * dt); }
static V easev(V a, V b, float s, float dt) { return v3(ease(a.x, b.x, s, dt), ease(a.y, b.y, s, dt), ease(a.z, b.z, s, dt)); }

// The installer's icon: one of the squad, close up.
static void icon(const SSInput *in) {
	V o = v3(0, 0.02f, 3.0f);
	int chip = mat(T_metal, v3(0.17f, 0.16f, 0.21f), 0, 0.10f, 0.7f, 0), die = mat(T_die, v3(1.5f, 1.5f, 1.5f), 0.4f, 0.1f, 0.4f, 0), pin = mat(T_metal, v3(1.5f, 1.3f, 0.8f), 0.05f, 0.25f, 0.9f, 0), ball_ = mat(T_eye, v3(1.25f, 1.25f, 1.25f), 0.2f, 0.05f, 1, SS_SMOOTH);
	F h = rotz(roty(rotx(frame0(), 6), -13), 5);
	box(h, 0.66f, 0.66f, 0.13f, chip, 1);
	quad(fp(h, -0.47f, 0.47f, 0.135f), fp(h, 0.47f, 0.47f, 0.135f), fp(h, 0.47f, -0.47f, 0.135f), fp(h, -0.47f, -0.47f, 0.135f), 0, 0, 1, 1, die);
	for (int k = -1; k <= 1; k += 2)
		for (int i = 0; i < 6; i++) { float q = 0.50f - i * 0.20f; box(at(h, k * 0.76f, q, 0), 0.11f, 0.042f, 0.05f, pin, 2); box(at(h, q, k * 0.76f, 0), 0.042f, 0.11f, 0.05f, pin, 2); }
	V e = fp(h, 0, 0, 0.18f);
	ball(facing(e, v3(-0.5f, 0.35f, 3.0f)), 0.40f, 28, 22, ball_, 1, 1);
	light(v3(-2.2f, 2.8f, 3.4f), v3(1.7f, 1.55f, 1.3f), 9, true);
	light(v3(2.6f, -1.2f, 2.0f), v3(1.9f, 0.15f, 1.3f), 6, false);
	light(v3(-1.6f, -1.8f, 1.4f), v3(0.2f, 1.3f, 0.4f), 5, false);
	SSView v = { { o.x, o.y, o.z, tanf(39 * M_PI / 360) }, { 1, 0, 0, 0 }, { 0, 1, 0, 0 }, { 0, 0, 1, 0 }, { 0.26f, 0.22f, 0.30f, 1 }, { 0, 0, 0, 1e6f }, in->w, in->h, nL, nT, offset_of(T_sky), T_sky->w, T_sky->h, 14, { 0, 0, 0, 0 } };
	*O->view = v; O->count = nT;
}

// For filming a loop of this many seconds (0: live). Rhythms are bent to fit it a whole number of times, and the camera stands still.
double ss_loop = 0;
static float W(float speed) { return ss_loop > 0 ? fmaxf(1, roundf(speed * (float)ss_loop / (2 * (float)M_PI))) * 2 * (float)M_PI / (float)ss_loop : speed; }

void ss_frame(const SSInput *in, SSOut *out) {
	O = out; nT = nM = nC = nL = 0;
	if (in->mode == SS_ICON) { icon(in); return; }
	static bool first = true;
	static V eye, aim; static float march, cheer, crowd, lx, ly, shake;
	float dt = first ? 100 : (float)fmin(in->dt, 0.1), t = in->time;
	float idle = in->calm ? 0 : 1;

	// Camera: a wide shot; closer when the monitor is the one to look at; low and proud at the end.
	V we = v3(0.12f, 1.42f, 6.3f), wa = v3(0.12f, 1.52f, 0);
	if (in->mode == SS_FEED) { we = lerpv(we, v3(-0.55f, 1.30f, 5.2f), 0.55f * in->hover); wa = lerpv(wa, v3(-0.35f, 1.38f, 0), 0.55f * in->hover); }
	if (in->mode == SS_TASTE) { we = v3(-0.42f, 1.28f, 5.3f); wa = v3(-0.26f, 1.42f, 0); }
	if (in->mode == SS_FAIL) { we = v3(-0.35f, 1.20f, 5.7f); wa = v3(-0.12f, 1.48f, 0); }
	if (in->mode == SS_BUILD) { we = v3(0.12f + 0.20f * idle * sinf(t * W(0.17f)), 1.62f, 6.35f); wa = v3(0.12f, 1.47f, 0); }
	if (in->mode == SS_DONE) { we = v3(0.10f, 0.80f, 6.2f); wa = v3(0.10f, 1.60f, 0); }
	if (ss_loop > 0) { we = v3(0.12f, 1.42f, 6.3f); wa = v3(0.12f, 1.52f, 0); if (in->mode == SS_BUILD) { we = v3(0.12f, 1.62f, 6.35f); wa = v3(0.12f, 1.47f, 0); } }
	eye = easev(eye, we, 2.6f, dt); aim = easev(aim, wa, 2.6f, dt);
	V sway = v3(0.05f * idle * sinf(t * W(0.5f)) + 0.10f * in->mouseX * idle, 0.03f * idle * sinf(t * W(0.37f)) + 0.05f * in->mouseY * idle, 0);
	if (ss_loop > 0) sway = v3(0, 0, 0);
	shake = in->mode == SS_FAIL && in->modeTime < 0.5 ? (float)(0.5 - in->modeTime) * idle : 0;
	V from = add(add(eye, sway), v3(0.10f * shake * sinf(t * W(71)), 0.10f * shake * sinf(t * W(83)), 0));
	F cam; cam.o = from; cam.z = norm(sub(from, aim)); cam.x = norm(cross(v3(0, 1, 0), cam.z)); cam.y = cross(cam.z, cam.x);
	cam = rotz(cam, -1.0f + (ss_loop > 0 ? 0 : 0.5f * idle * sinf(t * W(0.23f))));

	// Where the pointer is, in the room.
	float tanf_ = tanf(41 * M_PI / 360), asp = in->w / (float)in->h;
	lx = ease(lx, in->mouseX, 9, dt); ly = ease(ly, in->mouseY, 9, dt);
	V look = add(cam.o, mul(add(mul(cam.x, lx * tanf_ * asp), sub(mul(cam.y, ly * tanf_), cam.z)), 2.6f));

	F r = frame0();
	int floor_ = mat(T_cobble, v3(1.6f, 1.5f, 1.6f), 0, 0.40f, 0.5f, 0), wall = mat(T_blocks, v3(1.5f, 1.4f, 1.4f), 0.05f, 0, 0, 0), plaster = mat(T_wall, v3(1.5f, 1.3f, 1.5f), 0.05f, 0, 0, 0);
	quad(v3(-14, 0, -14), v3(14, 0, -14), v3(14, 0, 8), v3(-14, 0, 8), 0, 0, 14, 11, floor_);
	box(roty(at(r, -4.4f, 0.8f, -4.0f), 26), 2.2f, 1.5f, 0.4f, wall, 0.42f);
	box(roty(at(r, 4.9f, 0.7f, -4.0f), -26), 2.5f, 1.3f, 0.4f, plaster, 0.42f);
	box(at(r, 0.2f, 0.2f, -8.5f), 4.0f, 0.75f, 0.4f, wall, 0.42f);
	taper(roty(at(r, -0.2f, 0, -9.5f), 40), 3.6f, 1.6f, 1.6f, 0.02f, 0.02f, plaster, 0.35f, -1);

	// The title drops in letter by letter, then hangs there and breathes.
	int tf = mat(T_rust, v3(1.8f, 1.8f, 1.8f), 0.24f, 0.10f, 1.3f, 0), ts = mat(T_marble, v3(0.85f, 0.45f, 0.75f), 0.10f, 0.04f, 0.5f, 0);
	NSString *title = @"SILICON SQUAD"; float track = 0.05f, width = -track;
	for (NSUInteger i = 0; i < title.length; i++) width += glyph(@"Rockwell-Bold", [title characterAtIndex:i])->advance + track;
	cheer = ease(cheer, in->mode == SS_DONE ? 1 : 0, 3, dt);
	F w = rotx(scl(at(r, 0.14f, 2.56f, 0.2f), 0.44f, 0.80f, 0.65f), -3);
	float x = -width / 2;
	for (NSUInteger i = 0; i < title.length; i++) {
		Glyph *g = glyph(@"Rockwell-Bold", [title characterAtIndex:i]);
		float a = in->calm ? 1 : clampf((float)(t - 0.15 - 0.07 * i) / 0.55f, 0, 1), drop = (1 - a) * (1 - a) * 5 - (a < 1 ? 0.35f * sinf(a * (float)M_PI) : 0);
		float wob = idle * (sinf(t * W(0.9f) + i * 0.7f) * 1.6f + cheer * sinf(t * W(5) + i * 0.9f) * 5), hop = idle * cheer * 0.09f * fabsf(sinf(t * W(4) + i * 0.5f));
		F q = at(w, x + 0.35f, 0.5f + drop + hop, 0);
		q = at(roty(rotz(q, 9 * (h2(i, 1, 5) - 0.5f) + wob), 20 * (h2(i, 2, 5) - 0.5f) + wob * 1.4f), -0.35f, -0.5f + 0.05f * (h2(i, 3, 5) - 0.5f), 0);
		letter(q, g, 0.55f, tf, ts, x * 0.42f, 0.42f);
		x += g->advance + track;
	}

	// The one in the monitor.
	float want = 0, brow = 0, chew = 0;
	if (in->mode == SS_FEED) want = 0.92f * in->hover + (ss_loop == 0 && in->hover < 0.1f && fmodf(t, 11) > 9.2f && fmodf(t, 11) < 10.4f ? 0.45f * fabsf(sinf(t * W(7))) * idle : 0);
	if (in->mode == SS_TASTE) { chew = 1; want = 0.10f + 0.42f * fabsf(sinf(t * W(8.5f))); }
	if (in->mode == SS_BUILD) { chew = 0.7f; want = 0.05f + 0.30f * powf(fabsf(sinf(t * W(4.2f))), 2); }
	if (in->mode == SS_DONE) want = 0.35f + 0.18f * sinf(t * W(6)) * idle;
	if (in->mode == SS_FAIL) { brow = 1; want = in->modeTime < 0.7 ? 0.8f : 0; }
	FACE.open = clampf(ease(FACE.open, want, 16, dt), 0, 1);
	FACE.brow = ease(FACE.brow, brow, 8, dt);
	FACE.chew = chew * sinf(t * W(8.5f));
	FACE.lookx = clampf(lx * 1.4f + 0.45f, -1, 1); FACE.looky = clampf(ly * 1.3f + 0.1f, -1, 1);
	float bl = fmodf(t + 1.3f, ss_loop > 0 ? (float)ss_loop : 4.7f); FACE.blink = bl < 0.16f && idle > 0 ? sinf(bl / 0.16f * (float)M_PI) : 0;
	face_paint(out->face);
	int shell = mat(T_plastic, v3(1.0f, 0.95f, 0.85f), 0, 0.03f, 0.2f, 0), scr = mat(NULL, v3(1.25f, 1.25f, 1.25f), 0.9f, 0.05f, 0.3f, 0), dk = mat(T_metal, v3(0.8f, 0.1f, 0.1f), 0.4f, 0, 0, 0), crate = mat(T_wood, v3(1.2f, 1.2f, 1.2f), 0, 0, 0, 0);
	float gulp = (in->mode == SS_TASTE || in->mode == SS_BUILD) ? 0.018f * sinf(t * W(8.5f)) * idle * (in->mode == SS_TASTE ? 1.6f : 1) : 0;
	F m = roty(scl(at(r, -1.40f, 0, 0.55f), 1.32f, 1.32f, 1.32f), 17);
	box(roty(at(m, 0, 0.17f, 0), -3), 0.62f, 0.17f, 0.5f, crate, 0.8f);
	F mm = rotz(at(m, 0, 0.34f, 0), 1.2f * sinf(t * W(0.8f)) * idle + 120 * gulp);
	monitor(scl(rotx(mm, -5 * in->hover - 3 * FACE.brow), 1 + gulp, 1 - gulp, 1), shell, scr, dk);

	// The squad: three hang about, nod along and cheer. While the game is being built small ones march round the crate, more and more of them.
	Squad s = squad_mats();
	crowd = ease(crowd, in->mode == SS_BUILD ? 1 : 0, 2.5f, dt);
	static const float hx[3] = { -2.72f, -0.05f, 0.42f }, hz[3] = { -0.35f, -0.45f, -2.3f }, hy[3] = { 22, 4, -6 };
	for (int i = 0; i < 3; i++) {
		float hop = cheer * 0.16f * fabsf(sinf(t * W(5) + i)) * idle, nod = crowd * idle * powf(fabsf(sinf(t * W(4.2f))), 2);
		Pose ps = { 0, cheer * (0.75f + 0.25f * sinf(t * W(5) + i) * idle), 7 * sinf(t * W(0.6f) + i * 2) * idle, 5 * sinf(t * W(0.45f) + i * 1.7f) * idle + 9 * cheer * sinf(t * W(5) + i) * idle, 0.12f + 0.12f * sinf(t * W(1.6f) + i * 1.4f) * idle + 0.45f * nod };
		agent(roty(scl(at(r, hx[i], hop, hz[i]), 0.90f, 0.90f, 0.90f), hy[i]), s, ps, look);
	}
	march += (float)fmin(in->dt, 0.1) * 0.62f * (in->calm ? 0.35f : 1);
	if (ss_loop > 0) march = (float)(fmod(t / ss_loop, 1) * 3) * 2 * (float)M_PI / 9; // everybody ends up where somebody else began
	enum { SMALL = 9 };
	for (int i = 0; i < SMALL && crowd > 0.01f; i++) {
		float up = smooth(0, 1, (in->progress * 1.15f - (i - 1) / (float)SMALL) * 12) * crowd;
		if (ss_loop > 0) up = 1;
		if (up <= 0.01f) continue;
		float a = -march + i * 2 * (float)M_PI / SMALL + 1.1f, step = sinf(a * 21), rx_ = 1.42f, rz_ = 1.22f;
		Pose ps = { 34 * step, 0, 0, 4 * step, 0 };
		F f = at(r, -1.40f + rx_ * cosf(a), 0.015f * fabsf(step) - (1 - up) * 0.85f, 0.62f + rz_ * sinf(a));
		agent(roty(scl(f, 0.40f, 0.40f, 0.40f), atan2f(rx_ * sinf(a), -rz_ * cosf(a)) * 180 / (float)M_PI), s, ps, look);
	}

	light(v3(-3.0f, 3.6f, 5.0f), v3(1.7f, 1.55f, 1.2f), 13, true);
	light(v3(3.8f, 1.2f, 3.0f), v3(2.4f, 0.15f, 1.5f), 11, true);
	light(v3(-4.2f, 1.0f, -1.5f), v3(0.1f, 1.0f, 1.3f), 5, false);
	float glow = 0.8f + 0.5f * FACE.open;
	if (FACE.brow > 0.1f) light(v3(-1.0f, 1.3f, 1.9f), v3(1.6f * glow, 0.1f, 0.05f), 3.6f, false);
	else light(v3(-1.0f, 1.0f, 1.9f), v3(0.25f, 1.3f * glow, 0.35f), 3.6f, false);
	light(v3(0.4f, 2.6f, -4.6f), v3(1.0f, 1.5f, 0.3f), 8, false);

	int solid = nT;
	for (int i = 0; i < nC; i++) {
		SSTri *a = tri(FACES[i].p[0], FACES[i].p[1], FACES[i].p[2], 0, 1, 1, 1, 1, 0, FACES[i].m); if (a) a->cap = FACES[i].c;
		a = tri(FACES[i].p[0], FACES[i].p[2], FACES[i].p[3], 0, 1, 1, 0, 0, 0, FACES[i].m); if (a) a->cap = FACES[i].c;
	}
	float in_ = in->calm ? 0 : 1 - smooth(0, 0.5f, t);
	SSView v = { { cam.o.x, cam.o.y, cam.o.z, tanf_ }, { cam.x.x, cam.x.y, cam.x.z, 0 }, { cam.y.x, cam.y.y, cam.y.z, 0 }, { cam.z.x, cam.z.y, cam.z.z, 0 },
		{ 0.26f, 0.20f, 0.32f, 1 }, { 0.015f, 0, 0.03f, 26 }, in->w, in->h, nL, solid, offset_of(T_sky), T_sky->w, T_sky->h, 12, { 0, 0, 0, in_ } };
	*out->view = v;
	out->count = nT;
	first = false;
}

// A texture as a picture, for the panels.
CGImageRef ss_image(const char *name, int zoom, float k) {
	Img *t = !strcmp(name, "micro") ? T_micro : !strcmp(name, "rust") ? T_rust : !strcmp(name, "flesh") ? T_flesh : !strcmp(name, "slime") ? T_slime : !strcmp(name, "wood") ? T_wood : T_marble;
	int W = t->w * zoom, H = t->h * zoom;
	uint32_t *b = malloc(4 * W * H);
	for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) b[y * W + x] = rgba(mul(*P(t, x / zoom, y / zoom), k));
	CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef cx = CGBitmapContextCreate(b, W, H, 8, W * 4, cs, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
	CGImageRef r = CGBitmapContextCreateImage(cx);
	CGContextRelease(cx); CGColorSpaceRelease(cs); free(b);
	return r;
}
