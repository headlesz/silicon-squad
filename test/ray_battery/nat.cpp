// Native ray harness (verification of the "rays" findings and of the fixes).
// btCollisionWorld.cpp of the tree under test is included as text (BTCW), so its file-local code is the real one.
//
//   nat [key=value ...]
//     worlds=N rays=N seed=N bodies=N kinds=bscyhtfr compound=P children=N extent=E offset=O sizelo= sizehi=
//     shear=P (probability that a body's basis is sheared like a rotated child of a non-uniformly scaled parent)
//     shearchild=P (same for a compound child's transform)   trisize=S (edge length of mesh triangles, 0 = from size)
//     stale=P (probability that a body is moved after the broadphase boxes were computed)
//     nopreset   (only natural comparison)      long=P,len (share of rays that are len long)
//
// Without NO_SKIP: every ray is cast the stock way (gRayTestSkipBehindClosestHit = false) and with skipping; the
// two answers must be bit-identical ("natural"). Then, if the stock cast hit at fraction f, the ray is cast again
// with skipping and the callback's m_closestHitFraction preset to the next float above f, which is what an earlier
// hit a hair behind would leave: the answer must be the stock hit again ("preset"; the stock code is run with the
// same preset as a sanity check). The hash covers the stock answers and can be compared with a binary built from
// unmodified Bullet (NO_SKIP).
#include BTCW
#include <BulletCollision/BroadphaseCollision/btDbvtBroadphase.h>
#include <BulletCollision/CollisionDispatch/btCollisionDispatcher.h>
#include <BulletCollision/CollisionDispatch/btDefaultCollisionConfiguration.h>
#include <BulletCollision/CollisionShapes/btBoxShape.h>
#include <BulletCollision/CollisionShapes/btCapsuleShape.h>
#include <BulletCollision/CollisionShapes/btConvexPointCloudShape.h>
#include <BulletCollision/CollisionShapes/btCylinderShape.h>
#include <BulletCollision/CollisionShapes/btScaledBvhTriangleMeshShape.h>
#include <BulletCollision/CollisionShapes/btTriangleMesh.h>
#include "btRayShape.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <vector>

#ifdef EXP
extern int gExpVariant;
extern bool gExpTrace;
extern bool gExpEarlyOut;
extern unsigned long long gExpCasts, gExpCastsStopped, gExpCastIterations;
#endif

struct Cfg {
	int worlds = 200, rays = 2000, bodies = 40, children = 4;
	unsigned long long seed = 1;
	std::string kinds = "bscyht";
	double childspread = -1, compound = 0.6, extent = 20, offset = 0, sizelo = 0.2, sizehi = 3.0, shear = 0, shearchild = 0, trisize = 0, stale = 0, longp = 0, longlen = 0, margin = 0.04, scaleprob = 0.3;
	bool preset = true, verbose = false, timing = false;
	int variant = 1, earlyout = 1, reps = 3;
};
static Cfg cfg;

struct Rng {
	std::mt19937_64 g;
	double u() { return (g() >> 11) * (1.0 / 9007199254740992.0); }
	double r(double a, double b) { return a + (b - a) * u(); }
	int i(int a, int b) { return a + int(u() * (b - a + 1)); }
	btVector3 v(double e) { return btVector3(float(r(-e, e)), float(r(-e, e)), float(r(-e, e))); }
};

static btMatrix3x3 rot(Rng &r) {
	btQuaternion q(float(r.r(-1, 1)), float(r.r(-1, 1)), float(r.r(-1, 1)), float(r.r(-1, 1)));
	if (q.length2() < 1e-6f) q = btQuaternion(0, 0, 0, 1);
	q.normalize();
	return btMatrix3x3(q);
}

// What the Godot module does to a basis (UNSCALE_BT_BASIS, without the zero-scale cases): columns normalised.
static btMatrix3x3 unscale(const btMatrix3x3 &b) {
	btVector3 c0 = b.getColumn(0), c1 = b.getColumn(1), c2 = b.getColumn(2);
	c0.normalize();
	c1.normalize();
	c2.normalize();
	return btMatrix3x3(c0[0], c1[0], c2[0], c0[1], c1[1], c2[1], c0[2], c1[2], c2[2]);
}

