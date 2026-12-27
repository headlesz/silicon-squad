// The live picture behind the installer: models, textures and movement. See Scene.m.
#pragma once
#include <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>
#include <stdint.h>

// These four are read by Shaders.metal with the same layout.
typedef struct { float n[3], na[3], nb[3], nc[3], u[3], v[3]; uint32_t mat, cap; } SSTri; // 80 bytes
typedef struct { uint32_t off, w, h, flags; float tint[4], misc[4]; } SSMat; // tint.w glow; misc mirror, spec
typedef struct { float x[4], y[4]; float uv[4]; uint32_t off, w, h; float bevel; } SSCap; // the face of a letter
typedef struct { float pos[4], col[4]; } SSLight; // pos.w reach, col.w casts shadows
typedef struct {
	float o[4], x[4], y[4], z[4]; // camera; o.w = tan(half field of view)
	float amb[4], fog[4]; // amb.w sky on, fog.w distance
	uint32_t w, h, lights, opaque; // picture size, number of lights, number of triangles that are not letter faces
	uint32_t skyoff, skyw, skyh, levels;
	float fade[4]; // colour laid over everything, w how much
} SSView;

enum { SS_SMOOTH = 1, SS_CHROME = 2, SS_FACE = 4 };
enum { SS_FACE_W = 80, SS_FACE_H = 72, SS_MAX_TRIS = 40000, SS_MAX_MATS = 48, SS_MAX_CAPS = 48, SS_MAX_LIGHTS = 8 };
typedef enum { SS_FEED, SS_TASTE, SS_READY, SS_BUILD, SS_DONE, SS_FAIL, SS_ICON } SSMode;

typedef struct {
	double time, dt;
	SSMode mode;
	double modeTime; // seconds in this mode
	float progress; // 0..1 while building
	float mouseX, mouseY; // -1..1 from the middle, y up
	float hover; // 0..1: something is being dragged over the window
	uint32_t w, h;
	bool calm; // the player asked macOS for less motion
} SSInput;

typedef struct {
	float *pos; // 9 floats per triangle, letter faces last
	SSTri *tris;
	SSMat *mats;
	SSCap *caps;
	SSLight *lights;
	uint32_t *face; // SS_FACE_W * SS_FACE_H
	SSView *view;
	int count; // out: triangles
} SSOut;

void ss_init(void);
const uint32_t *ss_texels(int *count);
const float *ss_stencils(int *count);
void ss_frame(const SSInput *in, SSOut *out);
extern double ss_loop; // seconds of a loop being filmed, 0 when live
CGImageRef ss_image(const char *texture, int zoom, float brightness) CF_RETURNS_RETAINED;
