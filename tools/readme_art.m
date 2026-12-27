// Draws the pictures of README.md into assets/art/.
//
//   clang -O2 -fno-objc-arc -framework Foundation -framework CoreGraphics -framework CoreText \
//         -framework ImageIO tools/readme_art.m -o /tmp/readme_art && /tmp/readme_art assets/art
//
// A second argument draws one picture only: banner, tiles, chart, settings, divider or textures.
// tools/make_loops.sh makes the moving versions.
//
// A small ray tracer with crude models, low resolution textures made up from noise and few
// colours. Models and textures are all generated here; nothing is taken from the game.

#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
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

// ------------------------------------------------------------------ loops

// In a loop everything moves in whole cycles of it, so that the last frame leads back to the first.
static bool ANIM;
static float PH; // where in the loop, 0..1
static float osc(float cycles, float off, float amp) { return ANIM ? amp * sinf(2 * (float)M_PI * (cycles * PH + off)) : 0; }
static float glance(float off, float amp) { return ANIM ? amp * tanhf(3 * sinf(2 * (float)M_PI * (PH + off))) : 0; } // looks one way, then the other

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
	// k-means palette; in a loop the first one is kept, or the colours would flicker
	static struct { Paint f; V pal[40]; } kept[8]; static int nKept;
	int have = -1;
	for (int i = 0; ANIM && i < nKept; i++) if (kept[i].f == f) have = i;
	V *pal = malloc(sizeof(V) * n), *acc = malloc(sizeof(V) * n);
	int *cnt = malloc(sizeof(int) * n);
	for (int i = 0; i < n; i++) pal[i] = have >= 0 ? kept[have].pal[i] : t->px[(int)(h2(i, 5, 99) * w * h)];
	for (int it = 0; it < 14 && have < 0; it++) {
		for (int i = 0; i < n; i++) { acc[i] = v3(0, 0, 0); cnt[i] = 0; }
		for (int k = 0; k < w * h; k++) {
			int b = 0; float bd = 1e9;
			for (int i = 0; i < n; i++) { V d = sub(t->px[k], pal[i]); float q = dot(d, d); if (q < bd) { bd = q; b = i; } }
			acc[b] = add(acc[b], t->px[k]); cnt[b]++;
		}
		for (int i = 0; i < n; i++) if (cnt[i]) pal[i] = mul(acc[i], 1.f / cnt[i]);
	}
	if (ANIM && have < 0 && nKept < 8 && n <= 40) { kept[nKept].f = f; for (int i = 0; i < n; i++) kept[nKept].pal[i] = pal[i]; nKept++; }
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
	float rib = 0.5f + 0.5f * sinf(along * (float)M_PI + (ANIM ? 4 * (float)M_PI * PH : 0));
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
static struct { float open, lookx, looky, blink, brow, chew; } FACE = { 0, 0, 0, 0, 0, 0 };

static V p_face_live(float u, float v, float *h) {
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

static V p_face(float u, float v, float *h) { // what looks out of the monitor
	if (ANIM) return p_face_live(u, v, h);
	float x = u * 2 - 1, y = v * 2 - 1;
	float n = fbm(u * 8, v * 8, 111, 4, 0);
	float d = ell(x, y, 0, 0.0f, 0.74f, 0.93f);
	float H = d < 1 ? sqrtf(1 - d * d) * 2.6f : 0;
	for (int s = -1; s <= 1; s += 2) {
		float e = ell(x, y, s * 0.31f, -0.22f, 0.21f, 0.15f);
		H -= 1.5f * smooth(1.25f, 0.55f, e);
		H += 0.9f * smooth(0.62f, 0.2f, e);
		H += 0.5f * smooth(1, 0.3f, ell(x, y, s * 0.45f, 0.18f, 0.2f, 0.16f));
	}
	H += 1.5f * smooth(1.0f, 0.1f, ell(x, y, 0, 0.06f, 0.15f, 0.26f));
	float my = y - 0.47f - 0.16f * x * x * -2.2f; // a wide grin
	float m = fmaxf(fabsf(x) / 0.50f, fabsf(my) / 0.13f);
	V c = GRAD(0.15f + 0.25f * n + 0.28f * fmaxf(0, H), 0x021206, 0x0e4a1c, 0x2aa03a, 0x9cf050, 0xf4ffb0);
	if (d >= 1) { c = mul(hex(0x0a2a3a), 0.5f + n); H = 0; }
	else if (m < 1) {
		float tx = x * 9; float fx = tx - floorf(tx);
		c = mul(hex(0xf0ecc0), 0.75f + 0.4f * n);
		if (fx < 0.13f || fabsf(my) < 0.014f) c = hex(0x140604);
		if (m > 0.93f) c = hex(0x7a1018);
		H = 1.2f + 0.5f * sinf(fx * (float)M_PI);
	}
	for (int s = -1; s <= 1; s += 2) {
		float e = ell(x, y, s * 0.31f, -0.22f, 0.12f, 0.10f), q = ell(x, y, s * 0.31f + 0.02f, -0.2f, 0.035f, 0.035f);
		if (e < 1) c = hex(0xfff8d8);
		if (q < 1) c = hex(0xc00000);
	}
	*h = H * 2.2f;
	return c;
}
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

static Img *T_cobble, *T_blocks, *T_flesh, *T_die, *T_wall, *T_micro, *T_sky, *T_wood, *T_eye, *T_face, *T_suit, *T_cloth, *T_metal, *T_plastic, *T_chrome, *T_slime, *T_marble, *T_rust, *T_micro0;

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
	T_face = tex(80, 72, p_face, 0.55f, 18, 0.12f);
	T_suit = tex(64, 64, p_suit, 0, 14, 0.06f);
	T_cloth = tex(64, 64, p_cloth, 0, 8, 0.06f);
	T_metal = tex(32, 32, p_metal, 0, 6, 0.10f);
	T_plastic = tex(64, 64, p_plastic, 1.0f, 14, 0.12f);
	T_chrome = tex(4, 4, p_chrome, 0, 1, 0);
	T_slime = tex(96, 96, p_slime, 1.2f, 14, 0.14f);
	T_marble = tex(96, 96, p_marble, 0, 14, 0.18f);
	T_rust = tex(96, 96, p_rust, 1.4f, 16, 0.14f);
}

// ------------------------------------------------------------------ scene

typedef struct {
	Img *t;
	V tint;
	float glow; // shows its own colour, unlit
	float mirror; // share of the reflection
	float spec;
	bool smooth;
} Mat;
typedef struct { V a, b, c, n, na, nb, nc; float u[3], v[3]; int m; } Tri;
typedef struct { // the flat face of an extruded letter: a plane with a stencil
	V o, x, y, n; float w, h; int mw, mh; float *dist; int m; float bevel; float u0, v0, us, vs;
} Cap;
typedef struct { V lo, hi; int left, first, count; } Node;

#define MAXT 60000
static Tri *TR; static int nT; static int *IDX; static Node *ND; static int nN;
static Mat MT[64]; static int nM; static Cap CP[128]; static int nC;
typedef struct { V p, c; float r; bool shadow; } Light;
static Light LT[8]; static int nL;
static V AMB, FOG; static float FOGD; static bool SKY; static F CAM; static float FOV;