static btMatrix3x3 basis(Rng &r, double shear_prob) {
	btMatrix3x3 m = rot(r);
	if (r.u() < shear_prob) {
		// parent scale * rotation, then columns normalised
		btMatrix3x3 s(float(r.r(0.3, 3.0)), 0, 0, 0, float(r.r(0.3, 3.0)), 0, 0, 0, float(r.r(0.3, 3.0)));
		m = unscale(s * m);
	}
	return m;
}

struct World {
	btDefaultCollisionConfiguration ccfg;
	btCollisionDispatcher disp;
	btDbvtBroadphase bp;
	btCollisionWorld world;
	std::vector<btCollisionShape *> shapes;
	std::vector<btStridingMeshInterface *> meshes;
	std::vector<btCollisionObject *> objs;
	std::vector<float *> hdata;
	std::vector<btVector3 *> pts;
	World() :
			disp(&ccfg), world(&disp, &bp, &ccfg) {}
	~World() {
		for (auto o : objs) {
			world.removeCollisionObject(o);
			delete o;
		}
		for (auto s : shapes) delete s;
		for (auto m : meshes) delete m;
		for (auto h : hdata) delete[] h;
		for (auto p : pts) delete[] p;
	}
	btCollisionShape *keep(btCollisionShape *s) {
		shapes.push_back(s);
		return s;
	}
};

static btCollisionShape *make_shape(World &w, Rng &r) {
	const char k = cfg.kinds[r.i(0, int(cfg.kinds.size()) - 1)];
	auto sz = [&]() { return float(r.r(cfg.sizelo, cfg.sizehi)); };
	btVector3 scale(1, 1, 1);
	if (r.u() < cfg.scaleprob) {
		scale = r.u() < 0.5 ? btVector3(1, 1, 1) * float(r.r(0.4, 2.5)) : btVector3(float(r.r(0.4, 2.5)), float(r.r(0.4, 2.5)), float(r.r(0.4, 2.5)));
	}
	btCollisionShape *s = nullptr;
	switch (k) {
		case 'b':
			s = new btBoxShape(btVector3(sz(), sz(), sz()) * scale);
			s->setMargin(float(cfg.margin));
			break;
		case 's':
			s = new btSphereShape(sz() * scale[0]);
			s->setMargin(float(cfg.margin));
			break;
		case 'c':
			s = new btCapsuleShapeZ(sz() * 0.5f * scale[0], sz() * scale[1]);
			s->setMargin(float(cfg.margin));
			break;
		case 'y':
		{
			const float rad = sz() * scale[0]; // as the Godot module makes it: circular
			s = new btCylinderShape(btVector3(rad, sz() * 0.5f * scale[1], rad));
			s->setMargin(float(cfg.margin));
		}
			break;
		case 'h': {
			const int n = r.i(4, 24);
			btVector3 *p = new btVector3[n];
			w.pts.push_back(p);
			for (int i = 0; i < n; i++) p[i] = r.v(cfg.sizehi);
			s = new btConvexPointCloudShape(p, n, btVector3(1, 1, 1));
			s->setLocalScaling(scale);
			s->setMargin(float(cfg.margin));
		} break;
		case 't': {
			btTriangleMesh *tm = new btTriangleMesh();
			w.meshes.push_back(tm);
			const double ts = cfg.trisize > 0 ? cfg.trisize : cfg.sizehi;
			if (r.u() < 0.5) {
				const int g = r.i(1, 8);
				const float cell = float(ts / g * r.r(0.5, 2.0));
				std::vector<float> hs((g + 1) * (g + 1));
				for (auto &h : hs) h = float(r.r(-0.3, 0.3) * ts);
				auto P = [&](int x, int z) { return btVector3((x - g * 0.5f) * cell, hs[z * (g + 1) + x], (z - g * 0.5f) * cell); };
				for (int z = 0; z < g; z++)
					for (int x = 0; x < g; x++) {
						tm->addTriangle(P(x + 1, z + 1), P(x + 1, z), P(x, z));
						tm->addTriangle(P(x, z + 1), P(x + 1, z + 1), P(x, z));
					}
			} else {
				const int n = r.i(1, 30);
				for (int i = 0; i < n; i++) {
					btVector3 c = r.v(ts);
					tm->addTriangle(c + r.v(ts * 0.6), c + r.v(ts * 0.6), c + r.v(ts * 0.6));
				}
			}
			btBvhTriangleMeshShape *ms = new btBvhTriangleMeshShape(tm, true);
			w.keep(ms);
			s = new btScaledBvhTriangleMeshShape(ms, btVector3(1, 1, 1));
			s->setLocalScaling(scale);
			s->setMargin(0);
		} break;
		case 'f': {
			const int wd = r.i(2, 20), dp = r.i(2, 20);
			float *d = new float[wd * dp];
			w.hdata.push_back(d);
			float mn = 1e9f, mx = -1e9f;
			for (int i = 0; i < wd * dp; i++) {
				d[i] = float(r.r(-1.0, 2.0));
				mn = btMin(mn, d[i]);
				mx = btMax(mx, d[i]);
			}
			btHeightfieldTerrainShape *hf = new btHeightfieldTerrainShape(wd, dp, d, 1, mn, mx, 1, PHY_FLOAT, false);
			hf->buildAccelerator(16);
			hf->setLocalScaling(scale);
			hf->setMargin(float(cfg.margin));
			s = hf;
		} break;
		case 'r': {
			btRayShape *rs = new btRayShape(sz() * scale[1]);
			rs->setMargin(float(cfg.margin));
			s = rs;
		} break;
		default:
			fprintf(stderr, "unknown kind %c\n", k);
			exit(2);
	}
	return w.keep(s);
}

