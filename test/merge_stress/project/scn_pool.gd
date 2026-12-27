extends "res://scn_mutate.gd"
# Pool limits, very large surfaces, very many objects, and the long random run.

# A plain bumpy grid with every vertex array, uncompressed: 72 bytes per vertex.
func _fat_grid_mesh(n, sd):
	# The arrays get their size first: appending one element at a time copies the whole array
	# every time under AddressSanitizer.
	var count = n * n
	var verts = PoolVector3Array()
	var normals = PoolVector3Array()
	var tangents = PoolRealArray()
	var colors = PoolColorArray()
	var uvs = PoolVector2Array()
	var uv2s = PoolVector2Array()
	var idx = PoolIntArray()
	verts.resize(count)
	normals.resize(count)
	tangents.resize(count * 4)
	colors.resize(count)
	uvs.resize(count)
	uv2s.resize(count)
	var inv = 1.0 / (n - 1)
	var k = 0
	for j in range(n):
		var v = j * inv
		for i in range(n):
			var u = i * inv
			verts[k] = Vector3(u - 0.5, 0.03 * sin(u * 20.0 + sd) * sin(v * 17.0), v - 0.5)
			normals[k] = Vector3(0, 1, 0)
			tangents[k * 4] = 1.0
			tangents[k * 4 + 1] = 0.0
			tangents[k * 4 + 2] = 0.0
			tangents[k * 4 + 3] = 1.0
			colors[k] = Color(u, v, 0.5, 1.0)
			uvs[k] = Vector2(u * 4.0, v * 4.0)
			uv2s[k] = Vector2(u, v)
			k += 1
	# a band of triangles is enough to see it; the vertex data is what counts here
	var cols = int(ceil((n - 1) / 3.0))
	idx.resize((n - 1) * cols * 6)
	k = 0
	for j in range(n - 1):
		for i in range(0, n - 1, 3):
			var a = j * n + i
			idx[k] = a
			idx[k + 1] = a + 1
			idx[k + 2] = a + n
			idx[k + 3] = a + 1
			idx[k + 4] = a + n + 1
			idx[k + 5] = a + n
			k += 6
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = idx
	var m = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], 0)
	return m

func scn_static_big_surfaces():
	_b = base_scene(24, 8)
	var m2 = std_material(Color(1.0, 0.7, 0.4))
	m2.vertex_color_use_as_albedo = true
	m2.params_cull_mode = SpatialMaterial.CULL_DISABLED
	# vertex bytes: 353^2*72 = 8.97 MB (over the page size: never pooled), 322^2*72 = 7.47 MB
	# (a page of its own), two of 264^2*72 = 5.02 MB (cannot share a page)
	var sizes = [353, 322] if slow_mode else [353, 322, 264, 264]
	for i in range(sizes.size()):
		var mesh = _fat_grid_mesh(sizes[i], i)
		var bytes = VisualServer.mesh_surface_get_array_len(mesh.get_rid(), 0)
		note("big surface %d: %d vertices" % [i, bytes])
		var mi = add_mi(mesh, Vector3(i * 3.6 - 5.4, 4.4, 1.5), m2)
		mi.rotation = Vector3(1.2, 0.2 * i, 0)
		mi.scale = Vector3(3, 3, 3)
		var mj = add_mi(mesh, Vector3(i * 3.6 - 5.4, -4.4, 1.5), m2)
		mj.rotation = Vector3(-1.2, 0.3 * i, 0)
		mj.scale = Vector3(3, 3, 3)
	yield(settle(2.0), "completed")
	yield(check("surfaces_around_8mb"), "completed")
	_b.objs[3].translation += Vector3(0, 0, 1)
	yield(watch("one_small_object_moved", 0.8), "completed")

# ------------------------------------------------------------------ a small budget (run with rendering/gles3/merge_draws_pool_mb=1)