static void reset(void) {
	if (!TR) { TR = malloc(sizeof(Tri) * MAXT); IDX = malloc(sizeof(int) * MAXT); ND = malloc(sizeof(Node) * MAXT * 2); }
	nT = nM = nC = nL = 0; SKY = false; AMB = v3(0.2f, 0.2f, 0.2f); FOG = v3(0, 0, 0); FOGD = 1e9;
}
static int mat(Img *t, V tint, float glow, float mirror, float spec, bool sm) { Mat m = { t, tint, glow, mirror, spec, sm }; MT[nM] = m; return nM++; }
static void light(V p, V c, float r, bool sh) { Light l = { p, c, r, sh }; LT[nL++] = l; }

static void tri(V a, V b, V c, float ua, float va, float ub, float vb, float uc, float vc, int m) {
	if (nT >= MAXT) return;
	Tri t = { a, b, c };
	t.n = norm(cross(sub(b, a), sub(c, a)));
	t.na = t.nb = t.nc = t.n;
	t.u[0] = ua; t.u[1] = ub; t.u[2] = uc; t.v[0] = va; t.v[1] = vb; t.v[2] = vc; t.m = m;
	TR[nT++] = t;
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
				int s = nT;
				tri(fp(f, p[A].x * r, p[A].y * r, p[A].z * r), fp(f, p[C].x * r, p[C].y * r, p[C].z * r), fp(f, p[B].x * r, p[B].y * r, p[B].z * r),
						uu[A], vv[A], uu[C], vv[C], uu[B], vv[B], m);
				if (nT > s) { TR[s].na = norm(fd(f, p[A])); TR[s].nb = norm(fd(f, p[C])); TR[s].nc = norm(fd(f, p[B])); }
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
// Adds one letter: 1 unit high capitals, depth d behind z = 0 of the frame. Returns its advance.
static float letter(F f, NSString *face, unichar ch, float depth, float bevel, int mface, int mside, float uoff, float texscale) {
	CTFontRef ft = font(face, 100);
	float unit = 1.f / CTFontGetCapHeight(ft);
	CGGlyph g; CTFontGetGlyphsForCharacters(ft, &ch, &g, 1);
	CGSize a; CTFontGetAdvancesForGlyphs(ft, kCTFontOrientationDefault, &g, &a, 1);
	CGPathRef path = CTFontCreatePathForGlyph(ft, g, NULL);
	if (path) {
		static Flat fl; memset(&fl, 0, sizeof(fl)); fl.steps = 4;
		CGPathApply(path, &fl, flat_cb);
		fl.start[fl.ns] = fl.n;
		CGMutablePathRef poly = CGPathCreateMutable();
		float run = 0;
		for (int s = 0; s < fl.ns; s++) {
			int b = fl.start[s], e = fl.start[s + 1];
			for (int i = b; i < e; i++) {
				if (i == b) CGPathMoveToPoint(poly, NULL, fl.p[i].x, fl.p[i].y); else CGPathAddLineToPoint(poly, NULL, fl.p[i].x, fl.p[i].y);
				CGPoint p = fl.p[i], q = fl.p[i + 1 < e ? i + 1 : b];
				float l = hypotf(q.x - p.x, q.y - p.y) * unit;
				if (l < 1e-5f) continue;
				quad(fp(f, p.x * unit, p.y * unit, 0), fp(f, q.x * unit, q.y * unit, 0), fp(f, q.x * unit, q.y * unit, -depth), fp(f, p.x * unit, p.y * unit, -depth),
						run * texscale, 0, (run + l) * texscale, depth * texscale, mside);
				run += l;
			}
			CGPathCloseSubpath(poly);
		}
		CGRect r = CGRectInset(CGPathGetBoundingBox(poly), -2, -2);
		int W = 256, Hh = (int)(256 * r.size.height / r.size.width); if (Hh > 512) Hh = 512;
		uint8_t *buf = calloc(W * Hh, 1);
		CGColorSpaceRef gs = CGColorSpaceCreateDeviceGray();
		CGContextRef cx = CGBitmapContextCreate(buf, W, Hh, 8, W, gs, kCGImageAlphaNone);
		CGContextScaleCTM(cx, W / r.size.width, Hh / r.size.height);
		CGContextTranslateCTM(cx, -r.origin.x, -r.origin.y);
		CGContextSetGrayFillColor(cx, 1, 1);
		CGContextAddPath(cx, poly);
		CGContextFillPath(cx);
		// distance to the outline inside the letter, for the bevel
		float *D = malloc(sizeof(float) * W * Hh);
		float ppu = W / (r.size.width * unit); // pixels per unit
		int R = (int)ceilf(bevel * ppu) + 2;
		for (int y = 0; y < Hh; y++)
			for (int x = 0; x < W; x++) {
				if (buf[y * W + x] < 128) { D[y * W + x] = -1; continue; }
				float best = R;
				for (int j = -R; j <= R; j++) for (int i = -R; i <= R; i++) {
					int X = x + i, Y = y + j;
					if (X < 0 || Y < 0 || X >= W || Y >= Hh || buf[Y * W + X] < 128) { float q = hypotf(i, j); if (q < best) best = q; }
				}
				D[y * W + x] = best / ppu;
			}
		// CoreGraphics rows run from the top of the picture; row 0 is the highest y
		Cap c;
		c.x = mul(f.x, r.size.width * unit); c.y = mul(f.y, r.size.height * unit);
		c.o = fp(f, r.origin.x * unit, r.origin.y * unit, 0);
		c.n = norm(cross(f.x, f.y)); c.w = len(c.x); c.h = len(c.y); c.mw = W; c.mh = Hh; c.dist = D; c.m = mface; c.bevel = bevel;
		c.u0 = uoff + r.origin.x * unit * texscale; c.v0 = r.origin.y * unit * texscale; c.us = r.size.width * unit * texscale; c.vs = r.size.height * unit * texscale;
		CP[nC++] = c;
		CGContextRelease(cx); CGColorSpaceRelease(gs); free(buf); CGPathRelease(poly); CGPathRelease(path);
	}
	CFRelease(ft);
	return a.width * unit;
}
static float word_width(NSString *face, NSString *s, float track) {
	CTFontRef ft = font(face, 100); float unit = 1.f / CTFontGetCapHeight(ft), w = 0;
	for (NSUInteger i = 0; i < s.length; i++) { unichar ch = [s characterAtIndex:i]; CGGlyph g; CTFontGetGlyphsForCharacters(ft, &ch, &g, 1); CGSize a; CTFontGetAdvancesForGlyphs(ft, kCTFontOrientationDefault, &g, &a, 1); w += a.width * unit + track; }
	CFRelease(ft); return w - track;
}
// A word centred on the frame. jig: how far letters are tipped at random, in degrees.
static void word(F f, NSString *face, NSString *s, float track, float depth, float bevel, int mface, int mside, float jig, int seed, float texscale) {
	float x = -word_width(face, s, track) / 2;
	for (NSUInteger i = 0; i < s.length; i++) {
		F g = at(f, x, 0, 0);
		float half = 0.35f;
		g = at(roty(rotz(at(g, half, 0.5f, 0), jig * (h2(i, 1, seed) - 0.5f)), 2.2f * jig * (h2(i, 2, seed) - 0.5f)), -half, -0.5f, 0);
		g = at(g, 0, jig * 0.006f * (h2(i, 3, seed) - 0.5f), 0);
		if (ANIM) g = at(roty(rotz(at(g, half, 0.5f + osc(1, -0.09f * i, 0.035f), 0), osc(1, 0.11f * i, 2.6f)), osc(1, 0.13f * i + 0.2f, 6)), -half, -0.5f, 0);
		x += letter(g, face, [s characterAtIndex:i], depth, bevel, mface, mside, x * texscale, texscale) + track;
	}
}

// ---- tracing

static int cmp_axis;
static int cmp_tri(const void *a, const void *b) {
	Tri *p = &TR[*(int *)a], *q = &TR[*(int *)b];
	float m = ((float *)&p->a)[cmp_axis] + ((float *)&p->b)[cmp_axis] + ((float *)&p->c)[cmp_axis], n = ((float *)&q->a)[cmp_axis] + ((float *)&q->b)[cmp_axis] + ((float *)&q->c)[cmp_axis];
	return m < n ? -1 : m > n;
}
static int build(int first, int count) {
	int me = nN++;
	V lo = v3(1e9, 1e9, 1e9), hi = v3(-1e9, -1e9, -1e9);
	for (int i = first; i < first + count; i++) { V *q = &TR[IDX[i]].a; for (int k = 0; k < 3; k++) { lo = v3(fminf(lo.x, q[k].x), fminf(lo.y, q[k].y), fminf(lo.z, q[k].z)); hi = v3(fmaxf(hi.x, q[k].x), fmaxf(hi.y, q[k].y), fmaxf(hi.z, q[k].z)); } }
	Node n = { lo, hi, -1, first, count };
	if (count > 4) {
		V e = sub(hi, lo);
		cmp_axis = e.x > e.y ? (e.x > e.z ? 0 : 2) : (e.y > e.z ? 1 : 2);
		qsort(IDX + first, count, sizeof(int), cmp_tri);
		int h = count / 2;
		build(first, h);
		n.left = build(first + h, count - h); // the first child is always me + 1
	}
	ND[me] = n;
	return me;
}
static void ready(void) { for (int i = 0; i < nT; i++) IDX[i] = i; nN = 0; build(0, nT); }

typedef struct { float t, u, v; V n, gn; int m; } Hit;
static bool boxhit(const Node *n, V o, V i, float tmax) {
	float a = (n->lo.x - o.x) * i.x, b = (n->hi.x - o.x) * i.x, lo = fminf(a, b), hi = fmaxf(a, b);
	a = (n->lo.y - o.y) * i.y; b = (n->hi.y - o.y) * i.y; lo = fmaxf(lo, fminf(a, b)); hi = fminf(hi, fmaxf(a, b));
	a = (n->lo.z - o.z) * i.z; b = (n->hi.z - o.z) * i.z; lo = fmaxf(lo, fminf(a, b)); hi = fminf(hi, fmaxf(a, b));
	return hi >= fmaxf(lo, 0) - 1e-5f && lo < tmax;
}
static bool trace(V o, V d, float tmax, Hit *h, bool any) {
	bool found = false; h->t = tmax;
	V inv = v3(1 / (fabsf(d.x) < 1e-9f ? 1e-9f : d.x), 1 / (fabsf(d.y) < 1e-9f ? 1e-9f : d.y), 1 / (fabsf(d.z) < 1e-9f ? 1e-9f : d.z));
	int st[64], sp = 0; st[sp++] = 0;
	while (sp) {
		int ni = st[--sp]; const Node *n = &ND[ni];
		if (!boxhit(n, o, inv, h->t)) continue;
		if (n->left >= 0) { st[sp++] = n->left; st[sp++] = ni + 1; continue; }
		for (int i = n->first; i < n->first + n->count; i++) {
			const Tri *t = &TR[IDX[i]];
			V e1 = sub(t->b, t->a), e2 = sub(t->c, t->a), p = cross(d, e2);
			float det = dot(e1, p); if (fabsf(det) < 1e-12f) continue;
			float id = 1 / det; V s = sub(o, t->a); float u = dot(s, p) * id; if (u < 0 || u > 1) continue;
			V q = cross(s, e1); float v = dot(d, q) * id; if (v < 0 || u + v > 1) continue;
			float tt = dot(e2, q) * id; if (tt < 1e-4f || tt >= h->t) continue;
			found = true; h->t = tt; if (any) return true;
			float w = 1 - u - v;
			h->u = w * t->u[0] + u * t->u[1] + v * t->u[2]; h->v = w * t->v[0] + u * t->v[1] + v * t->v[2];
			h->gn = t->n; h->m = t->m;
			h->n = MT[t->m].smooth ? norm(add(mul(t->na, w), add(mul(t->nb, u), mul(t->nc, v)))) : t->n;
		}
	}
	for (int i = 0; i < nC; i++) {
		const Cap *c = &CP[i];
		float dn = dot(d, c->n); if (fabsf(dn) < 1e-9f) continue;
		float tt = dot(sub(c->o, o), c->n) / dn; if (tt < 1e-4f || tt >= h->t) continue;
		V p = sub(add(o, mul(d, tt)), c->o);
		float a = dot(p, c->x) / (c->w * c->w), b = dot(p, c->y) / (c->h * c->h);
		if (a < 0 || b < 0 || a >= 1 || b >= 1) continue;
		int X = (int)(a * c->mw), Y = c->mh - 1 - (int)(b * c->mh);
		float D = c->dist[Y * c->mw + X]; if (D < 0) continue;
		found = true; h->t = tt; if (any) return true;
		h->u = c->u0 + a * c->us; h->v = -(c->v0 + b * c->vs); h->m = c->m; h->gn = h->n = c->n;
		if (D < c->bevel) {
			int x0 = X > 1 ? X - 2 : X, x1 = X < c->mw - 2 ? X + 2 : X, y0 = Y > 1 ? Y - 2 : Y, y1 = Y < c->mh - 2 ? Y + 2 : Y;
			float gx = fmaxf(0, c->dist[Y * c->mw + x1]) - fmaxf(0, c->dist[Y * c->mw + x0]), gy = fmaxf(0, c->dist[y0 * c->mw + X]) - fmaxf(0, c->dist[y1 * c->mw + X]);
			float l = hypotf(gx, gy);
			if (l > 1e-6f) h->n = norm(sub(c->n, add(mul(mul(c->x, 1 / c->w), 0.95f * gx / l), mul(mul(c->y, 1 / c->h), 0.95f * gy / l))));
		}
	}
	return found;
}
static V sample(const Img *t, float u, float v) {
	int x = (int)floorf(u * t->w), y = (int)floorf(v * t->h);
	return t->px[wrapi(y, t->h) * t->w + wrapi(x, t->w)];
}
static V sky(V d) {
	if (!SKY) return FOG;
	return sample(T_sky, atan2f(d.x, -d.z) / (2 * M_PI) * 2 + 0.5f, clampf(0.80f - d.y * 0.95f, 0, 0.999f));
}
static V shade(V o, V d, int depth) {
	Hit h;
	if (!trace(o, d, 1e6f, &h, false)) return sky(d);
	const Mat *m = &MT[h.m];
	if (dot(h.gn, d) > 0) h.gn = mul(h.gn, -1);
	if (dot(h.n, d) > 0) h.n = mul(h.n, -1);
	V p = add(o, mul(d, h.t)), q = add(p, mul(h.gn, 2e-3f)), base = had(sample(m->t, h.u, h.v), m->tint), sum = AMB, sp = v3(0, 0, 0);
	V r = sub(d, mul(h.n, 2 * dot(d, h.n)));
	for (int i = 0; i < nL; i++) {
		V l = sub(LT[i].p, q); float dist = len(l); l = mul(l, 1 / dist);
		float nl = dot(h.n, l); if (nl <= 0) continue;
		float at_ = fmaxf(0, 1 - dist / LT[i].r); if (at_ <= 0) continue;
		Hit s; if (LT[i].shadow && trace(q, l, dist, &s, true)) continue;
		sum = add(sum, mul(LT[i].c, nl * at_));
		if (m->spec > 0) sp = add(sp, mul(LT[i].c, m->spec * at_ * powf(fmaxf(0, dot(r, l)), 24)));
	}
	V c = add(had(base, lerpv(sum, v3(1, 1, 1), m->glow)), sp);
	if (m->mirror > 0 && depth < 3) {
		float fr = m->mirror + (1 - m->mirror) * 0.6f * powf(1 - fabsf(dot(d, h.n)), 4);
		c = lerpv(c, had(shade(q, r, depth + 1), lerpv(v3(1, 1, 1), base, m->t == T_chrome ? 0 : 0.4f)), fr);
	}
	return lerpv(FOG, c, expf(-h.t / FOGD));
}
static void render(Img *im, int x0, int y0, int w, int h) {
	ready();
	dispatch_apply(h, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t y) {
		for (int x = 0; x < w; x++) {
			float k = tanf(FOV * M_PI / 360), sx = ((x + 0.5f) / w * 2 - 1) * k * w / h, sy = (1 - (y + 0.5f) / h * 2) * k;
			*P(im, x0 + x, y0 + (int)y) = shade(CAM.o, norm(add(mul(CAM.x, sx), sub(mul(CAM.y, sy), CAM.z))), 0);
		}
	});
}
static F look(V from, V to, float roll) {
	F f; f.o = from; f.z = norm(sub(from, to)); f.x = norm(cross(v3(0, 1, 0), f.z)); f.y = cross(f.z, f.x);
	return rotz(f, roll);
}

