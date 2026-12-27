extends "res://harness.gd"
# Static scenes: built, left alone until everything is pooled, then compared with the feature
# on / off / on.

func _shader_material(code):
	var sh = Shader.new()
	sh.code = code
	var m = ShaderMaterial.new()
	m.shader = sh
	return m

# ------------------------------------------------------------------ vertex formats

func scn_static_formats():
	add_env()
	add_dir_light()
	add_omni(Vector3(-4, 3, 4), 12.0, Color(1.0, 0.8, 0.6))
	add_omni(Vector3(5, -3, 3), 9.0, Color(0.5, 0.7, 1.0))
	var m_plain = std_material()
	var m_full = SpatialMaterial.new()
	m_full.albedo_texture = ML.make_texture(64, 3)
	m_full.vertex_color_use_as_albedo = true
	m_full.normal_enabled = true
	m_full.normal_texture = ML.make_normal_texture(64, 2)
	m_full.detail_enabled = true
	m_full.detail_uv_layer = SpatialMaterial.DETAIL_UV_2
	m_full.detail_albedo = ML.make_texture(32, 5)
	m_full.detail_blend_mode = SpatialMaterial.BLEND_MODE_MUL
	var fsets = [1, 1 | 8, 1 | 2 | 8, 1 | 4, 1 | 8 | 16, 1 | 2 | 4 | 8 | 16]
	var csets = [ML.C_NONE, ML.C_DEFAULT, ML.C_DEFAULT_NO_OCT, ML.C_ALL, ML.C_OCT]
	var k = 0
	var total = fsets.size() * csets.size() * 2
	for f in fsets:
		for c in csets:
			for indexed in [0, 64]:
				# three different meshes of every layout with one material (a run in their pool),
				# the first of them also with the material that reads every array
				var p = grid_pos(k, 12, total, 1.4, 2.3)
				for j in range(3):
					var mesh = ML.make_mesh((k + j) % 4, 3 + (k * 5 + j) % 9, 3 + (k * 3 + j * 2) % 7, f | indexed, k * 3 + j, c)
					var a = add_mi(mesh, p + Vector3(-0.33 + 0.66 * (j % 2), 0.75 - 0.75 * (j / 2), 0), m_plain)
					a.rotation = Vector3(0.4, 0.3 * k, 0.1 * j)
					a.scale = Vector3(0.62, 0.62, 0.62)
					if j == 0:
						var b = add_mi(mesh, p + Vector3(0.33, 0.0, 0), m_full)
						b.rotation = Vector3(-0.3, 0.2 * k, 0.2)
						b.scale = Vector3(0.62, 0.62, 0.62)
				k += 1
	# More than 65535 vertices: 32 bit indices, and a base vertex beyond 16 bits for whatever
	# follows them in a page.
	var big0 = add_mi(lib_big(0), Vector3(-7.4, 0, 1), m_plain)
	big0.scale = Vector3(1.6, 1.6, 1.6)
	# a second one with the same layout: a run of two with 32 bit indices and a base vertex
	var big3 = add_mi(lib_big(3), Vector3(-4.2, 0, 2.2), m_plain)
	big3.scale = Vector3(1.6, 1.6, 1.6)
	big3.rotation = Vector3(0.8, 0, 0)
	var big1 = add_mi(lib_big(1), Vector3(7.4, 0, 1), m_plain)
	big1.scale = Vector3(1.8, 1.8, 1.8)
	var big2 = add_mi(lib_big(2), Vector3(0, 0, 2.5), m_full)
	big2.rotation = Vector3(0.5, 0.4, 0)
	yield(settle(1.6), "completed")
	yield(check("all_formats"), "completed")

func scn_static_no_normals_unshaded():
	yield(_no_normals(true), "completed")

func scn_static_no_normals_lit():
	yield(_no_normals(false), "completed")

func _no_normals(unshaded):
	add_env()
	add_dir_light()
	var m = SpatialMaterial.new()
	m.albedo_texture = ML.make_texture(64, 3)
	m.vertex_color_use_as_albedo = true
	m.flags_unshaded = unshaded
	var k = 0
	for f in [0, 4, 8, 4 | 8]:
		for c in [ML.C_NONE, ML.C_DEFAULT, ML.C_ALL]:
			for indexed in [0, 64]:
				for j in range(3): # three meshes of every layout: a run
					var mesh = ML.make_mesh((k + j) % 4, 3 + (k * 5 + j) % 9, 3 + (k * 3) % 7, f | indexed, k * 3 + j + 200, c)
					var a = add_mi(mesh, grid_pos(k * 3 + j, 12, 72, 1.4, 1.8), m)
					a.rotation = Vector3(0.4, 0.3 * k, 0.1)
					a.scale = Vector3(1.2, 1.2, 1.2)
				k += 1
	yield(settle(), "completed")
	yield(check("no_normals"), "completed")

# ------------------------------------------------------------------ materials and shading