func _ring_scene(n, per_ring, radius):
	add_env()
	add_dir_light()
	add_dir_light(Vector3(-30, 150, 0), Color(0.6, 0.7, 1.0), 0.6)
	var mats = [std_material(), std_material(Color(1.0, 0.6, 0.3)), std_material(Color(0.4, 0.7, 1.0))]
	cam.translation = Vector3(0, 0, 0)
	cam.fov = 60
	var objs = []
	for i in range(n):
		var ang = TAU * (i % per_ring) / per_ring
		var ring = i / per_ring
		var rings = n / per_ring
		var mesh = ML.make_mesh(i % 4, 14 + i % 9, 12 + i % 7, 1 | 8 | 64, 2000 + i)
		var mi = add_mi(mesh, Vector3(sin(ang) * radius, (ring - (rings - 1) * 0.5) * 1.6, -cos(ang) * radius), mats[i % 3])
		mi.rotation = Vector3(0.3, 0.37 * i, 0.2)
		objs.append(mi)
	return objs

func scn_pool_budget_turning():
	var objs = _ring_scene(450, 75, 11.0)
	var total = float(OS.get_environment("STRESS_POOL_SECS")) if OS.has_environment("STRESS_POOL_SECS") else 38.0
	var t0 = OS.get_ticks_msec()
	var angle = 0.0
	var next_check = 4.0
	var nchk = 0
	var last = OS.get_ticks_msec()
	while true:
		yield(get_tree(), "idle_frame")
		var now = OS.get_ticks_msec()
		var t = (now - t0) / 1000.0
		angle += (now - last) / 1000.0 * TAU / 15.0 # once round in 15 s
		last = now
		cam.rotation = Vector3(0, -angle, 0)
		progress_ms = now
		if t >= next_check:
			# the camera stands still for the comparison
			yield(watch("turning_stop_%d" % nchk, 0.3), "completed")
			yield(check("turning_%d" % nchk), "completed")
			nchk += 1
			next_check += 4.0
			last = OS.get_ticks_msec()
		if t >= total:
			break
	# everything that is pooled is thrown out and comes back: free a third, turn on
	for i in range(0, objs.size(), 3):
		objs[i].queue_free()
	yield(watch("third_freed", 0.6), "completed")
	yield(check("after_free"), "completed")

# Objects that are too many for the budget come and go at one place the camera looks at.
func scn_pool_budget_churn():
	add_env()
	add_dir_light()
	var mat = std_material()
	var live = []
	var serial = 0
	var t0 = OS.get_ticks_msec()
	var nchk = 0
	var next_check = 3.0
	var total = 13.0
	while true:
		yield(get_tree(), "idle_frame")
		var t = (OS.get_ticks_msec() - t0) / 1000.0
		progress_ms = OS.get_ticks_msec()
		# three objects in, three out, every frame, once 240 are there
		for _j in range(3):
			var mesh = ML.make_mesh(serial % 4, 12 + serial % 9, 10 + serial % 7, 1 | 8 | 64, 5000 + serial % 400)
			var mi = add_mi(mesh, grid_pos(serial % 240, 20, 240, 0.85, 0.95), mat)
			mi.scale = Vector3(0.8, 0.8, 0.8)
			live.append(mi)
			serial += 1
			if live.size() > 240:
				live.pop_front().queue_free()
		if t >= next_check:
			yield(watch("churn_stop_%d" % nchk, 0.5), "completed")
			yield(check("churn_%d" % nchk), "completed")
			nchk += 1
			next_check = (OS.get_ticks_msec() - t0) / 1000.0 + 3.0
		if t >= total:
			break

# ------------------------------------------------------------------ more entries than there are slots (65536)
# Run with rendering/limits/rendering/max_renderable_elements raised.