// ------------------------------------------------------------------ flat drawing

static void fill(Img *im, int x, int y, int w, int h, V c, float a) {
	for (int j = y; j < y + h; j++) for (int i = x; i < x + w; i++) if (i >= 0 && j >= 0 && i < im->w && j < im->h) *P(im, i, j) = lerpv(*P(im, i, j), c, a);
}
static void tile(Img *im, Img *t, int x, int y, int w, int h, int zoom, V tint) {
	for (int j = 0; j < h; j++) for (int i = 0; i < w; i++) *P(im, x + i, y + j) = had(t->px[((j / zoom) % t->h) * t->w + (i / zoom) % t->w], tint);
}
static void border(Img *im, int x, int y, int w, int h, V hi, V lo, int n) {
	for (int k = 0; k < n; k++) { fill(im, x + k, y + k, w - 2 * k, 1, hi, 1); fill(im, x + k, y + k, 1, h - 2 * k, hi, 1); fill(im, x + k, y + h - 1 - k, w - 2 * k, 1, lo, 1); fill(im, x + w - 1 - k, y + k, 1, h - 2 * k, lo, 1); }
}
// Text; y is the baseline. align: 0 left, 1 centre, 2 right. Returns the width.
static int text(Img *im, NSString *face, float size, NSString *s, float x, float y, V c, int align, V shadow, int so) {
	CTFontRef ft = font(face, size);
	NSDictionary *at_ = @{ (id)kCTFontAttributeName : (id)ft, (id)kCTForegroundColorFromContextAttributeName : @YES };
	NSAttributedString *as = [[NSAttributedString alloc] initWithString:s attributes:at_];
	CTLineRef ln = CTLineCreateWithAttributedString((CFAttributedStringRef)as);
	float w = CTLineGetTypographicBounds(ln, NULL, NULL, NULL);
	if (align == 1) x -= w / 2; else if (align == 2) x -= w;
	uint8_t *buf = calloc(im->w * im->h, 1);
	CGColorSpaceRef gs = CGColorSpaceCreateDeviceGray();
	CGContextRef cx = CGBitmapContextCreate(buf, im->w, im->h, 8, im->w, gs, kCGImageAlphaNone);
	CGContextSetGrayFillColor(cx, 1, 1);
	CGContextSetTextPosition(cx, x, im->h - y);
	CTLineDraw(ln, cx);
	for (int pass = so ? 0 : 1; pass < 2; pass++)
		for (int j = 0; j < im->h; j++) for (int i = 0; i < im->w; i++) {
			int o = pass ? 0 : so; if (i < o || j < o) continue;
			float a = buf[(j - o) * im->w + i - o] / 255.f;
			if (a > 0) *P(im, i, j) = lerpv(*P(im, i, j), pass ? c : shadow, a);
		}
	free(buf); CGContextRelease(cx); CGColorSpaceRelease(gs); CFRelease(ln); CFRelease(ft); [as release];
	return (int)w;
}
static void copy(Img *d, Img *s, int x, int y) { for (int j = 0; j < s->h; j++) for (int i = 0; i < s->w; i++) if (x + i >= 0 && y + j >= 0 && x + i < d->w && y + j < d->h) *P(d, x + i, y + j) = *P(s, i, j); }