func _material_set():
	var tex = ML.make_texture(64, 1)
	var ntex = ML.make_normal_texture(64, 2)
	var mats = []
	var m
	m = SpatialMaterial.new() # 0 unshaded
	m.flags_unshaded = true
	m.albedo_color = Color(0.9, 0.5, 0.2)
	m.albedo_texture = tex
	mats.append(m)
	m = SpatialMaterial.new() # 1 vertex lit
	m.flags_vertex_lighting = true
	m.albedo_color = Color(0.4, 0.8, 0.5)
	mats.append(m)
	m = SpatialMaterial.new() # 2 plain per pixel
	m.albedo_texture = tex
	mats.append(m)
	m = SpatialMaterial.new() # 3 toon
	m.params_diffuse_mode = SpatialMaterial.DIFFUSE_TOON
	m.params_specular_mode = SpatialMaterial.SPECULAR_TOON
	m.albedo_color = Color(0.8, 0.3, 0.6)
	mats.append(m)
	m = SpatialMaterial.new() # 4 metal
	m.metallic = 0.9
	m.roughness = 0.3
	m.albedo_color = Color(0.9, 0.8, 0.5)
	m.normal_enabled = true
	m.normal_texture = ntex
	mats.append(m)
	m = SpatialMaterial.new() # 5 emission
	m.emission_enabled = true
	m.emission = Color(0.2, 0.5, 0.9)
	m.emission_energy = 0.7
	mats.append(m)
	m = SpatialMaterial.new() # 6 rim, clearcoat, lambert wrap
	m.params_diffuse_mode = SpatialMaterial.DIFFUSE_LAMBERT_WRAP
	m.rim_enabled = true
	m.clearcoat_enabled = true
	m.albedo_color = Color(0.3, 0.4, 0.9)
	mats.append(m)
	m = SpatialMaterial.new() # 7 anisotropy (needs tangents)
	m.anisotropy_enabled = true
	m.anisotropy = 0.8
	m.metallic = 0.6
	m.roughness = 0.4
	mats.append(m)
	m = SpatialMaterial.new() # 8 triplanar in world space (WORLD_MATRIX in vertex())
	m.uv1_triplanar = true
	m.flags_world_triplanar = true
	m.albedo_texture = tex
	m.uv1_scale = Vector3(0.6, 0.6, 0.6)
	mats.append(m)
	m = SpatialMaterial.new() # 9 grow
	m.params_grow = true
	m.params_grow_amount = 0.06
	m.albedo_color = Color(0.9, 0.9, 0.3)
	mats.append(m)
	m = SpatialMaterial.new() # 10 depth mapping
	m.depth_enabled = true
	m.depth_texture = tex
	m.depth_deep_parallax = true
	m.albedo_texture = tex
	mats.append(m)
	m = SpatialMaterial.new() # 11 transmission, ao on uv2
	m.transmission_enabled = true
	m.transmission = Color(0.6, 0.2, 0.2)
	m.ao_enabled = true
	m.ao_texture = tex
	m.ao_on_uv2 = true
	mats.append(m)
	m = SpatialMaterial.new() # 12 ensure correct normals
	m.flags_ensure_correct_normals = true
	m.albedo_color = Color(0.5, 0.9, 0.9)
	mats.append(m)
	m = SpatialMaterial.new() # 13 vertex colour, specular disabled, half lambert-ish
	m.vertex_color_use_as_albedo = true
	m.params_specular_mode = SpatialMaterial.SPECULAR_DISABLED
	m.params_diffuse_mode = SpatialMaterial.DIFFUSE_OREN_NAYAR
	mats.append(m)
	m = SpatialMaterial.new() # 14 vertex lit, unshaded off, with texture and vertex colour
	m.flags_vertex_lighting = true
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex
	mats.append(m)
	m = SpatialMaterial.new() # 15 subsurface scattering
	m.subsurf_scatter_enabled = true
	m.subsurf_scatter_strength = 0.5
	m.albedo_color = Color(0.9, 0.6, 0.5)
	mats.append(m)
	return mats

func scn_static_materials():
	add_env()
	add_dir_light()
	add_omni(Vector3(-4, 3, 4), 12.0, Color(1.0, 0.8, 0.6))
	add_omni(Vector3(5, -3, 3), 9.0, Color(0.5, 0.7, 1.0))
	add_spot(Vector3(0, 6, 8), Vector3(0, 0, 0), 20.0, 30.0, Color(0.9, 1.0, 0.7))
	var mats = _material_set()
	var n = mats.size() * 6
	for i in range(n):
		var mi = add_mi(lib(i, ML.F_ALL), grid_pos(i, 12, n, 1.35, 1.45), mats[i % mats.size()])
		mi.rotation = Vector3(0.3, 0.37 * i, 0.1 * (i % 3))
	yield(settle(), "completed")
	yield(check("materials_interleaved"), "completed")

# ------------------------------------------------------------------ lights

func _light_rig():
	var lights = []
	var l = add_omni(Vector3(-5, 2, 2.5), 5.0, Color(1.0, 0.4, 0.3), 2.0)
	l.light_cull_mask = 1
	lights.append(l)
	l = add_omni(Vector3(-1, -2, 2.5), 6.0, Color(0.3, 1.0, 0.4), 2.0)
	l.light_cull_mask = 2
	lights.append(l)
	l = add_omni(Vector3(3, 2, 5), 20.0, Color(0.6, 0.6, 1.0), 1.0)
	l.shadow_enabled = true
	lights.append(l)
	l = add_omni(Vector3(6, -3, 2), 4.0, Color(1.0, 1.0, 0.3), 2.5)
	l.light_cull_mask = 4
	lights.append(l)
	l = add_spot(Vector3(-6, 5, 7), Vector3(-3, 0, 0), 15.0, 25.0, Color(1.0, 0.8, 1.0))
	l.light_cull_mask = 3
	l.shadow_enabled = true
	lights.append(l)
	l = add_spot(Vector3(5, 4, 5), Vector3(4, 1, 0), 8.0, 40.0, Color(0.7, 1.0, 1.0))
	lights.append(l)
	return lights

func scn_static_lights():
	add_env(Color(0.08, 0.08, 0.1))
	var lights = _light_rig()
	var d1 = add_dir_light(Vector3(-50, 30, 0), Color(1, 0.95, 0.9), 0.6)
	d1.light_cull_mask = 1 | 4
	d1.shadow_enabled = true
	var d2 = add_dir_light(Vector3(-20, -120, 0), Color(0.5, 0.6, 1.0), 0.5)
	d2.light_cull_mask = 2
	var d3 = add_dir_light(Vector3(-70, 200, 0), Color(1.0, 0.5, 0.5), 0.3)
	d3.light_cull_mask = 2 | 4
	var m_pix = std_material()
	var m_vtx = SpatialMaterial.new()
	m_vtx.flags_vertex_lighting = true
	m_vtx.albedo_color = Color(0.9, 0.9, 0.8)
	var m_alpha = SpatialMaterial.new()
	m_alpha.flags_transparent = true
	m_alpha.albedo_color = Color(0.8, 0.9, 1.0, 0.6)
	var layer_sets = [1, 2, 4, 3, 5, 7]
	var n = 60
	for i in range(n):
		var mat = m_pix
		if i % 5 == 1:
			mat = m_vtx
		elif i % 5 == 3:
			mat = m_alpha
		var mi = add_mi(lib(i), grid_pos(i, 10, n, 1.6, 1.7), mat)
		mi.layers = layer_sets[i % layer_sets.size()]
		mi.rotation = Vector3(0.3, 0.37 * i, 0)
	var ground = add_mi(ML.make_mesh(2, 8, 8, 1 | 8 | 64, 701), Vector3(0, 0, -1.5), m_pix)
	ground.rotation_degrees = Vector3(90, 0, 0)
	ground.scale = Vector3(30, 1, 20)
	yield(settle(), "completed")
	yield(check("light_sets"), "completed")

