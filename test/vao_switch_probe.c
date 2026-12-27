// Stand-alone check of the driver behaviour behind EXACT-2 (no window, no engine).
// Like the engine's merged draws: two "pages" (vertex array objects) that differ in whether the
// uv attribute is an array, a program whose vertex stage reads two uniform blocks (a scene block
// with a transform, a material block with a uv scale and offset), draws with nothing but
// glBindVertexArray in between.
//
// build: clang -o vao_switch_probe vao_switch_probe.c -framework OpenGL -Wno-deprecated-declarations
// usage: vao_switch_probe [letters]   s: both pages have the uv array (same enabled set, other stride)
//                             n: no uniform blocks (plain uniforms instead)
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl3.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define W 128
#define H 32
#define NOBJ 4

static GLuint prog;
static GLint u_dummy;
static int o_same, o_noblocks, o_unread, o_two;

static GLuint compile(GLenum type, const char *src) {
	GLuint s = glCreateShader(type);
	glShaderSource(s, 1, &src, NULL);
	glCompileShader(s);
	GLint ok = 0;
	glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
	if (!ok) {
		char log[2048];
		glGetShaderInfoLog(s, sizeof(log), NULL, log);
		printf("compile failed: %s\n%s\n", log, src);
		exit(1);
	}
	return s;
}

typedef struct {
	GLuint vao, vbuf, ibuf;
} Page;

// object k of a page: a quad in column (2k + page); uv runs 0..1 across it (if the page has uv)
static void make_page(Page *p, int page, int has_uv, int pad) {
	int stride = 8 + (has_uv ? 8 : 0) + pad;
	float cw = 2.0f / (2 * NOBJ);
	unsigned char *v = calloc(NOBJ * 4, stride);
	unsigned short idx[NOBJ * 6];
	for (int k = 0; k < NOBJ; k++) {
		int col = 2 * k + page;
		float x0 = -1.0f + col * cw, x1 = x0 + cw * 0.9f;
		float quad[4][4] = { { x0, -1, 0, 0.5f }, { x1, -1, 1, 0.5f }, { x1, 1, 1, 0.5f }, { x0, 1, 0, 0.5f } };
		for (int i = 0; i < 4; i++) {
			memcpy(v + (k * 4 + i) * stride, quad[i], has_uv ? 16 : 8);
		}
		static const unsigned short qi[6] = { 0, 1, 2, 0, 2, 3 };
		for (int i = 0; i < 6; i++) {
			idx[k * 6 + i] = qi[i];
		}
	}
	glGenVertexArrays(1, &p->vao);
	glBindVertexArray(p->vao);
	glGenBuffers(1, &p->vbuf);
	glBindBuffer(GL_ARRAY_BUFFER, p->vbuf);
	glBufferData(GL_ARRAY_BUFFER, NOBJ * 4 * stride, v, GL_STATIC_DRAW);
	glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, stride, (void *)0);
	glEnableVertexAttribArray(0);
	if (has_uv) {
		glVertexAttribPointer(4, 2, GL_FLOAT, GL_FALSE, stride, (void *)8);
		glEnableVertexAttribArray(4);
	}
	glGenBuffers(1, &p->ibuf);
	glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, p->ibuf);
	glBufferData(GL_ELEMENT_ARRAY_BUFFER, sizeof(idx), idx, GL_STATIC_DRAW);
	glBindVertexArray(0);
	glBindBuffer(GL_ARRAY_BUFFER, 0);
	glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, 0);
	free(v);
}

static void draw_object(int k) {
	glDrawElementsBaseVertex(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, (void *)(size_t)(k * 6 * sizeof(unsigned short)), k * 4);
}