// Few levels per channel, ordered dither, enlarged without smoothing.
static void save(Img *im, NSString *dir, NSString *name, int zoom, int levels) {
	int W = im->w * zoom, H = im->h * zoom;
	uint8_t *b = malloc(W * H * 4);
	for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
		V c = *P(im, x / zoom, y / zoom); float o = bay(x / zoom, y / zoom);
		for (int k = 0; k < 3; k++) { float v = clampf(((float *)&c)[k], 0, 1) * (levels - 1); b[(y * W + x) * 4 + k] = (uint8_t)(clampf(roundf(v + o * 0.95f), 0, levels - 1) * 255 / (levels - 1)); }
		b[(y * W + x) * 4 + 3] = 255;
	}
	CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef cx = CGBitmapContextCreate(b, W, H, 8, W * 4, cs, kCGImageAlphaNoneSkipLast);
	CGImageRef im_ = CGBitmapContextCreateImage(cx);
	NSString *path = [dir stringByAppendingPathComponent:name];
	CGImageDestinationRef dst = CGImageDestinationCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], CFSTR("public.png"), 1, NULL);
	CGImageDestinationAddImage(dst, im_, NULL); CGImageDestinationFinalize(dst);
	printf("%s %dx%d %lld KB\n", name.UTF8String, W, H, [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil].fileSize / 1024);
	CFRelease(dst); CGImageRelease(im_); CGContextRelease(cx); CGColorSpaceRelease(cs); free(b);
}

// ------------------------------------------------------------------ models