func scn_static_reflection_probe():
	var e = add_env(Color(0.3, 0.3, 0.35), Color(0.2, 0.3, 0.5))
	add_dir_light()
	add_omni(Vector3(0, 3, 3), 10.0, Color(1.0, 0.9, 0.7))
	var m_mirror = SpatialMaterial.new()
	m_mirror.metallic = 1.0
	m_mirror.roughness = 0.1
	m_mirror.albedo_color = Color(0.9, 0.9, 0.9)
	var m_col = std_material(Color(0.9, 0.4, 0.3))
	var p1 = ReflectionProbe.new()
	p1.translation = Vector3(-4, 0, 0)
	p1.extents = Vector3(4, 5, 5)
	p1.update_mode = ReflectionProbe.UPDATE_ONCE
	world.add_child(p1)
	var p2 = ReflectionProbe.new()
	p2.translation = Vector3(4, 0, 0)
	p2.extents = Vector3(3.5, 5, 5)
	p2.update_mode = ReflectionProbe.UPDATE_ALWAYS
	p2.box_projection = true
	world.add_child(p2)
	var n = 48
	for i in range(n):
		var mi = add_mi(lib(i), grid_pos(i, 8, n, 1.9, 1.6), m_mirror if i % 2 == 0 else m_col)
		mi.rotation = Vector3(0.3, 0.37 * i, 0)
	yield(settle(2.0), "completed")
	yield(check("two_probes"), "completed")

func scn_static_layers():
	add_env()
	add_dir_light()
	var m = std_material()
	var mu = SpatialMaterial.new()
	mu.flags_unshaded = true
	mu.albedo_color = Color(0.3, 0.8, 0.9)
	cam.cull_mask = 1 | 2 | 8
	var layer_sets = [1, 2, 4, 8, 3, 4 | 16, 1 << 19]
	var n = 56
	for i in range(n):
		var mi = add_mi(lib(i), grid_pos(i, 8, n, 1.9, 1.5), m if i % 3 else mu)
		mi.layers = layer_sets[i % layer_sets.size()]
	yield(settle(), "completed")
	yield(check("camera_cull_mask"), "completed")

# ------------------------------------------------------------------ primitive types

func scn_static_primitives():
	add_env()
	add_dir_light()
	var mu = SpatialMaterial.new()
	mu.flags_unshaded = true
	mu.vertex_color_use_as_albedo = true
	mu.flags_use_point_size = true
	mu.params_point_size = 3.0
	var ml = SpatialMaterial.new()
	ml.vertex_color_use_as_albedo = true
	ml.params_cull_mode = SpatialMaterial.CULL_DISABLED
	var prims = [Mesh.PRIMITIVE_POINTS, Mesh.PRIMITIVE_LINES, Mesh.PRIMITIVE_LINE_STRIP, Mesh.PRIMITIVE_LINE_LOOP,
			Mesh.PRIMITIVE_TRIANGLES, Mesh.PRIMITIVE_TRIANGLE_STRIP, Mesh.PRIMITIVE_TRIANGLE_FAN]
	var k = 0
	var total = prims.size() * 12
	for prim in prims:
		for combo in range(4): # indexed or not, compressed or not; three meshes of each: a run
			for j in range(3):
				var flags = 1 | 4
				if combo % 2 == 1:
					flags |= 64
				var compress = ML.C_DEFAULT if combo < 2 else ML.C_NONE
				var mesh = ML.make_prim_mesh(prim, 5 + (combo * 3 + j) * 7, flags, k, compress)
				var mat = mu
				if prim >= Mesh.PRIMITIVE_TRIANGLES and combo >= 2:
					mat = ml
				var mi = add_mi(mesh, grid_pos(k, 12, total, 1.35, 1.6), mat)
				mi.rotation = Vector3(0.5, 0.3 * k, 0)
				k += 1
	yield(settle(), "completed")
	yield(check("all_primitive_types"), "completed")

# ------------------------------------------------------------------ transforms

func _transform_kinds(i):
	var kinds = []
	kinds.append(Transform(Basis(), Vector3(0, 0, 0)))
	kinds.append(Transform(Basis(Vector3(0.3, 1, 0.2).normalized(), 0.9 + i), Vector3()))
	kinds.append(Transform(Basis().scaled(Vector3(1.4, 0.5, 0.9)), Vector3()))
	kinds.append(Transform(Basis().scaled(Vector3(-1, 1, 1)), Vector3()))
	kinds.append(Transform(Basis(Vector3(1, 0.5, 0).normalized(), 0.7).scaled(Vector3(1, -1.2, 0.8)), Vector3()))
	kinds.append(Transform(Basis().scaled(Vector3(-1, -1, -1)), Vector3()))
	kinds.append(Transform(Basis(Vector3(1, 0, 0), Vector3(0.6, 1, 0), Vector3(0, 0.3, 1)), Vector3())) # shear
	kinds.append(Transform(Basis().scaled(Vector3(1, 0.002, 1)).rotated(Vector3(1, 0, 0), 0.8), Vector3()))
	return kinds

func scn_static_transforms():
	add_env()
	add_dir_light()
	add_omni(Vector3(0, 0, 6), 14.0, Color(1.0, 0.8, 0.6))
	var m = std_material()
	var nmesh = 10
	var nk = 8
	for i in range(nmesh):
		var kinds = _transform_kinds(i)
		for j in range(nk):
			var idx = j * nmesh + i
			var mi = add_mi(lib(i), Vector3(), m)
			var t = kinds[j]
			t.origin = grid_pos(idx, nmesh, nmesh * nk, 1.6, 1.4)
			mi.transform = t
	# A scaled and rotated parent with children: the instance transform is the product.
	var parent = Spatial.new()
	parent.transform = Transform(Basis(Vector3(0, 0, 1), 0.3).scaled(Vector3(0.8, -0.9, 1.1)), Vector3(0, 0, 3))
	world.add_child(parent)
	for i in range(6):
		add_mi(lib(20 + i), Vector3(i * 1.3 - 3.2, 0, 0), m, parent)
	yield(settle(), "completed")
	yield(check("transform_kinds"), "completed")