static void build(World &w, Rng &r) {
	const btVector3 off(float(cfg.offset), float(cfg.offset * 0.5), float(-cfg.offset));
	for (int b = 0; b < cfg.bodies; b++) {
		btTransform xf(basis(r, cfg.shear), off + r.v(cfg.extent * 0.7));
		btCollisionShape *shape;
		if (r.u() < cfg.compound) {
			const int n = cfg.children > 16 ? cfg.children : r.i(1, cfg.children);
			btCompoundShape *cs = new btCompoundShape(true, n);
			for (int c = 0; c < n; c++) {
				btTransform ct(basis(r, cfg.shearchild), r.v(cfg.childspread >= 0 ? cfg.childspread : cfg.sizehi));
				cs->addChildShape(ct, make_shape(w, r));
			}
			cs->recalculateLocalAabb();
			shape = w.keep(cs);
		} else {
			shape = make_shape(w, r);
		}
		btCollisionObject *o = new btCollisionObject();
		o->setCollisionShape(shape);
		o->setWorldTransform(xf);
		o->setCollisionFlags(o->getCollisionFlags() | btCollisionObject::CF_STATIC_OBJECT);
		o->setUserIndex(b);
		w.world.addCollisionObject(o, 1, -1);
		w.objs.push_back(o);
	}
	w.world.updateAabbs();
	if (cfg.stale > 0) {
		for (auto o : w.objs) {
			if (r.u() < cfg.stale) {
				btTransform t = o->getWorldTransform();
				t.setOrigin(t.getOrigin() + r.v(0.5));
				if (r.u() < 0.5) t.setBasis(t.getBasis() * rot(r));
				o->setWorldTransform(t); // the broadphase box stays where it was
			}
		}
	}
}

struct CB : btCollisionWorld::ClosestRayResultCallback {
	int part = -1, tri = -1;
	CB(const btVector3 &f, const btVector3 &t) :
			ClosestRayResultCallback(f, t) {}
	btScalar addSingleResult(btCollisionWorld::LocalRayResult &r, bool n) override {
		if (r.m_localShapeInfo) {
			part = r.m_localShapeInfo->m_shapePart;
			tri = r.m_localShapeInfo->m_triangleIndex;
		} else {
			part = tri = -1;
		}
		return ClosestRayResultCallback::addSingleResult(r, n);
	}
};