typedef struct { int cloth, suit, skin, chip, die, pin, eye, shoe; } Squad;
static Squad squad_mats(void) {
	Squad s;
	s.cloth = mat(T_cloth, v3(1, 1, 1), 0, 0, 0, false);
	s.suit = mat(T_suit, v3(1, 1, 1), 0, 0, 0, false);
	s.skin = mat(T_flesh, v3(1, 1, 1), 0, 0, 0.2f, false);
	s.chip = mat(T_metal, v3(0.13f, 0.13f, 0.16f), 0, 0.06f, 0.5f, false);
	s.die = mat(T_die, v3(1.3f, 1.3f, 1.3f), 0.35f, 0.1f, 0.4f, false);
	s.pin = mat(T_metal, v3(1.2f, 1.1f, 0.8f), 0, 0.25f, 0.8f, false);
	s.eye = mat(T_eye, v3(1.2f, 1.2f, 1.2f), 0.15f, 0.05f, 0.9f, true);
	s.shoe = mat(T_metal, v3(0.15f, 0.08f, 0.05f), 0, 0.1f, 0.6f, false);
	return s;
}
// A man in a suit with a chip for a head, about 1.9 high. swing: how far the limbs are out.
static float EYEYAW, EYEPITCH, TILT; // where the eye looks and how the head is held, in a loop
static void agent(F f, Squad s, float swing, float headyaw, int eyes) {
	for (int k = -1; k <= 1; k += 2) {
		F leg = rotx(at(f, k * 0.13f, 0.88f, 0), k * swing);
		taper(at(leg, 0, -0.46f, 0), 0.46f, 0.075f, 0.085f, 0.105f, 0.11f, s.cloth, 1.4f, -1);
		F shin = rotx(at(leg, 0, -0.46f, 0), ANIM ? (k * swing > 0 ? -0.3f : -1.1f) * k * swing : (k * swing > 0 ? -8 : 28));
		taper(at(shin, 0, -0.42f, 0), 0.42f, 0.06f, 0.07f, 0.075f, 0.085f, s.cloth, 1.4f, -1);
		taper(at(shin, 0, -0.48f, 0.06f), 0.08f, 0.065f, 0.16f, 0.05f, 0.09f, s.shoe, 1, -1);
		F arm = rotz(rotx(at(f, k * 0.30f, 1.40f, 0), -k * swing * 1.1f), k * 9);
		taper(at(arm, 0, -0.36f, 0), 0.38f, 0.055f, 0.06f, 0.075f, 0.08f, s.cloth, 1.4f, -1);
		F fore = rotx(at(arm, 0, -0.35f, 0), 38);
		taper(at(fore, 0, -0.30f, 0), 0.31f, 0.045f, 0.05f, 0.055f, 0.06f, s.cloth, 1.4f, -1);
		taper(at(fore, 0, -0.42f, 0), 0.13f, 0.035f, 0.05f, 0.04f, 0.035f, s.skin, 2, -1);
	}
	taper(at(f, 0, 0.84f, 0), 0.62f, 0.185f, 0.12f, 0.275f, 0.14f, s.cloth, 1.4f, s.suit);
	taper(at(f, 0, 1.45f, 0), 0.12f, 0.06f, 0.06f, 0.055f, 0.055f, s.skin, 2, -1);
	F h = rotz(roty(at(f, 0, 1.80f, 0.02f), headyaw), TILT);
	box(h, 0.25f, 0.27f, 0.055f, s.chip, 1);
	V a = fp(h, -0.16f, 0.17f, 0.057f), b = fp(h, 0.16f, 0.17f, 0.057f), c = fp(h, 0.16f, -0.17f, 0.057f), d = fp(h, -0.16f, -0.17f, 0.057f);
	quad(a, b, c, d, 0, 0, 1, 1, s.die);
	for (int k = -1; k <= 1; k += 2)
		for (int i = 0; i < 6; i++) {
			F p = at(h, k * 0.285f, 0.21f - i * 0.084f, 0);
			box(p, 0.042f, 0.014f, 0.022f, s.pin, 2);
			box(at(p, k * 0.036f, 0, -0.05f), 0.010f, 0.014f, 0.05f, s.pin, 2);
		}
	if (eyes == 1) ball(rotx(roty(at(h, 0, 0.02f, 0.075f), -headyaw * 0.6f + EYEYAW), EYEPITCH), 0.115f, 14, 12, s.eye, 1, 1);
	else for (int k = -1; k <= 1; k += 2) ball(roty(at(h, k * 0.095f, 0.05f, 0.065f), k * 8 - headyaw * 0.4f), 0.07f, 12, 10, s.eye, 1, 1);
}
// An old monitor with somebody in it.
static void monitor(F f, int shell, int screen, int dark) {
	taper(f, 0.10f, 0.42f, 0.36f, 0.30f, 0.26f, shell, 1.2f, -1);
	F b = at(f, 0, 0.10f, 0);
	taper(at(rotx(at(b, 0, 0.5f, -0.02f), -90), 0, 0, 0), 0.62f, 0.60f, 0.50f, 0.34f, 0.28f, shell, 1.2f, -1);
	for (int k = -1; k <= 1; k += 2) { box(at(b, k * 0.55f, 0.5f, 0.06f), 0.07f, 0.52f, 0.09f, shell, 1.2f); box(at(b, 0, 0.5f + k * 0.45f, 0.06f), 0.49f, 0.07f, 0.09f, shell, 1.2f); }
	quad(fp(b, -0.49f, 0.89f, 0.05f), fp(b, 0.49f, 0.89f, 0.05f), fp(b, 0.49f, 0.11f, 0.05f), fp(b, -0.49f, 0.11f, 0.05f), 0, 0, 1, 1, screen);
	for (int i = 0; i < 3; i++) box(at(b, 0.30f + i * 0.07f, 0.05f, 0.155f), 0.02f, 0.02f, 0.02f, dark, 1);
}

static const uint32_t RED = 0xff1408, GREEN_ = 0x58ff20, PALE = 0xd8e0b0;
#define SCRAWL @"Herculanum"

// ------------------------------------------------------------------ the pictures