func scn_big_many_objects():
	add_env(Color(0.6, 0.6, 0.6))
	cam.translation = Vector3(0, 0, 24)
	var nmesh = 17
	var nsurf = 256
	var ninst = 16
	var mats = []
	for j in range(ninst):
		var m = SpatialMaterial.new()
		m.vertex_color_use_as_albedo = true
		m.flags_unshaded = j % 2 == 0
		m.albedo_color = Color(0.5 + 0.03 * j, 1.0 - 0.03 * j, 0.7)
		mats.append(m)
	add_dir_light()
	var meshes = []
	for i in range(nmesh):
		var mesh = ArrayMesh.new()
		for s in range(nsurf):
			# first half indexed, second half not: two pools, each drawn as long runs
			var arr = ML.quad_arrays(0.05, i * nsurf + s, s < nsurf / 2)
			# place the quad inside the mesh
			var v = arr[Mesh.ARRAY_VERTEX]
			var off = Vector3((s % 16) * 0.06 - 0.45, (s / 16) * 0.06 - 0.45, 0)
			for q in range(v.size()):
				v[q] += off
			arr[Mesh.ARRAY_VERTEX] = v
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		meshes.append(mesh)
	var insts = []
	var total = nmesh * ninst
	for i in range(nmesh):
		for j in range(ninst):
			var mi = add_mi(meshes[i], grid_pos(i * ninst + j, 20, total, 1.1, 1.1), mats[j])
			insts.append(mi)
	note("%d instances, %d elements" % [insts.size(), insts.size() * nsurf])
	yield(settle(6.0), "completed")
	yield(check("69632_entries"), "completed")
	# one instance moves: 256 entries get a new matrix
	insts[5].translation += Vector3(0.2, 0.1, 0.5)
	yield(watch("one_instance_moved", 1.0), "completed")
	# one mesh goes: 4096 entries are dropped, their slots go to those that had none
	for j in range(ninst):
		insts[j].queue_free()
	yield(watch("one_mesh_gone", 1.5), "completed")
	yield(settle(2.5), "completed")
	yield(check("after_slots_reused"), "completed")

# ------------------------------------------------------------------ long random run