static bool same(const CB &a, const CB &b) {
	if (a.hasHit() != b.hasHit()) return false;
	if (!a.hasHit()) return true;
	return a.m_collisionObject == b.m_collisionObject && a.part == b.part && a.tri == b.tri &&
		   memcmp(&a.m_closestHitFraction, &b.m_closestHitFraction, sizeof(btScalar)) == 0 &&
		   memcmp(&a.m_hitNormalWorld, &b.m_hitNormalWorld, sizeof(btScalar) * 3) == 0 &&
		   memcmp(&a.m_hitPointWorld, &b.m_hitPointWorld, sizeof(btScalar) * 3) == 0;
}

static unsigned long long fnv = 1469598103934665603ULL;
static void mix(const void *p, size_t n) {
	const unsigned char *c = (const unsigned char *)p;
	for (size_t i = 0; i < n; i++) {
		fnv ^= c[i];
		fnv *= 1099511628211ULL;
	}
}
static void mixcb(const CB &a) {
	const unsigned char h = a.hasHit();
	mix(&h, 1);
	if (h) {
		const int idx = a.m_collisionObject->getUserIndex();
		mix(&idx, 4);
		mix(&a.part, 4);
		mix(&a.tri, 4);
		mix(&a.m_closestHitFraction, sizeof(btScalar));
		mix(&a.m_hitNormalWorld, sizeof(btScalar) * 3);
		mix(&a.m_hitPointWorld, sizeof(btScalar) * 3);
	}
}

static const char *kind_of(const btCollisionObject *o, int tri) {
	const btCollisionShape *s = o->getCollisionShape();
	if (s->isCompound() && tri >= 0 && tri < static_cast<const btCompoundShape *>(s)->getNumChildShapes()) {
		s = static_cast<const btCompoundShape *>(s)->getChildShape(tri);
	}
	return s->getName();
}