static void banner(NSString *dir) {
	int W = 640, H = 300;
	Img *im = img_new(W, H, v3(0, 0, 0));
	reset();
	SKY = true; FOG = v3(0.015f, 0.0f, 0.03f); FOGD = 26; AMB = v3(0.26f, 0.20f, 0.32f);
	CAM = look(v3(0.10f, 1.00f, 5.6f), v3(0.0f, 1.36f, 0), -1.2f); FOV = 41;
	int floor_ = mat(T_cobble, v3(1.6f, 1.5f, 1.6f), 0, 0.40f, 0.5f, false), wall = mat(T_blocks, v3(1.5f, 1.4f, 1.4f), 0.05f, 0, 0, false), plaster = mat(T_wall, v3(1.5f, 1.3f, 1.5f), 0.05f, 0, 0, false);
	quad(v3(-14, 0, -14), v3(14, 0, -14), v3(14, 0, 7), v3(-14, 0, 7), 0, 0, 14, 10.5f, floor_);
	// ruins on both sides
	F r = frame0();
	box(roty(at(r, -5.0f, 0.8f, -4.5f), 24), 2.2f, 1.3f, 0.4f, wall, 0.42f);
	box(roty(at(r, 5.6f, 0.7f, -4.2f), -28), 2.3f, 1.2f, 0.4f, plaster, 0.42f);
	box(at(r, 0.2f, 0.2f, -8.5f), 4.0f, 0.75f, 0.4f, wall, 0.42f);
	taper(roty(at(r, 0.4f, 0, -9.5f), 40), 3.6f, 1.6f, 1.6f, 0.02f, 0.02f, plaster, 0.35f, -1);
	// the title
	int face = mat(T_rust, v3(1.8f, 1.8f, 1.8f), 0.24f, 0.10f, 1.3f, false), side = mat(T_marble, v3(0.85f, 0.45f, 0.75f), 0.10f, 0.04f, 0.5f, false);
	word(rotx(scl(at(r, 0.02f, 2.06f, 0.3f), 0.60f, 1.04f, 0.8f), -6), @"Rockwell-Bold", @"SILICON SQUAD", 0.04f, 0.55f, 0.07f, face, side, 9, 5, 0.42f);
	// the squad
	Squad s = squad_mats();
	F q = scl(r, 0.92f, 0.92f, 0.92f);
	static const float ax[3] = { 0.22f, 1.42f, 2.66f }, az[3] = { 0.70f, 1.10f, 0.75f }, ay[3] = { -8, -18, -28 }, as[3] = { 26, -24, 22 }, ah[3] = { 6, 10, 12 };
	for (int i = 0; i < 3; i++) { // in a loop they march on the spot
		EYEYAW = glance(0.13f + 0.3f * i, 24); EYEPITCH = osc(1, 0.4f * i, 9); TILT = osc(1, 0.27f * i, 5);
		float step = ANIM ? sinf(2 * (float)M_PI * (2 * PH + 0.21f * i)) : 1;
		agent(roty(at(q, ax[i], ANIM ? 0.03f * fabsf(step) : 0, az[i]), ay[i]), s, as[i] * step, ah[i] + osc(1, 0.5f + 0.23f * i, 7), 1);
	}
	EYEYAW = EYEPITCH = TILT = 0;
	// the machine
	int shell = mat(T_plastic, v3(1.0f, 0.95f, 0.85f), 0, 0.03f, 0.2f, false), scr = mat(T_face, v3(1.25f, 1.25f, 1.25f), 0.9f, 0.05f, 0.3f, false), dk = mat(T_metal, v3(0.8f, 0.1f, 0.1f), 0.4f, 0, 0, false);
	int crate = mat(T_wood, v3(1.2f, 1.2f, 1.2f), 0, 0, 0, false);
	box(roty(at(r, -1.80f, 0.20f, 0.65f), 22), 0.62f, 0.20f, 0.5f, crate, 0.8f);
	monitor(rotz(roty(at(r, -1.80f, 0.40f, 0.65f), 24), osc(1, 0, 1.4f)), shell, scr, dk);
	light(v3(-3.0f, 3.6f, 5.0f), v3(1.7f, 1.55f, 1.2f), 13, true);
	light(v3(3.8f, 1.2f, 3.0f), v3(2.4f, 0.15f, 1.5f), 11, true);
	light(v3(-4.2f, 1.0f, -1.5f), v3(0.1f, 1.0f, 1.3f), 5, false);
	light(v3(-1.2f, 0.9f, 1.9f), v3(0.25f, 1.3f, 0.35f), 3.6f, false);
	light(v3(0.4f, 2.6f, -4.6f), v3(1.0f, 1.5f, 0.3f), 8, false);
	render(im, 0, 0, W, H);
	for (int y = H - 64; y < H; y++) fill(im, 0, y, W, 1, v3(0.02f, 0, 0.01f), 0.70f * smooth(H - 64, H - 40, y));
	text(im, SCRAWL, 32, @"Cruelty Squad for Mac", 320, 272, hex(RED), 1, v3(0, 0, 0), 2);
	text(im, SCRAWL, 15, @"Native on Apple Silicon.  Unofficial.  Version 2.1", 320, 292, hex(PALE), 1, v3(0, 0, 0), 1);
	border(im, 0, 0, W, H, v3(0.55f, 0.45f, 0.25f), v3(0.12f, 0.08f, 0.05f), 2);
	save(im, dir, @"banner.png", 2, 12);
}

// One corner of a bad room with a word standing in it.
static void room(Img *im, int x, int w, int h, NSString *big, float sx, float yaw, Img *wall, Img *flr, Img *face, Img *side, V lamp, int what) {
	reset();
	FOG = v3(0, 0, 0); FOGD = 14; AMB = v3(0.42f, 0.38f, 0.44f);
	CAM = look(v3(0, 1.05f, 4.0f), v3(0, 0.52f, 0), yaw * 0.22f); FOV = 40;
	F r = frame0();
	int mw = mat(wall, v3(1.15f, 1.15f, 1.15f), 0.10f, 0, 0, false), mf = mat(flr, v3(1.2f, 1.2f, 1.2f), 0, 0.38f, 0.3f, false);
	quad(v3(-9, 0, -9), v3(9, 0, -9), v3(9, 0, 5), v3(-9, 0, 5), 0, 0, 9, 7, mf);
	quad(v3(-9, 4, -1.9f), v3(9, 4, -1.9f), v3(9, 0, -1.9f), v3(-9, 0, -1.9f), 0.2f, 0, 9.2f, 2, mw);
	SKY = what; // for the ball to show
	int a = mat(face, what ? v3(2.0f, 1.7f, 0.25f) : v3(1.8f, 1.8f, 1.8f), 0.28f, 0.08f, 1.2f, false), b = mat(side, v3(0.8f, 0.8f, 0.8f), 0.08f, 0, 0.4f, false);
	word(roty(scl(at(r, what ? -0.50f : 0, 0.46f, 0.1f), sx, 1.18f, 0.8f), yaw + osc(1, 0.003f * x, 6)), @"Rockwell-Bold", big, 0.04f, 0.5f, 0.07f, a, b, 8, 3 + x, 0.45f);
	if (what) {
		int c = mat(T_chrome, v3(1, 1, 1), 0, 0.92f, 1.2f, true);
		ball(at(r, 0.60f, 0.84f, 0.45f), 0.50f, 48, 32, c, 1, 1);
		Squad s = squad_mats();
		agent(roty(scl(at(r, 1.22f, -0.10f, 2.05f), 0.85f, 0.85f, 0.85f), 206), s, ANIM ? osc(2, 0, 30) : 24, 0, 1); // only the ball sees this one
	}
	light(v3(-2.0f, 2.8f, 3.2f), lamp, 12, true);
	light(v3(2.6f, 0.5f, 2.0f), v3(1.1f, 0.15f, 0.8f), 6, true);
	render(im, x, 0, w, h);
}
static void stats(NSString *dir) {
	int W = 640, H = 168, TW = 157, G = 4;
	Img *im = img_new(W, H, v3(0, 0, 0));
	struct { NSString *big; float sx, yaw; Img *w, *f, *a, *b; V l; NSString *t1, *t2; } q[4] = {
		{ @"19/19", 0.52f, 7, T_flesh, T_cobble, T_slime, T_rust, { 1.7f, 1.5f, 1.2f }, @"levels start", @"above 1000 fps" },
		{ @"6.5x", 0.70f, -11, T_marble, T_wood, T_rust, T_micro, { 1.5f, 1.6f, 1.3f }, @"the speed of a", @"plain recompile" },
		{ @"1135", 0.60f, 10, T_blocks, T_marble, T_marble, T_flesh, { 1.8f, 1.2f, 1.3f }, @"fps in the", @"slowest level" },
		{ @"RT", 0.60f, 10, T_wall, T_blocks, T_metal, T_rust, { 1.5f, 1.4f, 1.4f }, @"ray traced", @"reflections" },
	};
	for (int i = 0; i < 4; i++) {
		int x = i * (TW + G);
		room(im, x, TW, H, q[i].big, q[i].sx, q[i].yaw, q[i].w, q[i].f, q[i].a, q[i].b, q[i].l, i == 3);
		fill(im, x, H - 45, TW, 45, v3(0.03f, 0, 0), 0.80f);
		text(im, SCRAWL, 17, q[i].t1, x + TW / 2.f, H - 26, hex(RED), 1, v3(0, 0, 0), 1);
		text(im, SCRAWL, 17, q[i].t2, x + TW / 2.f, H - 9, hex(RED), 1, v3(0, 0, 0), 1);
		border(im, x, 0, TW, H, v3(0.55f, 0.45f, 0.25f), v3(0.12f, 0.08f, 0.05f), 2);
	}
	save(im, dir, @"tiles.png", 2, 12);
}