func scn_long_random():
	var total = 60.0
	if OS.has_environment("STRESS_LONG_SECS"):
		total = float(OS.get_environment("STRESS_LONG_SECS"))
	var rng = RandomNumberGenerator.new()
	rng.seed = 20261226
	add_env()
	add_dir_light()
	var lights = _light_rig()
	var mats = [std_material(), std_material(Color(1.0, 0.6, 0.3)), std_material(Color(0.4, 0.7, 1.0))]
	var mu = SpatialMaterial.new()
	mu.flags_unshaded = true
	mu.albedo_color = Color(0.9, 0.9, 0.3)
	mats.append(mu)
	var mal = SpatialMaterial.new()
	mal.flags_transparent = true
	mal.albedo_color = Color(0.5, 0.9, 1.0, 0.5)
	mats.append(mal)
	mats.append(_shader_material(SH_WORLD_VERTEX))
	mats.append(_shader_material(SH_WORLD_FRAGMENT))
	var n = 160
	var cols = 16
	var objs = []
	var out_of_tree = []
	var movers = {}
	var holder = Spatial.new()
	world.add_child(holder)
	for i in range(n):
		var mi = add_mi(lib(i % 90), grid_pos(i, cols, n, 1.0, 1.05), mats[i % mats.size()], holder)
		mi.scale = Vector3(0.8, 0.8, 0.8)
		objs.append(mi)
	# procedural meshes, uncompressed so that vertex buffers can be exchanged
	var pmesh = []
	var pdata = []
	var parr = []
	var pplain = [] # the surface is one of the uncompressed 30 vertex ones (960 bytes of vertices)
	for i in range(8):
		var mesh = ML.make_mesh(i % 4, 5, 4, 1 | 8 | 64, 900 + i, ML.C_NONE)
		pmesh.append(mesh)
		pplain.append(true)
		pdata.append(VisualServer.mesh_surface_get_array(mesh.get_rid(), 0))
		parr.append(ML.make_arrays(i % 4, 4 + i % 3, 5, 1 | 8 | 64, 1400 + i))
		add_mi(mesh, Vector3(i * 2.0 - 7.0, 5.4, 1.0), mats[i % 3], holder)
		add_mi(mesh, Vector3(i * 2.0 - 7.0, -5.4, 1.0), mats[(i + 1) % 3], holder)
	var skm = make_skinned_mesh(5)
	var skinned = []
	for i in range(4):
		var sk = make_skeleton(holder, Vector3(-8.4, i * 1.6 - 2.4, 1.0))
		var mi = MeshInstance.new()
		mi.mesh = skm
		mi.material_override = mats[0]
		sk.add_child(mi)
		skinned.append(mi)
	var bm = make_blend_mesh(9)
	var blends = []
	for i in range(4):
		blends.append(add_mi(bm, Vector3(8.4, i * 1.6 - 2.4, 1.0), mats[0], holder))
	yield(settle(2.2), "completed")
	yield(check("start"), "completed")
	note("long run: %d objects, %.0f s" % [n, total])
	var t0 = OS.get_ticks_msec()
	var next_check = 5.0
	var nchk = 0
	var merge_back_at = -1.0
	var ops = 0
	var frame_no = 0
	var win0 = OS.window_size
	var resize_frame = -10
	while true:
		yield(get_tree(), "idle_frame")
		frame_no += 1
		var t = (OS.get_ticks_msec() - t0) / 1000.0
		progress_ms = OS.get_ticks_msec()
		for i in movers.keys():
			if is_instance_valid(objs[i]) and objs[i].is_inside_tree():
				objs[i].translation = grid_pos(i, cols, n, 1.0, 1.05) + Vector3(sin(frame_no * 0.2 + i), cos(frame_no * 0.15 + i), 0) * 0.2
		if merge_back_at >= 0.0 and t >= merge_back_at:
			set_merge_now(true)
			merge_back_at = -1.0
		for _j in range(3):
			ops += 1
			var op = rng.randi_range(0, 99)
			var i = rng.randi_range(0, n - 1)
			var o = objs[i]
			if op < 14: # jump
				if o.is_inside_tree():
					o.translation = grid_pos(i, cols, n, 1.0, 1.05) + Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3), rng.randf_range(-1.0, 1.0))
			elif op < 20: # start or stop moving every frame
				if movers.has(i):
					movers.erase(i)
				elif movers.size() < 24:
					movers[i] = true
			elif op < 28:
				o.visible = not o.visible
			elif op < 38:
				o.material_override = mats[rng.randi_range(0, mats.size() - 1)]
			elif op < 48: # the object goes, a new one takes its place
				if out_of_tree.has(o):
					out_of_tree.erase(o)
				movers.erase(i)
				o.free()
				var mi = add_mi(lib(rng.randi_range(0, 119)), grid_pos(i, cols, n, 1.0, 1.05), mats[rng.randi_range(0, mats.size() - 1)], holder)
				mi.scale = Vector3(0.8, 0.8, 0.8)
				objs[i] = mi
			elif op < 56:
				o.mesh = lib(rng.randi_range(0, 119))
			elif op < 62:
				var p = rng.randi_range(0, 7)
				if pplain[p]:
					pmesh[p].surface_update_region(0, 0, pdata[rng.randi_range(0, 7)])
			elif op < 66:
				var p = rng.randi_range(0, 7)
				while pmesh[p].get_surface_count() > 0:
					pmesh[p].surface_remove(0)
				if rng.randi_range(0, 3) == 0:
					pmesh[p].add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ML.make_arrays(p % 4, 5, 4, 1 | 8 | 64, 900 + p), [], ML.C_NONE)
					pplain[p] = true
				else:
					pmesh[p].add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parr[rng.randi_range(0, 7)])
					pplain[p] = false
			elif op < 72: # out of the tree, or back
				if out_of_tree.has(o):
					out_of_tree.erase(o)
					holder.add_child(o)
				elif o.is_inside_tree() and out_of_tree.size() < 20:
					movers.erase(i)
					holder.remove_child(o)
					out_of_tree.append(o)
			elif op < 78:
				o.layers = [1, 2, 4, 3, 7][rng.randi_range(0, 4)]
			elif op < 82:
				var l = lights[rng.randi_range(0, lights.size() - 1)]
				l.translation += Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), 0)
				if abs(l.translation.x) > 8.0 or abs(l.translation.y) > 6.0:
					l.translation = Vector3(0, 0, l.translation.z)
			elif op < 87:
				o.scale = Vector3(-o.scale.x, o.scale.y, o.scale.z)
			elif op < 89:
				mats[rng.randi_range(0, 2)].albedo_color = Color(rng.randf(), rng.randf(), rng.randf())
			elif op < 91:
				var s = skinned[rng.randi_range(0, 3)]
				s.skeleton = NodePath("") if s.skeleton != NodePath("") else NodePath("..")
			elif op < 94:
				blends[rng.randi_range(0, 3)].set("blend_shapes/grow", rng.randf())
			elif op < 96:
				# everything moves; rarely (about every three seconds), so that most things are
				# drawn from the pool most of the time while the rest is going on
				if rng.randi_range(0, 15) == 0:
					holder.translation = Vector3(rng.randf_range(-0.2, 0.2), 0, 0)
			elif op == 96:
				if merge_back_at < 0.0: # the feature goes off for half a second
					set_merge_now(false)
					merge_back_at = t + 0.5
			elif op == 97:
				OS.window_size = Vector2(640, 480) if OS.window_size != Vector2(640, 480) else Vector2(720, 520)
				resize_frame = frame_no
			elif op == 98:
				mats[1].flags_unshaded = not mats[1].flags_unshaded
			else:
				mats[2].flags_transparent = not mats[2].flags_transparent
		if t >= next_check or t >= total:
			if merge_back_at >= 0.0:
				set_merge_now(true)
				merge_back_at = -1.0
			movers.clear()
			var live = 0
			for o in objs:
				if o.is_inside_tree() and o.visible:
					live += 1
			note("t=%.1f ops=%d frames=%d visible_objects=%d" % [t, ops, frame_no, live])
			if frame_no - resize_frame < 3:
				# Between a change of the window size and the next frame drawn, the viewport texture
				# is a new one that nothing was drawn to yet (with the feature off as well: scenario
				# dev_resize_grab shows it). Not a picture to compare.
				yield(frames(3), "completed")
			yield(watch("freeze_%d" % nchk, 0.5), "completed")
			yield(check("check_%d" % nchk), "completed")
			nchk += 1
			next_check = (OS.get_ticks_msec() - t0) / 1000.0 + 5.0
			if t >= total:
				break
	for o in out_of_tree:
		o.free()
	OS.window_size = win0
	# Back to a known population: everything of the run is freed, a fixed scene is left.
	holder.free()
	for i in range(40):
		add_mi(lib(i), grid_pos(i, 8, 40, 1.7, 1.6), mats[0])
	yield(settle(3.0), "completed")
	yield(check("end_fixed_scene"), "completed")