func scn_static_large_coords():
	add_env()
	add_dir_light()
	var org = Vector3(65536.5, -20000.25, 131072.75)
	cam.translation = org + Vector3(0, 0, 14)
	add_omni(org + Vector3(0, 0, 6), 14.0, Color(1.0, 0.8, 0.6))
	var m = std_material()
	m.params_cull_mode = SpatialMaterial.CULL_DISABLED
	var m2 = std_material(Color(0.3, 0.6, 1.0))
	m2.params_cull_mode = SpatialMaterial.CULL_DISABLED
	var n = 48
	for i in range(n):
		var mi = add_mi(lib(i), org + grid_pos(i, 8, n, 1.9, 1.6), m if i % 2 else m2)
		mi.rotation = Vector3(0.3, 0.37 * i, 0.2)
	# Sheets that nearly coincide: which one wins a pixel depends on the last bits of the depth.
	for i in range(6):
		var a = add_mi(ML.make_mesh(2, 5 + i, 4, 1 | 8 | 64, 300 + i), org + Vector3(i * 2.6 - 6.5, 0, 2.0), m)
		var b = add_mi(ML.make_mesh(2, 3, 7 + i, 1 | 8 | 64, 300 + i), org + Vector3(i * 2.6 - 6.5, 0.001, 2.0), m2)
		a.rotation = Vector3(1.1, 0.2 * i, 0.3)
		b.rotation = Vector3(1.1, 0.2 * i, 0.3)
		a.scale = Vector3(2.2, 1, 2.2)
		b.scale = Vector3(2.2, 1, 2.2)
	yield(settle(), "completed")
	yield(check("far_from_origin"), "completed")

# Exactly coplanar surfaces of different meshes: every pixel is a depth tie or near tie, so the
# picture changes with the last bit of any vertex position. One of each pair is drawn from the
# pool; the other one is drawn from the pool too, by automatic instancing, by a MultiMesh, with a
# skeleton, or the normal way (more instances than get a copy).
func scn_static_zfight():
	add_env()
	add_dir_light()
	var ma = std_material(Color(1.0, 0.5, 0.3))
	ma.params_cull_mode = SpatialMaterial.CULL_DISABLED
	var mb = std_material(Color(0.3, 0.6, 1.0))
	mb.flags_unshaded = true
	mb.params_cull_mode = SpatialMaterial.CULL_DISABLED
	var rot = Vector3(1.05, 0.35, 0.25)
	var sc = Vector3(2.4, 1, 2.0)
	var col = 0
	# pool against pool
	for i in range(5):
		var p = Vector3(i * 2.7 - 5.4, 4.2, 0)
		var a = add_mi(ML.make_mesh(2, 4 + i, 3, 1 | 8 | 64, 500), p, ma)
		var b = add_mi(ML.make_mesh(2, 3, 5 + i, 1 | 8 | 64, 500), p, mb)
		a.rotation = rot
		b.rotation = rot
		a.scale = sc
		b.scale = sc
	# pool against automatic instancing (the same mesh and material five times)
	var inst_mesh = ML.make_mesh(2, 6, 5, 1 | 8 | 64, 500)
	for i in range(5):
		var p = Vector3(i * 2.7 - 5.4, 1.4, 0)
		var a = add_mi(ML.make_mesh(2, 4 + i, 4, 1 | 8 | 64, 500), p, ma)
		var b = add_mi(inst_mesh, p, mb)
		a.rotation = rot
		b.rotation = rot
		a.scale = sc
		b.scale = sc
	# pool against a MultiMesh
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = ML.make_mesh(2, 5, 6, 1 | 8 | 64, 500)
	mm.instance_count = 5
	for i in range(5):
		var p = Vector3(i * 2.7 - 5.4, -1.4, 0)
		var a = add_mi(ML.make_mesh(2, 3 + i, 4, 1 | 8 | 64, 500), p, ma)
		a.rotation = rot
		a.scale = sc
		mm.set_instance_transform(i, a.transform)
	var mmi = MultiMeshInstance.new()
	mmi.multimesh = mm
	mmi.material_override = mb
	world.add_child(mmi)
	# pool against more instances of one mesh than get a copy (drawn the normal way), each with
	# a material of its own so that automatic instancing leaves them alone
	var many_mesh = ML.make_mesh(2, 4, 6, 1 | 8 | 64, 500)
	for i in range(20):
		var p = Vector3((i % 10) * 1.5 - 6.8, -4.0 - (i / 10) * 1.2, 0)
		var a = add_mi(ML.make_mesh(2, 3 + i % 5, 3 + i / 5, 1 | 8 | 64, 500), p, ma)
		var mx = std_material(Color(0.3 + 0.03 * i, 0.9 - 0.03 * i, 0.5))
		mx.params_cull_mode = SpatialMaterial.CULL_DISABLED
		var b = add_mi(many_mesh, p, mx)
		a.rotation = rot
		b.rotation = rot
		a.scale = Vector3(1.3, 1, 1.0)
		b.scale = Vector3(1.3, 1, 1.0)
	yield(settle(), "completed")
	yield(check("coplanar"), "completed")

func scn_static_cull():
	add_env()
	add_dir_light()
	add_omni(Vector3(0, 0, 6), 14.0, Color(1.0, 0.8, 0.6))
	var mats = []
	for mode in [SpatialMaterial.CULL_BACK, SpatialMaterial.CULL_FRONT, SpatialMaterial.CULL_DISABLED]:
		var m = std_material(Color(0.9, 0.6 + 0.1 * mode, 0.5))
		m.params_cull_mode = mode
		mats.append(m)
	var d = add_dir_light(Vector3(-30, -60, 0), Color(0.6, 0.7, 1.0), 0.5)
	d.shadow_enabled = true
	var n = 72
	for i in range(n):
		# open shapes (2: sheet, 3: cone) show their back faces
		var mesh = ML.make_mesh(2 + i % 2, 4 + i % 6, 3 + i % 5, 1 | 8 | 64, 400 + i)
		var mi = add_mi(mesh, grid_pos(i, 12, n, 1.35, 1.6), mats[i % 3])
		mi.rotation = Vector3(0.6, 0.5 * i, 0.3)
		if (i / 3) % 2 == 1:
			mi.scale = Vector3(-1, 1, 1)
		if (i / 6) % 2 == 1:
			mi.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	yield(settle(), "completed")
	yield(check("cull_modes_and_mirroring"), "completed")

# ------------------------------------------------------------------ transparency

const SCREEN_READER = """
shader_type spatial;
render_mode unshaded;
void fragment() {
	vec3 c = texture(SCREEN_TEXTURE, SCREEN_UV + vec2(0.01, 0.0)).rgb;
	ALBEDO = vec3(1.0) - c * 0.8;
}
"""

const DEPTH_READER = """
shader_type spatial;
render_mode unshaded;
void fragment() {
	float d = texture(DEPTH_TEXTURE, SCREEN_UV).r;
	vec4 up = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
	float z = -up.z / up.w;
	ALBEDO = vec3(fract(z * 0.5), 0.3, 0.6);
	ALPHA = 0.7;
}
"""