// The Windows game recompiled for the Mac as it is, and this version.
static const int OLD[19] = { 318, 304, 214, 231, 244, 211, 322, 203, 306, 371, 326, 357, 319, 328, 281, 227, 257, 283, 318 };
static const int NEW[19] = { 1734, 1612, 1149, 1546, 1527, 1135, 1993, 1475, 2841, 2996, 2347, 3138, 1693, 2362, 1523, 1890, 1668, 1749, 1967 };
static const uint32_t SER[2] = { 0x4f9e4c, 0xdcff5a }; // one hue, dark to light

static void mark(Img *im, int x, int y, int k) {
	V c = hex(SER[k]);
	if (k == 0) { fill(im, x - 3, y - 3, 7, 7, c, 1); fill(im, x - 1, y - 1, 3, 3, v3(0.04f, 0.02f, 0.03f), 1); }
	else for (int j = -4; j <= 4; j++) for (int i = -4; i <= 4; i++) if (abs(i) + abs(j) <= 4) *P(im, x + i, y + j) = c;
}
static void chart(NSString *dir) {
	int W = 640, X0 = 66, X1 = 574, Y0 = 92, R = 16, H = Y0 + 19 * R + 40;
	Img *im = img_new(W, H, v3(0, 0, 0));
	tile(im, T_micro, 0, 0, W, H, 2, v3(0.75f, 0.75f, 0.75f));
	if (ANIM) tile(im, T_micro0, 14, 14, W - 28, H - 28, 2, v3(0.75f, 0.75f, 0.75f));
	fill(im, 14, 14, W - 28, H - 28, v3(0.04f, 0.024f, 0.03f), 0.93f);
	border(im, 14, 14, W - 28, H - 28, v3(0.12f, 0.08f, 0.05f), v3(0.55f, 0.45f, 0.25f), 1);
	border(im, 0, 0, W, H, v3(0.55f, 0.45f, 0.25f), v3(0.12f, 0.08f, 0.05f), 2);
	text(im, SCRAWL, 22, @"Frames per second at the start of each level", 26, 40, hex(RED), 0, v3(0, 0, 0), 1);
	text(im, SCRAWL, 14, @"1280 x 720, vsync off, M5 Max, best of 3 runs", 27, 57, hex(0xa8a888), 0, v3(0, 0, 0), 0);
	int x = 32;
	NSString *nm[2] = { @"plain recompile", @"Silicon Squad" };
	for (int k = 0; k < 2; k++) { mark(im, x, 71, k); x += 10; x += text(im, SCRAWL, 15, nm[k], x, 76, hex(PALE), 0, v3(0, 0, 0), 0) + 24; }
	int B = Y0 + 19 * R;
#define FX(v) (X0 + (int)roundf((v) / 3300.f * (X1 - X0)))
	for (int t = 0; t <= 3000; t += 1000) {
		for (int y = Y0 - 4; y < B + 2; y++) if (t != 1000 || (y / 3) % 2 == 0) *P(im, FX(t), y) = t == 1000 ? hex(0xa8a888) : v3(0.22f, 0.16f, 0.17f);
		text(im, SCRAWL, 14, t == 3000 ? @"3000 fps" : [NSString stringWithFormat:@"%d", t], FX(t), B + 17, hex(0xa8a888), 1, v3(0, 0, 0), 0);
	}
	for (int i = 0; i < 19; i++) {
		int y = Y0 + i * R + R / 2;
		text(im, SCRAWL, 14, [NSString stringWithFormat:@"%d", i], 50, y + 5, hex(0xa8a888), 2, v3(0, 0, 0), 0);
		fill(im, FX(OLD[i]), y, FX(NEW[i]) - FX(OLD[i]), 1, v3(0.42f, 0.32f, 0.30f), 1);
		mark(im, FX(OLD[i]), y, 0); mark(im, FX(NEW[i]), y, 1);
		if (NEW[i] == 1135 || NEW[i] == 3138) text(im, SCRAWL, 15, [NSString stringWithFormat:@"%d", NEW[i]], FX(NEW[i]) + 9, y + 5, hex(PALE), 0, v3(0, 0, 0), 0);
	}
	save(im, dir, @"chart.png", 2, 16);
}

static void check(Img *im, int x, int y, bool on, NSString *s) {
	fill(im, x, y, 13, 13, v3(0.10f, 0.10f, 0.12f), 1);
	border(im, x, y, 13, 13, v3(0.35f, 0.35f, 0.38f), v3(0.35f, 0.35f, 0.38f), 1);
	if (on) for (int k = 0; k < 8; k++) { int px = x + 2 + k, py = k < 3 ? y + 6 + k : y + 11 - k; fill(im, px, py - 1, 2, 2, v3(1, 1, 1), 1); }
	text(im, SCRAWL, 20, s, x + 21, y + 13, hex(RED), 0, v3(0, 0, 0), 1);
}
static void settings(NSString *dir) {
	int W = 640, H = 196;
	Img *im = img_new(W, H, v3(0, 0, 0));
	tile(im, T_micro, 0, 0, W, H, 2, v3(0.95f, 0.95f, 0.95f));
	if (ANIM) tile(im, T_micro0, 14, 14, 456, H - 28, 2, v3(0.95f, 0.95f, 0.95f));
	int cap = ANIM ? 300 + 10 * (int)roundf(17 * (1 - cosf(2 * (float)M_PI * PH))) : 300;
	EYEYAW = glance(0.1f, 20); EYEPITCH = osc(1, 0.3f, 8); TILT = osc(1, 0.6f, 5);
	// somebody to press the buttons
	reset();
	FOGD = 9; AMB = v3(0.2f, 0.2f, 0.22f);
	CAM = look(v3(0.0f, 1.55f, 1.75f), v3(0.02f, 1.55f, 0), 3); FOV = 42;
	Squad s = squad_mats();
	agent(roty(frame0(), -24), s, 10, 4 + osc(1, 0.1f, 9), 1);
	EYEYAW = EYEPITCH = TILT = 0;
	quad(v3(-6, 5, -1.6f), v3(6, 5, -1.6f), v3(6, -1, -1.6f), v3(-6, -1, -1.6f), 0, 0, 8, 4, mat(T_blocks, v3(0.8f, 0.8f, 0.8f), 0, 0, 0, false));
	light(v3(-1.5f, 2.6f, 2.0f), v3(1.7f, 1.5f, 1.2f), 7, true);
	light(v3(1.6f, 1.0f, 1.2f), v3(1.3f, 0.1f, 0.7f), 4, true);
	render(im, 478, 14, 148, H - 28);
	border(im, 478, 14, 148, H - 28, v3(0.12f, 0.08f, 0.05f), v3(0.55f, 0.45f, 0.25f), 2);
	fill(im, 14, 14, 456, H - 28, v3(0.05f, 0.0f, 0.0f), 0.80f);
	border(im, 14, 14, 456, H - 28, v3(0.12f, 0.08f, 0.05f), v3(0.55f, 0.45f, 0.25f), 1);
	border(im, 0, 0, W, H, v3(0.55f, 0.45f, 0.25f), v3(0.12f, 0.08f, 0.05f), 2);
	text(im, SCRAWL, 16, @"New in the game's settings screen", 26, 36, hex(PALE), 0, v3(0, 0, 0), 1);
	check(im, 28, 50, false, @"VSync");
	check(im, 28, 80, true, @"Show FPS");
	check(im, 28, 110, true, @"Ray Tracing");
	check(im, 28, 140, true, @"Render Thread");
	text(im, SCRAWL, 20, [NSString stringWithFormat:@"FPS Cap: %d", cap], 244, 64, hex(RED), 0, v3(0, 0, 0), 1);
	fill(im, 244, 80, 208, 6, v3(0.10f, 0.10f, 0.13f), 1);
	int kx = 244 + (int)(208 * (cap - 60) / 950.f);
	for (int j = -8; j <= 9; j++) for (int i = -4; i <= 4; i++) if (abs(i) <= 4 - (j > 4 ? j - 4 : 0)) *P(im, kx + i, 83 + j) = v3(0.75f, 0.75f, 0.78f);
	text(im, SCRAWL, 14, @"60", 244, 108, hex(0xa8a888), 0, v3(0, 0, 0), 0);
	text(im, SCRAWL, 14, @"Off", 452, 108, hex(0xa8a888), 2, v3(0, 0, 0), 0);
	text(im, SCRAWL, 15, @"The cap is used", 244, 136, hex(PALE), 0, v3(0, 0, 0), 1);
	text(im, SCRAWL, 15, @"while VSync is off", 244, 153, hex(PALE), 0, v3(0, 0, 0), 1);
	save(im, dir, @"settings.png", 2, 14);
}