// The picture is (u, v, 0): u = uv.x * scale.x + offset.x with scale (0.5, 1) and offset (0.25, 0).
// Columns of the page with uv: u runs 0.25..0.75 (64..191), v = 0.5 (128).
// Columns of the page without uv (constant uv 0,0): u = 0.25 (64), v = 0.
static int check(const char *label) {
	unsigned char px[W * H * 4];
	glFinish();
	glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, px);
	int cw = W / (2 * NOBJ);
	char res[2 * NOBJ + 1];
	int bad = 0;
	for (int c = 0; c < 2 * NOBJ; c++) {
		const unsigned char *l = px + ((H / 2) * W + c * cw + 1) * 4;
		const unsigned char *r = px + ((H / 2) * W + c * cw + cw - 4) * 4;
		int ok;
		if (o_unread) {
			ok = abs(l[0] - 191) <= 1 && abs(r[0] - 191) <= 1 && abs(l[1] - 128) <= 1 && abs(r[1] - 128) <= 1;
		} else if (c % 2 == 0 && !o_same) {
			ok = abs(l[0] - 64) <= 1 && abs(r[0] - 64) <= 1 && l[1] <= 1 && r[1] <= 1;
		} else {
			ok = l[0] >= 64 && l[0] < 90 && r[0] > 165 && r[0] <= 191 && abs(l[1] - 128) <= 1;
		}
		res[c] = ok ? '.' : 'X';
		bad += !ok;
	}
	res[2 * NOBJ] = 0;
	printf("%-64s columns %s %s\n", label, res, bad ? "WRONG" : "ok");
	if (bad) {
		for (int c = 0; c < 2 * NOBJ; c++) {
			const unsigned char *l = px + ((H / 2) * W + c * cw + 1) * 4;
			const unsigned char *r = px + ((H / 2) * W + c * cw + cw - 4) * 4;
			printf("      column %d: left %3d %3d %3d %3d   right %3d %3d %3d %3d\n", c, l[0], l[1], l[2], l[3], r[0], r[1], r[2], r[3]);
		}
	}
	return bad;
}