func _transparent_set():
	var atex = ML.make_texture(64, 4, true)
	var mats = []
	var m
	m = SpatialMaterial.new() # 0 alpha blend
	m.flags_transparent = true
	m.albedo_color = Color(1.0, 0.5, 0.3, 0.5)
	mats.append(m)
	m = SpatialMaterial.new() # 1 additive
	m.flags_transparent = true
	m.params_blend_mode = SpatialMaterial.BLEND_MODE_ADD
	m.albedo_color = Color(0.3, 0.6, 1.0, 0.5)
	mats.append(m)
	m = SpatialMaterial.new() # 2 subtract
	m.flags_transparent = true
	m.params_blend_mode = SpatialMaterial.BLEND_MODE_SUB
	m.albedo_color = Color(0.2, 0.4, 0.1, 0.5)
	mats.append(m)
	m = SpatialMaterial.new() # 3 multiply
	m.flags_transparent = true
	m.params_blend_mode = SpatialMaterial.BLEND_MODE_MUL
	m.albedo_color = Color(0.9, 0.6, 0.9, 1.0)
	mats.append(m)
	m = SpatialMaterial.new() # 4 alpha scissor
	m.params_use_alpha_scissor = true
	m.params_alpha_scissor_threshold = 0.5
	m.albedo_texture = atex
	mats.append(m)
	m = SpatialMaterial.new() # 5 alpha with depth prepass
	m.flags_transparent = true
	m.params_depth_draw_mode = SpatialMaterial.DEPTH_DRAW_ALPHA_OPAQUE_PREPASS
	m.albedo_texture = atex
	mats.append(m)
	m = SpatialMaterial.new() # 6 no depth test
	m.flags_no_depth_test = true
	m.flags_transparent = true
	m.albedo_color = Color(0.9, 0.9, 0.2, 0.4)
	mats.append(m)
	mats.append(_shader_material(SCREEN_READER)) # 7
	mats.append(_shader_material(DEPTH_READER)) # 8
	m = SpatialMaterial.new() # 9 refraction
	m.refraction_enabled = true
	m.refraction_scale = 0.08
	m.normal_enabled = true
	m.normal_texture = ML.make_normal_texture(64, 2)
	m.albedo_color = Color(0.8, 1.0, 0.9, 0.3)
	m.flags_transparent = true
	mats.append(m)
	m = SpatialMaterial.new() # 10 proximity fade
	m.flags_transparent = true
	m.proximity_fade_enable = true
	m.proximity_fade_distance = 0.6
	m.albedo_color = Color(1.0, 0.2, 0.8, 0.9)
	mats.append(m)
	m = SpatialMaterial.new() # 11 distance fade, pixel alpha
	m.flags_transparent = true
	m.distance_fade_mode = SpatialMaterial.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 16.0
	m.distance_fade_max_distance = 10.0
	m.albedo_color = Color(0.2, 1.0, 0.8, 1.0)
	mats.append(m)
	m = SpatialMaterial.new() # 12 distance fade, object dither (opaque list)
	m.distance_fade_mode = SpatialMaterial.DISTANCE_FADE_OBJECT_DITHER
	m.distance_fade_min_distance = 17.0
	m.distance_fade_max_distance = 9.0
	m.albedo_color = Color(0.9, 0.9, 0.9, 1.0)
	mats.append(m)
	m = SpatialMaterial.new() # 13 alpha blend drawn later (priority)
	m.flags_transparent = true
	m.render_priority = 2
	m.albedo_color = Color(0.5, 1.0, 0.5, 0.4)
	mats.append(m)
	m = SpatialMaterial.new() # 14 alpha, unshaded, both sides, always writes depth
	m.flags_transparent = true
	m.flags_unshaded = true
	m.params_cull_mode = SpatialMaterial.CULL_DISABLED
	m.params_depth_draw_mode = SpatialMaterial.DEPTH_DRAW_ALWAYS
	m.albedo_color = Color(0.4, 0.4, 1.0, 0.5)
	mats.append(m)
	return mats

func _transparent_scene(n):
	add_env(Color(0.3, 0.3, 0.35), Color(0.15, 0.16, 0.2))
	add_dir_light()
	add_omni(Vector3(0, 2, 6), 14.0, Color(1.0, 0.8, 0.6))
	var mats = _transparent_set()
	var opaque = std_material()
	# backdrop
	for i in range(24):
		var mi = add_mi(lib(i), grid_pos(i, 8, 24, 2.0, 2.0, -3.0), opaque)
		mi.scale = Vector3(1.6, 1.6, 1.6)
	var objs = []
	for i in range(n):
		var p = Vector3(prand(i, 1) * 15.0 - 7.5, prand(i, 2) * 10.0 - 5.0, prand(i, 3) * 5.0 - 2.0)
		var mi = add_mi(lib(40 + i, ML.F_ALL), p, mats[i % mats.size()])
		mi.rotation = Vector3(prand(i, 4) * 3.0, prand(i, 5) * 3.0, 0)
		mi.scale = Vector3(1.5, 1.5, 1.5)
		objs.append(mi)
	return {"mats": mats, "objs": objs}

func scn_static_transparency():
	_transparent_scene(150)
	yield(settle(), "completed")
	yield(check("blend_modes_and_readers"), "completed")

# Many alpha blended objects of one material, in a tight cluster: drawn back to front, the
# result depends on the order.
func scn_static_alpha_order():
	add_env(Color(0.5, 0.5, 0.5), Color(0.2, 0.2, 0.2))
	var mats = []
	for c in [Color(1, 0.2, 0.2, 0.5), Color(0.2, 1, 0.2, 0.5), Color(0.2, 0.2, 1, 0.5)]:
		var m = SpatialMaterial.new()
		m.flags_transparent = true
		m.flags_unshaded = true
		m.params_cull_mode = SpatialMaterial.CULL_DISABLED
		m.albedo_color = c
		mats.append(m)
	for i in range(90):
		var p = Vector3(prand(i, 1) * 9.0 - 4.5, prand(i, 2) * 7.0 - 3.5, prand(i, 3) * 6.0 - 3.0)
		var mi = add_mi(lib(i), p, mats[0] if i < 60 else mats[1 + i % 2])
		mi.rotation = Vector3(prand(i, 4) * 3.0, prand(i, 5) * 3.0, 0)
		mi.scale = Vector3(2.5, 2.5, 2.5)
	yield(settle(), "completed")
	yield(check("back_to_front"), "completed")