static void divider(NSString *dir) {
	int W = 640, H = 30;
	Img *im = img_new(W, H, v3(0, 0, 0));
	reset();
	AMB = v3(0.25f, 0.2f, 0.25f);
	CAM = look(v3(0, 0.5f, 30), v3(0, 0, 0), 0); FOV = 2.0f; // about 1.05 high and 22.3 wide
	int skin = mat(T_flesh, v3(0.9f, 0.7f, 0.7f), 0, 0.05f, 0.7f, true), eye = mat(T_eye, v3(1.2f, 1.2f, 1.2f), 0.1f, 0.05f, 1, true), pin = mat(T_metal, v3(1.2f, 1.1f, 0.8f), 0, 0.2f, 0.8f, false);
	for (int i = 0; i < 25; i++) {
		F f = at(frame0(), (i - 12) * 0.92f, 0, 0);
		if (i % 4 == 2) ball(rotx(roty(f, 70 * (h2(i, 1, 9) - 0.5f) * (ANIM ? 0.2f : 1) + glance(h2(i, 5, 9), 30)), 40 * (h2(i, 2, 9) - 0.5f) + osc(1, h2(i, 6, 9), 12)), 0.46f, 18, 14, eye, 1, 1);
		else ball(rotz(scl(f, 1.12f, 0.80f + 0.2f * h2(i, 3, 9) + osc(1, -0.08f * i, 0.09f), 0.8f), 30 * (h2(i, 4, 9) - 0.5f)), 0.46f, 9, 7, skin, 2, 1);
	}
	for (int i = 0; i < 48; i++) box(at(frame0(), (i - 23.5f) * 0.46f, 0, -0.4f), 0.05f, 0.50f, 0.05f, pin, 2);
	light(v3(-6, 9, 12), v3(2.2f, 1.9f, 1.6f), 40, true);
	light(v3(9, -5, 9), v3(0.9f, 0.1f, 0.9f), 30, false);
	render(im, 0, 0, W, H);
	save(im, dir, @"divider.png", 2, 12);
}

// The download button.
static void button(NSString *dir) {
	int W = 300, H = 58;
	Img *im = img_new(W, H, v3(0, 0, 0));
	tile(im, T_rust, 0, 0, W, H, 1, v3(1.05f, 1.05f, 1.05f));
	fill(im, 0, 0, W, H, v3(0, 0, 0), 0.16f);
	for (int y = 0; ANIM && y < H; y++) for (int x = 0; x < W; x++) { // a glint runs across
		float d = (x + 0.7f * y - (PH * 1.7f - 0.25f) * (W + 0.7f * H)) / 20, k = 0.6f * expf(-d * d);
		*P(im, x, y) = lerpv(*P(im, x, y), v3(1, 0.96f, 0.80f), k);
	}
	border(im, 0, 0, W, H, v3(1.0f, 0.90f, 0.72f), v3(0.10f, 0.04f, 0.02f), 3);
	for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) text(im, SCRAWL, 25, @"Download for Mac", W / 2 + dx, 37 + dy, v3(0, 0, 0), 1, v3(0, 0, 0), 2);
	text(im, SCRAWL, 25, @"Download for Mac", W / 2, 37, v3(1, 1, 1), 1, v3(0, 0, 0), 0);
	save(im, dir, @"download.png", 2, 14);
}

int main(int argc, char **argv) {
	@autoreleasepool {
		NSString *dir = argc > 1 ? @(argv[1]) : @"assets/art";
		NSString *only = argc > 2 ? @(argv[2]) : @"";
		[[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
		textures();
		if ([only isEqual:@"textures"]) {
			Img *all[] = { T_cobble, T_blocks, T_flesh, T_die, T_wall, T_micro, T_sky, T_wood, T_eye, T_face, T_suit, T_cloth, T_metal, T_plastic, T_slime, T_marble, T_rust };
			Img *s = img_new(6 * 132, 3 * 132, v3(1, 0, 1));
			for (int i = 0; i < 17; i++) for (int y = 0; y < 128; y++) for (int x = 0; x < 128; x++) *P(s, (i % 6) * 132 + x, (i / 6) * 132 + y) = all[i]->px[(y * all[i]->h / 128) * all[i]->w + x * all[i]->w / 128];
			save(s, dir, @"textures.png", 2, 256);
			return 0;
		}
		int frames = argc > 3 ? atoi(argv[3]) : 1; // more than one: a loop, frame by frame, into numbered folders
		ANIM = frames > 1; T_micro0 = T_micro;
		if (ANIM) { FACE.open = 0.6f; tex(80, 72, p_face, 0.55f, 24, 0.12f); } // all the colours the face will need
		for (int i = 0; i < frames; i++) {
			PH = i / (float)frames;
			NSString *dir_ = ANIM ? [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%03d", i]] : dir;
			if (ANIM) {
				[[NSFileManager defaultManager] createDirectoryAtPath:dir_ withIntermediateDirectories:YES attributes:nil error:nil];
				FACE.open = PH < 0.6f ? 0.6f * powf(fabsf(sinf(PH / 0.15f * (float)M_PI)), 1.3f) : 0; // says something, then grins
				FACE.lookx = glance(0.05f, 0.9f); FACE.looky = osc(1, 0.3f, 0.5f);
				FACE.blink = fmaxf(0, 1 - fabsf(PH - 0.8f) / 0.045f);
				if ([only isEqual:@"banner"]) T_face = tex(80, 72, p_face, 0.55f, 24, 0.12f);
				if ([only isEqual:@"chart"] || [only isEqual:@"settings"]) T_micro = tex(256, 256, p_micro, 1.2f, 22, 0.10f);
			}
			if (!only.length || [only isEqual:@"banner"]) banner(dir_);
			if (!only.length || [only isEqual:@"tiles"]) stats(dir_);
			if (!only.length || [only isEqual:@"chart"]) chart(dir_);
			if (!only.length || [only isEqual:@"settings"]) settings(dir_);
			if (!only.length || [only isEqual:@"divider"]) divider(dir_);
			if (!only.length || [only isEqual:@"download"]) button(dir_);
		}
	}
	return 0;
}