# What is left when everything else is gone: one scene of 40 objects, for the pool statistics.
func scn_zz_final_stats():
	_b = base_scene()
	yield(settle(3.2), "completed")
	note("vertex memory the renderer accounts for now: %d bytes" % VisualServer.get_render_info(VisualServer.INFO_VERTEX_MEM_USED))
	yield(check("final"), "completed")

# Not a test of the engine: shows that the comparison notices a change of the picture.
func scn_selftest_detects_change():
	_b = base_scene()
	yield(settle(), "completed")
	var a = grab()
	_b.objs[7].translation += Vector3(0.002, 0, 0)
	yield(frames(3), "completed")
	var b = grab()
	_b.mat.albedo_color = Color(0.85, 0.85, 0.851)
	yield(frames(3), "completed")
	var c = grab()
	var r1 = compare_images(a, b)
	var r2 = compare_images(b, c)
	scn_checks += 1
	var ok = r1.size() > 0 and r2.size() > 0
	if not ok:
		scn_fail += 1
	print("SELFTEST ", scn, " ", "PASS" if ok else "FAIL", " object_moved_by_0.002=", describe(r1), " colour_changed_by_0.001=", describe(r2))
	scn_details_left = 3
	yield(check("after"), "completed")

# ------------------------------------------------------------------ frame times while copies are made
# Not an exactness test. Frame intervals (main thread, with the frame handed over finished) for
# 1.5 s after 2000 objects, then after surfaces of several MB, appear in one frame: with the
# feature off and on, twice each. A hitch is a largest interval far above the others.

func _frame_times(duration):
	var ts = []
	VisualServer.force_sync()
	var last = OS.get_ticks_usec()
	var t0 = last
	var worst = 0.0
	var worst_at = 0.0
	var late = [] # intervals over 5 ms after the first 50 ms: [when, how long]
	while true:
		yield(get_tree(), "idle_frame")
		VisualServer.force_sync()
		var now = OS.get_ticks_usec()
		var dt = (now - last) / 1000.0
		ts.append(dt)
		if ts.size() > 1 and dt > worst:
			worst = dt
			worst_at = (now - t0) / 1000.0
		if (now - t0) > 50000 and dt > 5.0 and late.size() < 6:
			late.append("%.1fms@%.0fms" % [dt, (now - t0) / 1000.0])
		last = now
		if now - t0 > duration * 1000000.0:
			break
	progress_ms = OS.get_ticks_msec()
	var first = ts[0]
	ts.sort()
	return [ts[ts.size() / 2], ts[int(ts.size() * 0.99)], worst, ts.size(), first, worst_at, PoolStringArray(late).join(",")]