# ------------------------------------------------------------------ custom shaders

const SH_WORLD_VERTEX = """
shader_type spatial;
varying vec3 wpos;
void vertex() {
	wpos = (WORLD_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX += NORMAL * 0.05 * sin(wpos.x * 3.0);
}
void fragment() {
	ALBEDO = fract(wpos * 0.5);
}
"""

const SH_WORLD_FRAGMENT = """
shader_type spatial;
void fragment() {
	ALBEDO = fract(abs(WORLD_MATRIX[3].xyz) * 0.37) * 0.8 + 0.1;
}
"""

const SH_WORLD_LIGHT = """
shader_type spatial;
void fragment() {
	ALBEDO = vec3(0.8);
}
void light() {
	DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * ALBEDO * (0.3 + fract(abs(WORLD_MATRIX[3].xyz) * 0.21));
}
"""

const SH_VERTEX_ID = """
shader_type spatial;
render_mode unshaded;
varying vec3 col;
void vertex() {
	col = vec3(float(VERTEX_ID % 7) / 6.0, float(VERTEX_ID % 3) / 2.0, float(VERTEX_ID % 11) / 10.0);
}
void fragment() {
	ALBEDO = col;
}
"""

const SH_INSTANCE = """
shader_type spatial;
render_mode unshaded;
varying vec3 col;
void vertex() {
	col = vec3(float(INSTANCE_ID % 5) / 4.0, INSTANCE_CUSTOM.x + 0.3, INSTANCE_CUSTOM.y + 0.6);
}
void fragment() {
	ALBEDO = col;
}
"""

const SH_MODELVIEW_WRITE = """
shader_type spatial;
void vertex() {
	MODELVIEW_MATRIX = INV_CAMERA_MATRIX * WORLD_MATRIX * mat4(vec4(1.2, 0.0, 0.0, 0.0), vec4(0.2, 0.8, 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.1, 0.0, 1.0));
}
void fragment() {
	ALBEDO = vec3(0.9, 0.7, 0.3);
}
"""

const SH_WORLD_COORDS = """
shader_type spatial;
render_mode world_vertex_coords;
void vertex() {
	VERTEX.y += sin(VERTEX.x * 3.0) * 0.1;
}
void fragment() {
	ALBEDO = vec3(0.4, 0.8, 0.9);
}
"""

const SH_SKIP_TRANSFORM = """
shader_type spatial;
render_mode skip_vertex_transform;
void vertex() {
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX * vec3(1.0, 1.2, 1.0), 1.0)).xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	ALBEDO = vec3(0.9, 0.4, 0.8);
}
"""

const SH_TIME = """
shader_type spatial;
void vertex() {
	VERTEX.y += sin(TIME * 3.0 + VERTEX.x * 6.0) * 0.12;
}
void fragment() {
	ALBEDO = vec3(0.5 + 0.5 * sin(TIME), 0.6, 0.4);
}
"""

const SH_POSITION = """
shader_type spatial;
render_mode unshaded;
void vertex() {
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX * 0.9, 1.0);
}
void fragment() {
	ALBEDO = vec3(0.2, 0.9, 0.5);
}
"""

const SH_VARYING_MATRIX = """
shader_type spatial;
render_mode unshaded;
varying mat4 wm;
void vertex() {
	wm = WORLD_MATRIX;
}
void fragment() {
	ALBEDO = fract(abs(wm[3].xyz) * 0.31) * 0.8 + 0.1;
}
"""

const SH_PROJECTION_WRITE = """
shader_type spatial;
void vertex() {
	PROJECTION_MATRIX[0][0] *= 0.9;
	UV = (WORLD_MATRIX * vec4(VERTEX, 1.0)).xy;
}
void fragment() {
	ALBEDO = vec3(fract(UV), 0.5);
}
"""

const SH_CAMERA_WORLD = """
shader_type spatial;
void fragment() {
	vec3 w = (CAMERA_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ALBEDO = fract(w * 0.7);
}
"""

const SH_NORMAL_MATRIX = """
shader_type spatial;
render_mode ensure_correct_normals, vertex_lighting;
void vertex() {
	COLOR.rgb = normalize((WORLD_MATRIX * vec4(NORMAL, 0.0)).xyz) * 0.5 + 0.5;
}
void fragment() {
	ALBEDO = COLOR.rgb;
}
"""

func _custom_shader_scene():
	add_env()
	add_dir_light()
	add_omni(Vector3(0, 2, 6), 14.0, Color(1.0, 0.8, 0.6))
	var mats = []
	for code in [SH_WORLD_VERTEX, SH_WORLD_FRAGMENT, SH_WORLD_LIGHT, SH_VERTEX_ID, SH_INSTANCE, SH_MODELVIEW_WRITE,
			SH_WORLD_COORDS, SH_SKIP_TRANSFORM, SH_TIME, SH_POSITION, SH_VARYING_MATRIX, SH_PROJECTION_WRITE,
			SH_CAMERA_WORLD, SH_NORMAL_MATRIX]:
		mats.append(_shader_material(code))
	var tex = ML.make_texture(64, 1)
	for mode in [SpatialMaterial.BILLBOARD_ENABLED, SpatialMaterial.BILLBOARD_FIXED_Y, SpatialMaterial.BILLBOARD_PARTICLES]:
		var m = SpatialMaterial.new()
		m.params_billboard_mode = mode
		m.params_billboard_keep_scale = true
		m.albedo_texture = tex
		mats.append(m)
	var m_fixed = SpatialMaterial.new()
	m_fixed.flags_fixed_size = true
	m_fixed.albedo_color = Color(0.9, 0.9, 0.2)
	mats.append(m_fixed)
	# Two materials on one shader: the uniforms differ, the program does not.
	var shared = Shader.new()
	shared.code = "shader_type spatial;\nuniform vec4 tint : hint_color;\nvoid vertex() { VERTEX += NORMAL * 0.02; }\nvoid fragment() { ALBEDO = tint.rgb; }\n"
	for c in [Color(1, 0.3, 0.3), Color(0.3, 0.3, 1)]:
		var m = ShaderMaterial.new()
		m.shader = shared
		m.set_shader_param("tint", c)
		mats.append(m)
	var per = 5
	var n = mats.size() * per
	var objs = []
	for i in range(n):
		var mi = add_mi(lib(i, ML.F_ALL), grid_pos(i, 10, n, 1.6, 1.15), mats[i / per])
		mi.rotation = Vector3(0.3, 0.37 * i, 0.1)
		if i % per == 3:
			mi.scale = Vector3(-0.8, 1.1, 0.9)
		if mats[i / per] == m_fixed:
			mi.scale = Vector3(0.06, 0.06, 0.06) # drawn at a fixed size on screen
		if xproc != "" and mats[i / per] == mats[8]:
			mi.visible = false # TIME stops at a value that is not the same in two runs
		objs.append(mi)
	# A billboard material of the particles kind on real particles as well.
	var cp = CPUParticles.new()
	cp.mesh = lib(3, ML.F_ALL)
	cp.amount = 12
	cp.lifetime = 4.0
	cp.preprocess = 2.0
	cp.gravity = Vector3(0, 0, 0)
	cp.initial_velocity = 0.5
	cp.spread = 180.0
	cp.scale_amount = 0.4
	cp.translation = Vector3(6.5, -4.5, 2)
	cp.material_override = mats[16]
	cp.visible = xproc == ""
	world.add_child(cp)
	return {"mats": mats, "objs": objs}