int main(int argc, char **argv) {
	const char *feat = argc > 1 ? argv[1] : "";
	o_same = strchr(feat, 's') != NULL;
	o_noblocks = strchr(feat, 'n') != NULL;
	o_unread = strchr(feat, 'u') != NULL; // the shader does not read the attribute in which the pages differ
	o_two = strchr(feat, 't') != NULL; // both pages lack one array the shader reads, but not the same one
	CGLPixelFormatAttribute attrs[] = { kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_GL4_Core, kCGLPFAAccelerated, kCGLPFAColorSize, (CGLPixelFormatAttribute)24, kCGLPFAAlphaSize, (CGLPixelFormatAttribute)8, (CGLPixelFormatAttribute)0 };
	CGLPixelFormatObj pf = NULL;
	GLint npix = 0;
	if (CGLChoosePixelFormat(attrs, &pf, &npix) != kCGLNoError || !pf) {
		printf("no pixel format\n");
		return 1;
	}
	CGLContextObj ctx = NULL;
	if (CGLCreateContext(pf, NULL, &ctx) != kCGLNoError) {
		printf("no context\n");
		return 1;
	}
	CGLSetCurrentContext(ctx);
	printf("%s | %s | options [%s]: both pages with uv %d, no uniform blocks %d\n", glGetString(GL_RENDERER), glGetString(GL_VERSION), feat, o_same, o_noblocks);

	GLuint fbo, tex;
	glGenTextures(1, &tex);
	glBindTexture(GL_TEXTURE_2D, tex);
	glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, W, H, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
	glGenFramebuffers(1, &fbo);
	glBindFramebuffer(GL_FRAMEBUFFER, fbo);
	glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
	glViewport(0, 0, W, H);

	const char *vs_blocks_std =
			"#version 330\n"
			"layout(location = 0) in vec2 pos;\n"
			"layout(location = 3) in vec4 colour;\n"
			"layout(location = 4) in vec2 uv;\n"
			"layout(std140) uniform SceneData { mat4 projection; vec4 pad0; };\n"
			"layout(std140) uniform UniformData { vec4 albedo; vec2 uv_scale; vec2 uv_offset; };\n"
			"uniform int dummy;\n"
			"out vec2 v_uv;\n"
			"void main() { v_uv = uv * uv_scale + uv_offset + float(dummy) * 0.0 + colour.xy * 0.0; gl_Position = projection * vec4(pos, 0.0, 1.0); }\n";
	// the uv attribute is not read: the picture is (scale.x + offset.x, scale.y * 0.5, 0) = (0.75, 0.5) everywhere
	const char *vs_blocks_unread =
			"#version 330\n"
			"layout(location = 0) in vec2 pos;\n"
			"layout(std140) uniform SceneData { mat4 projection; vec4 pad0; };\n"
			"layout(std140) uniform UniformData { vec4 albedo; vec2 uv_scale; vec2 uv_offset; };\n"
			"uniform int dummy;\n"
			"out vec2 v_uv;\n"
			"void main() { v_uv = vec2(1.0, 0.5) * uv_scale + uv_offset + float(dummy) * 0.0; gl_Position = projection * vec4(pos, 0.0, 1.0); }\n";
	const char *vs_blocks = o_unread ? vs_blocks_unread : vs_blocks_std;
	const char *vs_plain =
			"#version 330\n"
			"layout(location = 0) in vec2 pos;\n"
			"layout(location = 4) in vec2 uv;\n"
			"uniform mat4 projection;\n"
			"uniform vec2 uv_scale;\n"
			"uniform vec2 uv_offset;\n"
			"uniform int dummy;\n"
			"out vec2 v_uv;\n"
			"void main() { v_uv = uv * uv_scale + uv_offset + float(dummy) * 0.0; gl_Position = projection * vec4(pos, 0.0, 1.0); }\n";
	const char *fs =
			"#version 330\n"
			"in vec2 v_uv;\n"
			"out vec4 col;\n"
			"void main() { col = vec4(v_uv, 0.0, 1.0); }\n";
	prog = glCreateProgram();
	glAttachShader(prog, compile(GL_VERTEX_SHADER, o_noblocks ? vs_plain : vs_blocks));
	glAttachShader(prog, compile(GL_FRAGMENT_SHADER, fs));
	glLinkProgram(prog);
	GLint ok = 0;
	glGetProgramiv(prog, GL_LINK_STATUS, &ok);
	if (!ok) {
		char log[2048];
		glGetProgramInfoLog(prog, sizeof(log), NULL, log);
		printf("link failed %s\n", log);
		return 1;
	}
	glUseProgram(prog);
	u_dummy = glGetUniformLocation(prog, "dummy");
	glUniform1i(u_dummy, 0);
	static const float ident[16] = { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 };
	if (o_noblocks) {
		glUniformMatrix4fv(glGetUniformLocation(prog, "projection"), 1, GL_FALSE, ident);
		glUniform2f(glGetUniformLocation(prog, "uv_scale"), 0.5f, 1.0f);
		glUniform2f(glGetUniformLocation(prog, "uv_offset"), 0.25f, 0.0f);
	} else {
		float scene[20];
		memcpy(scene, ident, sizeof(ident));
		scene[16] = scene[17] = scene[18] = scene[19] = 0.0f;
		float material[8] = { 1, 1, 1, 1, 0.5f, 1.0f, 0.25f, 0.0f };
		GLuint ubo[2];
		glGenBuffers(2, ubo);
		glBindBuffer(GL_UNIFORM_BUFFER, ubo[0]);
		glBufferData(GL_UNIFORM_BUFFER, sizeof(scene), scene, GL_STATIC_DRAW);
		glBindBuffer(GL_UNIFORM_BUFFER, ubo[1]);
		glBufferData(GL_UNIFORM_BUFFER, sizeof(material), material, GL_STATIC_DRAW);
		glBindBuffer(GL_UNIFORM_BUFFER, 0);
		glUniformBlockBinding(prog, glGetUniformBlockIndex(prog, "SceneData"), 0);
		glUniformBlockBinding(prog, glGetUniformBlockIndex(prog, "UniformData"), 1);
		glBindBufferBase(GL_UNIFORM_BUFFER, 0, ubo[0]);
		glBindBufferBase(GL_UNIFORM_BUFFER, 1, ubo[1]);
	}

	Page pages[2];
	make_page(&pages[0], 0, o_same ? 1 : 0, o_same ? 8 : 0);
	make_page(&pages[1], 1, 1, 0);
	if (o_two) {
		// page 0: no uv array, a colour array; page 1: a uv array, no colour array.
		// (the colour array reads the 16 bytes of padding / the uv floats: its value is not used)
		glBindVertexArray(pages[0].vao);
		glBindBuffer(GL_ARRAY_BUFFER, pages[0].vbuf);
		glVertexAttribPointer(3, 2, GL_FLOAT, GL_FALSE, 8, (void *)0);
		glEnableVertexAttribArray(3);
		glBindVertexArray(0);
		glBindBuffer(GL_ARRAY_BUFFER, 0);
	}

	int total_bad = 0;
	glClearColor(0, 0, 0, 1);

	glClear(GL_COLOR_BUFFER_BIT);
	for (int k = 0; k < NOBJ; k++) {
		for (int pg = 0; pg < 2; pg++) {
			glBindVertexArray(pages[pg].vao);
			glUniform1i(u_dummy, 0);
			draw_object(k);
		}
	}
	total_bad += check("1 control: a uniform is sent after every vertex array change");

	glClear(GL_COLOR_BUFFER_BIT);
	glUniform1i(u_dummy, 0);
	for (int k = 0; k < NOBJ; k++) {
		for (int pg = 0; pg < 2; pg++) {
			glBindVertexArray(pages[pg].vao);
			draw_object(k);
		}
	}
	total_bad += check("2 alternating pages, only glBindVertexArray in between");

	glClear(GL_COLOR_BUFFER_BIT);
	glUniform1i(u_dummy, 0);
	for (int k = 0; k < NOBJ; k++) {
		for (int pg = 1; pg >= 0; pg--) {
			glBindVertexArray(pages[pg].vao);
			draw_object(k);
		}
	}
	total_bad += check("3 the same, the page with the uv array first");

	glClear(GL_COLOR_BUFFER_BIT);
	glUniform1i(u_dummy, 0);
	for (int k = 0; k < NOBJ; k++) {
		for (int pg = 0; pg < 2; pg++) {
			glUniform1i(u_dummy, 0);
			glBindVertexArray(pages[pg].vao);
			draw_object(k);
		}
	}
	total_bad += check("3b glUniform1i BEFORE each glBindVertexArray");

	printf("(location of the uniform used as the cure: %d)\n", u_dummy);
	static const char *names[] = { "glUniform1i, same value", "glUseProgram, same program", "glFlush", "glBindBufferBase, same buffer", "glVertexAttrib4f(4, ...)", "bind vertex array 0 and back", "glUniform1i at location -1 (no uniform)" };
	for (int c = 0; c < 7; c++) {
		if (c == 3 && o_noblocks) {
			continue;
		}
		glClear(GL_COLOR_BUFFER_BIT);
		glUniform1i(u_dummy, 0);
		for (int k = 0; k < NOBJ; k++) {
			for (int pg = 0; pg < 2; pg++) {
				glBindVertexArray(pages[pg].vao);
				switch (c) {
					case 0: glUniform1i(u_dummy, 0); break;
					case 1: glUseProgram(prog); break;
					case 2: glFlush(); break;
					case 3: { GLint b = 0; glGetIntegeri_v(GL_UNIFORM_BUFFER_BINDING, 0, &b); glBindBufferBase(GL_UNIFORM_BUFFER, 0, b); } break;
					case 4: glVertexAttrib4f(4, 0, 0, 0, 1); break;
					case 5: glBindVertexArray(0); glBindVertexArray(pages[pg].vao); break;
					case 6: glUniform1i(-1, 0); break;
				}
				draw_object(k);
			}
		}
		char label[128];
		snprintf(label, sizeof(label), "4 after each bind: %s", names[c]);
		total_bad += check(label);
	}

	printf("%s\n", total_bad ? "RESULT: wrong results after bare vertex array changes" : "RESULT: all correct");
	CGLSetCurrentContext(NULL);
	CGLDestroyContext(ctx);
	CGLDestroyPixelFormat(pf);
	return 0;
}