func scn_hitchu_unpaced_frame_times():
	_b = base_scene(16, 8)
	var big = [_fat_grid_mesh(322, 1), _fat_grid_mesh(264, 2)]
	var m2 = std_material(Color(1.0, 0.7, 0.4))
	m2.params_cull_mode = SpatialMaterial.CULL_DISABLED
	# every shader variant gets compiled before anything is measured
	var warm = _many_objects(40)
	for nd in warm:
		world.add_child(nd)
	var wb = add_mi(big[0], Vector3(0, 0, 2), m2)
	yield(settle(1.0), "completed")
	yield(set_merge(false), "completed")
	yield(frames(5), "completed")
	for nd in warm:
		nd.free()
	wb.free()
	Engine.target_fps = 0
	for trial in range(6):
		var on = trial % 2 == 1
		yield(set_merge(on), "completed")
		yield(secs(0.4), "completed")
		var nodes = _many_objects(2000)
		for nd in nodes:
			world.add_child(nd)
		var r = yield(_frame_times(1.5), "completed")
		note("2000 objects added, feature %s: frame ms median %.2f, 99%% %.2f, first %.2f, largest later %.2f at %.0f ms, over 5 ms: [%s] (%d frames)" % ["on " if on else "off", r[0], r[1], r[4], r[2], r[5], r[6], r[3]])
		for nd in nodes:
			nd.free()
		yield(frames(3), "completed")
		var bigs = []
		for i in range(2):
			var mi = add_mi(big[i], Vector3(i * 6.0 - 3.0, 0, 2), m2)
			mi.rotation = Vector3(1.2, 0, 0)
			mi.scale = Vector3(4, 4, 4)
			bigs.append(mi)
		r = yield(_frame_times(1.5), "completed")
		note("7.5 and 5 MB surfaces added, feature %s: frame ms median %.2f, 99%% %.2f, first %.2f, largest later %.2f at %.0f ms, over 5 ms: [%s] (%d frames)" % ["on " if on else "off", r[0], r[1], r[4], r[2], r[5], r[6], r[3]])
		for mi in bigs:
			mi.free()
		yield(frames(3), "completed")
	Engine.target_fps = 90
	yield(set_merge(true), "completed")
	yield(settle(), "completed")
	yield(check("after"), "completed")

# A closer look at frame time spikes (not part of the default groups): 2000 objects appear, the
# 2.5 s after that are measured ("fresh"), then 2.5 s more ("steady"); feature off and on in turn.
func _spikes(duration, limit_ms):
	var out = []
	var n = 0
	var total = 0.0
	VisualServer.force_sync()
	var last = OS.get_ticks_usec()
	var t0 = last
	while true:
		yield(get_tree(), "idle_frame")
		VisualServer.force_sync()
		var now = OS.get_ticks_usec()
		var dt = (now - last) / 1000.0
		n += 1
		total += dt
		if n > 1 and dt > limit_ms:
			out.append("%.1fms@%.0fms" % [dt, (now - t0) / 1000.0])
		last = now
		if now - t0 > duration * 1000000.0:
			break
	progress_ms = OS.get_ticks_msec()
	return "%d frames, mean %.2f ms, over %.0f ms: [%s]" % [n, total / n, limit_ms, PoolStringArray(out).join(",")]