func scn_static_custom_shaders():
	_custom_shader_scene()
	# Let TIME and the particles run a little, then stop the clock: TIME is frozen for the check.
	yield(secs(0.6), "completed")
	Engine.time_scale = 0.0
	yield(settle(), "completed")
	yield(check("shader_builtins_time_frozen"), "completed")
	Engine.time_scale = 1.0

# ------------------------------------------------------------------ copies, instancing, skeletons, blend shapes

func make_skinned_mesh(sd):
	return ML.make_mesh(3, 6, 8, 1 | 8 | 32 | 64, sd)

func make_skeleton(parent, pos):
	var sk = Skeleton.new()
	sk.add_bone("b0")
	sk.add_bone("b1")
	sk.set_bone_parent(1, 0)
	sk.add_bone("b2")
	sk.set_bone_parent(2, 1)
	sk.set_bone_rest(0, Transform(Basis(), Vector3(0, 0.5, 0)))
	sk.set_bone_rest(1, Transform(Basis(), Vector3(0, -0.5, 0)))
	sk.set_bone_rest(2, Transform(Basis(), Vector3(0, -0.5, 0)))
	sk.translation = pos
	parent.add_child(sk)
	sk.set_bone_pose(1, Transform(Basis(Vector3(0, 0, 1), 0.5), Vector3()))
	sk.set_bone_pose(2, Transform(Basis(Vector3(1, 0, 0), -0.6), Vector3(0.1, 0, 0)))
	return sk

func make_blend_mesh(sd):
	var m = ArrayMesh.new()
	m.add_blend_shape("grow")
	m.add_blend_shape("twist")
	m.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_RELATIVE
	var base = ML.make_arrays(0, 8, 6, 1 | 8 | 64, sd)
	var t1 = ML.make_arrays(0, 8, 6, 1 | 8, sd)
	var t2 = ML.make_arrays(0, 8, 6, 1 | 8, sd)
	var v1 = PoolVector3Array()
	var v2 = PoolVector3Array()
	var bv = base[Mesh.ARRAY_VERTEX]
	for i in range(bv.size()):
		v1.append(bv[i] * 1.5)
		v2.append(bv[i].rotated(Vector3(0, 1, 0), bv[i].y * 2.0))
	# blend shape arrays: same vertices in the same order as the indexed base, without the index
	t1 = base.duplicate()
	t1[Mesh.ARRAY_INDEX] = null
	t1[Mesh.ARRAY_VERTEX] = v1
	t2 = base.duplicate()
	t2[Mesh.ARRAY_INDEX] = null
	t2[Mesh.ARRAY_VERTEX] = v2
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, base, [t1, t2])
	return m

func scn_static_copies():
	add_env()
	add_dir_light()
	add_omni(Vector3(0, 2, 6), 14.0, Color(1.0, 0.8, 0.6))
	var m = std_material()
	var mats = []
	for i in range(8):
		mats.append(std_material(Color(0.4 + 0.07 * i, 0.9 - 0.06 * i, 0.6)))
	var idx = 0
	var total = 190
	# 40 instances of one mesh and one material: automatic instancing
	for i in range(40):
		add_mi(lib(1), grid_pos(idx, 19, total, 0.86, 1.1), m)
		idx += 1
	# 24 instances of one mesh, three per material: no instancing, 16 get a copy, 8 do not
	for i in range(24):
		add_mi(lib(2), grid_pos(idx, 19, total, 0.86, 1.1), mats[i % 8])
		idx += 1
	# identical content in separate mesh resources
	for i in range(12):
		add_mi(ML.make_mesh(1, 6, 5, 1 | 8 | 64, 77), grid_pos(idx, 19, total, 0.86, 1.1), m)
		idx += 1
	# pairs and triples of one mesh (too short for instancing)
	for i in range(18):
		add_mi(lib(10 + i / 3), grid_pos(idx, 19, total, 0.86, 1.1), m)
		idx += 1
	# distinct meshes with the same material around them
	for i in range(40):
		add_mi(lib(30 + i), grid_pos(idx, 19, total, 0.86, 1.1), m if i % 2 else mats[i % 8])
		idx += 1
	# a MultiMesh of a mesh that also is drawn by MeshInstances
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = lib(2)
	mm.instance_count = 19
	for i in range(19):
		mm.set_instance_transform(i, Transform(Basis(Vector3(0, 1, 0), 0.3 * i), grid_pos(idx, 19, total, 0.86, 1.1)))
		idx += 1
	var mmi = MultiMeshInstance.new()
	mmi.multimesh = mm
	mmi.material_override = m
	world.add_child(mmi)
	# skinned meshes, the same mesh without a skeleton, and meshes with blend shapes
	var skm = make_skinned_mesh(5)
	for i in range(6):
		var sk = make_skeleton(world, grid_pos(idx, 19, total, 0.86, 1.1))
		var mi = MeshInstance.new()
		mi.mesh = skm if i < 3 else make_skinned_mesh(6 + i)
		mi.material_override = m
		sk.add_child(mi)
		mi.skeleton = NodePath("..")
		sk.set_bone_pose(1, Transform(Basis(Vector3(0, 0, 1), 0.3 * i), Vector3()))
		idx += 1
	for i in range(6):
		add_mi(skm if i < 3 else make_skinned_mesh(20 + i), grid_pos(idx, 19, total, 0.86, 1.1), m)
		idx += 1
	var bm = make_blend_mesh(9)
	for i in range(12):
		var mi = add_mi(bm if i < 6 else make_blend_mesh(10 + i), grid_pos(idx, 19, total, 0.86, 1.1), m)
		if i % 3 != 2:
			mi.set("blend_shapes/grow", 0.2 * (i % 4))
			mi.set("blend_shapes/twist", 0.3 * (i % 3))
		idx += 1
	yield(settle(), "completed")
	yield(check("copies_instancing_skin_blend"), "completed")