int main(int argc, char **argv) {
	for (int i = 1; i < argc; i++) {
		std::string a = argv[i];
		auto val = [&](const char *k) -> const char * { size_t n = strlen(k); return a.compare(0, n, k) == 0 ? a.c_str() + n : nullptr; };
		if (const char *v = val("worlds=")) cfg.worlds = atoi(v);
		else if (const char *v = val("rays=")) cfg.rays = atoi(v);
		else if (const char *v = val("seed=")) cfg.seed = strtoull(v, nullptr, 10);
		else if (const char *v = val("bodies=")) cfg.bodies = atoi(v);
		else if (const char *v = val("children=")) cfg.children = atoi(v);
		else if (const char *v = val("kinds=")) cfg.kinds = v;
		else if (const char *v = val("compound=")) cfg.compound = atof(v);
		else if (const char *v = val("extent=")) cfg.extent = atof(v);
		else if (const char *v = val("offset=")) cfg.offset = atof(v);
		else if (const char *v = val("sizelo=")) cfg.sizelo = atof(v);
		else if (const char *v = val("sizehi=")) cfg.sizehi = atof(v);
		else if (const char *v = val("shear=")) cfg.shear = atof(v);
		else if (const char *v = val("shearchild=")) cfg.shearchild = atof(v);
		else if (const char *v = val("trisize=")) cfg.trisize = atof(v);
		else if (const char *v = val("stale=")) cfg.stale = atof(v);
		else if (const char *v = val("margin=")) cfg.margin = atof(v);
		else if (const char *v = val("scaleprob=")) cfg.scaleprob = atof(v);
		else if (const char *v = val("long=")) { cfg.longp = atof(v); const char *c = strchr(v, ','); cfg.longlen = c ? atof(c + 1) : 1000; }
		else if (const char *v = val("childspread=")) cfg.childspread = atof(v);
		else if (a == "nopreset") cfg.preset = false;
		else if (a == "time") cfg.timing = true;
		else if (const char *v = val("variant=")) cfg.variant = atoi(v);
		else if (const char *v = val("earlyout=")) cfg.earlyout = atoi(v);
		else if (const char *v = val("reps=")) cfg.reps = atoi(v);
		else if (a == "verbose") cfg.verbose = true;
		else { fprintf(stderr, "unknown option %s\n", a.c_str()); return 2; }
	}
#ifdef EXP
	gExpVariant = cfg.variant;
	gExpEarlyOut = cfg.earlyout != 0;
#endif
#ifndef NO_SKIP
	if (cfg.timing) {
		// Time per ray, stock against skipping, alternating world by world (and repetition by repetition).
		double ns[2] = { 0, 0 };
		unsigned long long n = 0, hit[2] = { 0, 0 };
#ifdef EXP
		unsigned long long casts[2] = { 0, 0 }, iters[2] = { 0, 0 }, stopped = 0;
#endif
		const btVector3 toff(float(cfg.offset), float(cfg.offset * 0.5), float(-cfg.offset));
		for (int wi = 0; wi < cfg.worlds; wi++) {
			Rng r;
			r.g.seed(cfg.seed * 1000003ULL + wi);
			World w;
			build(w, r);
			std::vector<btVector3> fr(cfg.rays), to(cfg.rays);
			for (int ri = 0; ri < cfg.rays; ri++) {
				fr[ri] = toff + r.v(cfg.extent);
				to[ri] = fr[ri] + r.v(cfg.extent);
				if (r.u() < cfg.longp) {
					btVector3 d = r.v(1);
					if (d.length2() > 1e-6f) to[ri] = fr[ri] + d.normalized() * float(cfg.longlen);
				}
			}
			for (int rep = 0; rep < cfg.reps; rep++) {
				for (int m = 0; m < 2; m++) {
					const int mode = (rep + m) & 1;
					gRayTestSkipBehindClosestHit = mode == 1;
#ifdef EXP
					const unsigned long long c0 = gExpCasts, i0 = gExpCastIterations, s0 = gExpCastsStopped;
#endif
					const auto t0 = std::chrono::steady_clock::now();
					unsigned long long h = 0;
					for (int ri = 0; ri < cfg.rays; ri++) {
						btCollisionWorld::ClosestRayResultCallback cb(fr[ri], to[ri]);
						w.world.rayTest(fr[ri], to[ri], cb);
						h += cb.hasHit();
					}
					ns[mode] += std::chrono::duration<double, std::nano>(std::chrono::steady_clock::now() - t0).count();
					hit[mode] += h;
#ifdef EXP
					casts[mode] += gExpCasts - c0;
					iters[mode] += gExpCastIterations - i0;
					if (mode == 1) stopped += gExpCastsStopped - s0;
#endif
				}
				n += cfg.rays;
			}
		}
		printf("TIME rays %llu | stock %.1f ns/ray | skipping %.1f ns/ray | saved %.1f%% | hits %llu %llu", n, ns[0] / n, ns[1] / n, 100.0 * (1.0 - ns[1] / ns[0]), hit[0], hit[1]);
#ifdef EXP
		printf(" | convex casts per ray %.2f -> %.2f (stopped early %.2f), cast iterations per ray %.2f -> %.2f", double(casts[0]) / n, double(casts[1]) / n, double(stopped) / n, double(iters[0]) / n, double(iters[1]) / n);
#endif
		printf("\n");
		return 0;
	}
#endif
	unsigned long long rays = 0, hits = 0, natural = 0, preset_casts = 0, preset_mis = 0, sanity = 0;
	std::vector<std::pair<std::string, unsigned long long>> by_kind;
	auto count_kind = [&](const char *k) {
		for (auto &p : by_kind)
			if (p.first == k) { p.second++; return; }
		by_kind.push_back({ k, 1 });
	};
	int shown = 0;
	const btVector3 off(float(cfg.offset), float(cfg.offset * 0.5), float(-cfg.offset));
	for (int wi = 0; wi < cfg.worlds; wi++) {
		Rng r;
		r.g.seed(cfg.seed * 1000003ULL + wi);
		World w;
		build(w, r);
		for (int ri = 0; ri < cfg.rays; ri++) {
			btVector3 from = off + r.v(cfg.extent);
			btVector3 to = from + r.v(cfg.extent);
			if (r.u() < cfg.longp) {
				btVector3 d = r.v(1);
				if (d.length2() > 1e-6f) to = from + d.normalized() * float(cfg.longlen);
			}
			rays++;
#ifndef NO_SKIP
			gRayTestSkipBehindClosestHit = false;
#endif
			CB a(from, to);
			w.world.rayTest(from, to, a);
			mixcb(a);
			if (a.hasHit()) hits++;
#ifndef NO_SKIP
			gRayTestSkipBehindClosestHit = true;
			CB b(from, to);
			w.world.rayTest(from, to, b);
			if (!same(a, b)) {
				natural++;
				count_kind(a.hasHit() ? kind_of(a.m_collisionObject, a.tri) : "(stock: no hit)");
				if (shown < 6) {
					shown++;
					printf("  natural: world %d ray %d from (%.4f %.4f %.4f) to (%.4f %.4f %.4f): stock hit %d obj %d child %d fraction %.7f | skipping hit %d obj %d child %d fraction %.7f\n", wi, ri, from[0], from[1], from[2], to[0], to[1], to[2],
							a.hasHit(), a.hasHit() ? a.m_collisionObject->getUserIndex() : -1, a.tri, a.m_closestHitFraction, b.hasHit(), b.hasHit() ? b.m_collisionObject->getUserIndex() : -1, b.tri, b.m_closestHitFraction);
				}
			}
			if (cfg.preset && a.hasHit()) {
				const btScalar c0 = nextafterf(a.m_closestHitFraction, 2.f);
				if (c0 < 1.f) {
					preset_casts++;
					gRayTestSkipBehindClosestHit = false;
					CB s(from, to);
					s.m_closestHitFraction = c0;
					w.world.rayTest(from, to, s);
					if (!same(a, s)) {
						sanity++;
					} else {
						gRayTestSkipBehindClosestHit = true;
						CB c(from, to);
						c.m_closestHitFraction = c0;
						w.world.rayTest(from, to, c);
						if (!same(a, c)) {
							preset_mis++;
#ifdef EXP
							if (cfg.verbose) {
								gExpTrace = true;
								CB t(from, to);
								t.m_closestHitFraction = c0;
								w.world.rayTest(from, to, t);
								gExpTrace = false;
							}
#endif
							if (cfg.verbose) {
								// geometry of the stock hit
								const btCollisionObject *o = a.m_collisionObject;
								const btCollisionShape *sh = o->getCollisionShape();
								btTransform xf = o->getWorldTransform();
								if (sh->isCompound() && a.tri >= 0) {
									const btCompoundShape *cs = static_cast<const btCompoundShape *>(sh);
									xf = xf * cs->getChildTransform(a.tri);
									sh = cs->getChildShape(a.tri);
								}
								btVector3 mn, mx;
								sh->getAabb(xf, mn, mx);
								btVector3 gap = mn - from;
								gap.setMax(from - mx);
								gap.setMax(btVector3(0, 0, 0));
								const btScalar len = (to - from).length();
								printf("  debugray world %d ray %d: length %.4f, stock hit at distance %.5f; the shape's box is %.5f away from the start, its diagonal is %.5f; start (%.4f %.4f %.4f) box (%.4f %.4f %.4f)-(%.4f %.4f %.4f)\n", wi, ri, len, a.m_closestHitFraction * len, gap.length(), (mx - mn).length(), from[0], from[1], from[2], mn[0], mn[1], mn[2], mx[0], mx[1], mx[2]);
							}
							count_kind(kind_of(a.m_collisionObject, a.tri));
							if (shown < 6) {
								shown++;
								printf("  preset: world %d ray %d: stock hits obj %d child %d (%s) at fraction %.7f; with an earlier hit just behind it, skipping gives hit %d fraction %.7f\n", wi, ri,
										a.m_collisionObject->getUserIndex(), a.tri, kind_of(a.m_collisionObject, a.tri), a.m_closestHitFraction, c.hasHit(), c.m_closestHitFraction);
							}
						}
					}
				}
			}
#endif
		}
	}
	printf("RESULT worlds %d rays %llu hits %llu | natural mismatches %llu | preset casts %llu mismatches %llu (sanity failures %llu) | stock hash %016llx\n", cfg.worlds, rays, hits, natural, preset_casts, preset_mis, sanity, fnv);
	for (auto &p : by_kind) printf("   mismatches where stock hit a %s: %llu\n", p.first.c_str(), p.second);
	return 0;
}