func scn_hitch_paced_frame_times():
	_b = base_scene(16, 8)
	var warm = _many_objects(40)
	for nd in warm:
		world.add_child(nd)
	yield(settle(1.0), "completed")
	yield(set_merge(false), "completed")
	yield(frames(5), "completed")
	for nd in warm:
		nd.free()
	# Paced like a display would pace it: unpaced, the feature gives several times more frames
	# per second, and whatever limits presenting frames then shows up as spikes of its own.
	Engine.target_fps = 120
	var reps = 2
	if OS.has_environment("STRESS_SPIKE_REPS"):
		reps = int(OS.get_environment("STRESS_SPIKE_REPS"))
	for rep in range(reps):
		for on in [false, true]:
			yield(set_merge(on), "completed")
			yield(secs(0.3), "completed")
			var nodes = _many_objects(2000)
			for nd in nodes:
				world.add_child(nd)
			var r = yield(_spikes(2.5, 12.5), "completed")
			note("feature %s fresh : %s" % ["on " if on else "off", r])
			r = yield(_spikes(2.5, 12.5), "completed")
			note("feature %s steady: %s" % ["on " if on else "off", r])
			for nd in nodes:
				nd.free()
			yield(frames(3), "completed")
	Engine.target_fps = 90
	yield(set_merge(true), "completed")
	yield(settle(), "completed")
	yield(check("after"), "completed")

# ------------------------------------------------------------------ a look at the design, not at exactness
# Only the first 16 instances that draw a surface are ever given a copy (MAX_COPIES), and an
# instance keeps its place for as long as it exists, drawn or not. What do later instances of the
# same mesh get when the first ones are no longer in view?
func scn_design_copy_starvation():
	add_env()
	add_dir_light()
	var mats = []
	for j in range(16):
		mats.append(std_material(Color(0.4 + 0.035 * j, 0.95 - 0.035 * j, 0.6)))
	var first = []
	for k in range(6):
		for j in range(16):
			# one material per instance of a mesh: automatic instancing leaves them alone
			first.append(add_mi(lib(k), grid_pos(k * 16 + j, 16, 96, 1.0, 0.8) + Vector3(0, 2.6, 0), mats[j]))
	yield(settle(), "completed")
	yield(check("first_16_instances_of_6_meshes"), "completed")
	note("first 16 instances of each of 6 meshes: %d draw calls with the feature, %d without" % [last_draws[0], last_draws[1]])
	for o in first:
		o.visible = false
	var second = []
	for k in range(6):
		for j in range(16):
			second.append(add_mi(lib(k), grid_pos(k * 16 + j, 16, 96, 1.0, 0.8) + Vector3(0, -2.6, 0), mats[j]))
	yield(settle(2.5), "completed")
	yield(check("next_16_instances_first_hidden"), "completed")
	note("first 16 hidden, 16 more instances of each mesh in view for 2.5 s: %d draw calls with the feature, %d without" % [last_draws[0], last_draws[1]])
	for o in first:
		o.free()
	yield(settle(), "completed")
	yield(check("next_16_instances_first_freed"), "completed")
	note("after the first 16 were freed: %d draw calls with the feature, %d without" % [last_draws[0], last_draws[1]])

# A run ends where the pool page changes, and the opaque list is sorted by material and then in
# the order the culling returned the surfaces: what do 64 meshes of one material get when every
# other one has another vertex layout (here: indexed or not)? And when they come sorted by layout?
func scn_design_interleaved_layouts():
	add_env()
	add_dir_light()
	var mat = std_material()
	var objs = []
	for i in range(64):
		objs.append(add_mi(lib(i, (1 | 8 | 64) if i % 2 == 0 else (1 | 8)), grid_pos(i, 8, 64, 1.7, 1.2), mat))
	yield(settle(), "completed")
	yield(check("alternating_layouts"), "completed")
	note("64 meshes, one material, layouts alternating: %d draw calls and %d vertex array binds with the feature, %d and %d without" % [last_draws[0], last_draws[2], last_draws[1], last_draws[3]])
	for o in objs:
		o.free()
	for i in range(64):
		add_mi(lib(i if i < 32 else i + 64, (1 | 8 | 64) if i < 32 else (1 | 8)), grid_pos(i, 8, 64, 1.7, 1.2), mat)
	yield(settle(), "completed")
	yield(check("layouts_grouped"), "completed")
	note("the same number of meshes, the first 32 indexed and the other 32 not: %d draw calls and %d vertex array binds with the feature, %d and %d without" % [last_draws[0], last_draws[2], last_draws[1], last_draws[3]])