# ------------------------------------------------------------------ depth prepass (through contact shadows)

func scn_static_prepass_contact_shadow():
	add_env()
	var d = add_dir_light()
	d.shadow_enabled = true
	d.shadow_contact = 0.4
	var o = add_omni(Vector3(0, 2, 6), 14.0, Color(1.0, 0.8, 0.6))
	o.shadow_enabled = true
	var m = std_material()
	var m2 = std_material(Color(0.4, 0.7, 1.0))
	var n = 60
	for i in range(n):
		var mi = add_mi(lib(i), grid_pos(i, 10, n, 1.6, 1.6), m if i % 3 else m2)
		mi.rotation = Vector3(0.3, 0.37 * i, 0.2)
	var big = add_mi(lib_big(0), Vector3(0, 0, -2), m2)
	big.scale = Vector3(6, 6, 6)
	yield(settle(), "completed")
	yield(check("depth_prepass_then_merged_colour_pass"), "completed")

# ------------------------------------------------------------------ viewports and cameras

func scn_static_viewports():
	add_env()
	add_dir_light()
	add_omni(Vector3(0, 2, 6), 14.0, Color(1.0, 0.8, 0.6))
	var m = std_material()
	var m2 = std_material(Color(1.0, 0.6, 0.3))
	var n = 48
	for i in range(n):
		var mi = add_mi(lib(i), grid_pos(i, 8, n, 1.6, 1.5) + Vector3(-2.5, 0, 0), m if i % 2 else m2)
		mi.layers = 1 if i % 3 else 2
		mi.rotation = Vector3(0.3, 0.37 * i, 0.2)
	var screens = []
	for v in range(3):
		var vp = Viewport.new()
		vp.size = Vector2(256, 192)
		vp.render_target_update_mode = Viewport.UPDATE_ALWAYS
		vp.render_target_v_flip = true
		world.add_child(vp)
		var c2 = Camera.new()
		vp.add_child(c2)
		c2.look_at_from_position(Vector3(10 - 8 * v, 6, 10), Vector3(-2.5, 0, 0), Vector3(0, 1, 0))
		c2.fov = 60
		c2.current = true
		if v == 1:
			c2.cull_mask = 1 # sees two thirds of the objects
		else:
			c2.cull_mask = 3
		if v == 2:
			vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
		var quad = QuadMesh.new()
		quad.size = Vector2(4.2, 3.2)
		var sm = SpatialMaterial.new()
		sm.flags_unshaded = true
		sm.albedo_texture = vp.get_texture()
		var s = add_mi(quad, Vector3(6.0, 3.6 - 3.5 * v, 0), sm)
		s.layers = 4 # not seen by the other cameras
		screens.append(s)
	yield(settle(), "completed")
	yield(check("three_extra_viewports"), "completed")

# ------------------------------------------------------------------ environment effects

func scn_static_env_effects():
	var e = add_env(Color(0.3, 0.3, 0.35), Color(0.15, 0.16, 0.2))
	var sky = ProceduralSky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	e.background_mode = Environment.BG_SKY
	e.background_sky = sky
	e.ambient_light_sky_contribution = 0.7
	e.ssao_enabled = true
	e.glow_enabled = true
	e.glow_bloom = 0.2
	e.dof_blur_far_enabled = true
	e.dof_blur_far_distance = 16.0
	e.dof_blur_far_amount = 0.05
	e.fog_enabled = true
	e.fog_depth_begin = 8.0
	e.fog_depth_end = 40.0
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ss_reflections_enabled = true
	add_dir_light()
	add_omni(Vector3(0, 2, 6), 14.0, Color(1.0, 0.8, 0.6))
	var mats = _material_set()
	var n = 64
	for i in range(n):
		var mi = add_mi(lib(i, ML.F_ALL), grid_pos(i, 8, n, 2.0, 1.4), mats[(i * 5) % mats.size()])
		mi.rotation = Vector3(0.3, 0.37 * i, 0.2)
	var floor_m = SpatialMaterial.new()
	floor_m.metallic = 0.9
	floor_m.roughness = 0.15
	var ground = add_mi(ML.make_mesh(2, 8, 8, 1 | 8 | 64, 701), Vector3(0, -6.0, 0), floor_m)
	ground.scale = Vector3(40, 1, 40)
	yield(settle(1.8), "completed")
	yield(check("sky_ssao_glow_dof_fog_ssr"), "completed")

# ------------------------------------------------------------------ lightmap and GI probe (every element its own run)

func scn_static_lightmap_gi():
	add_env()
	add_dir_light()
	var m = std_material()
	var n = 40
	var objs = []
	for i in range(n):
		var mi = add_mi(lib(i, 1 | 8 | 16 | 64), grid_pos(i, 8, n, 1.9, 1.6), m)
		mi.rotation = Vector3(0.3, 0.37 * i, 0.2)
		objs.append(mi)
	yield(frames(2), "completed")
	# Half of the left objects get a lightmap, set up through the server as a baked lightmap would.
	var lm_tex = ML.make_texture(64, 9)
	var capture = VisualServer.lightmap_capture_create()
	var capture_inst = VisualServer.instance_create2(capture, world.get_world().scenario)
	for i in range(n):
		if i % 8 < 2:
			VisualServer.instance_set_use_lightmap(objs[i].get_instance(), capture_inst, lm_tex.get_rid(), -1, Rect2(0.1 * (i % 3), 0.1, 0.5, 0.5))
	# A GI probe over the right half.
	var probe = GIProbe.new()
	probe.subdiv = GIProbe.SUBDIV_64
	probe.extents = Vector3(4, 5, 4)
	probe.translation = Vector3(4.5, 0, 0)
	world.add_child(probe)
	probe.bake(world)
	yield(settle(1.6), "completed")
	yield(check("lightmapped_and_gi_probe_instances"), "completed")
	for i in range(n):
		if i % 8 < 2:
			VisualServer.instance_set_use_lightmap(objs[i].get_instance(), RID(), RID(), -1, Rect2(0, 0, 1, 1))
	VisualServer.free_rid(capture_inst)
	VisualServer.free_rid(capture)
	yield(watch("lightmaps_removed", 0.6), "completed")
