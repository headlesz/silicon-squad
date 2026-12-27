extends "res://scn_static.gd"
# Mutations. Each scenario builds a scene, lets it be pooled, changes something, and then:
#  - watch(): every frame from the first one after the change is compared with the feature off;
#  - check(): the on / off / on comparison once things have settled again.
# Things that never stop changing are drawn as a deterministic animation instead, once with the
# feature off and once with it on (replay()).

var _b = null # the scene of the scenario that is running
var _aux = {}

# ------------------------------------------------------------------ transforms

func scn_mut_move_stop():
	_b = base_scene()
	yield(settle(), "completed")
	yield(check("before"), "completed")
	_b.objs[5].translation += Vector3(0.4, 0.3, 0.5)
	_b.objs[17].rotate_y(0.7)
	_b.objs[20].scale = Vector3(-1, 1.3, 0.7)
	_b.objs[21].translation += Vector3(0, 0, 2.0)
	yield(watch("moved_once", 0.9), "completed")
	yield(check("settled"), "completed")
	# and back, exactly where they were pooled before
	_b.objs[5].translation -= Vector3(0.4, 0.3, 0.5)
	_b.objs[21].translation -= Vector3(0, 0, 2.0)
	yield(watch("moved_back", 0.9), "completed")

func _step_move(k):
	var objs = _b.objs
	if k < 0:
		for i in range(objs.size()):
			objs[i].translation = _aux.home[i]
			objs[i].rotation = Vector3(0.3, 0.2 * i, 0)
		return
	var period = _aux.period
	for i in range(objs.size()):
		var kind = i % 4
		if kind == 0: # moves every frame
			objs[i].translation = _aux.home[i] + Vector3(sin(k * 0.21 + i), cos(k * 0.17 + i), 0) * 0.3
		elif kind == 1: # turns every frame
			objs[i].rotation = Vector3(0.3, 0.2 * i + k * 0.05, 0)
		elif kind == 2: # jumps between two places, staying long enough to be pooled again
			objs[i].translation = _aux.home[i] + (Vector3(0.3, 0.2, 0.4) if (k / period) % 2 == 1 else Vector3())
		# kind 3 never moves

func scn_mut_move_every_frame():
	_b = base_scene()
	_aux = {"home": [], "period": 40}
	for o in _b.objs:
		_aux.home.append(o.translation)
	yield(settle(), "completed")
	var fps = yield(measure_fps(), "completed")
	_aux.period = int(max(4, ceil(0.42 * fps)))
	var n = _aux.period * (3 if slow_mode else 5)
	note("fps %.1f, jump period %d frames, %d frames per pass" % [fps, _aux.period, n])
	yield(replay("moving", n, "_step_move"), "completed")
	# stop where they are: the frames right after, then settled
	_step_move(7)
	yield(watch("stopped", 0.9), "completed")
	yield(check("settled"), "completed")

func _step_teleport(k):
	var objs = _b.objs
	var second = false
	if k >= 0:
		second = (k / _aux.period) % 2 == 1
	for i in range(objs.size()):
		if i % 2 == 0:
			objs[i].translation = _aux.home[i] + (Vector3(0.5, -0.3, 0.6) if second else Vector3())
		elif i % 4 == 1:
			objs[i].scale = Vector3(-1, 1, 1) if second else Vector3(1, 1, 1)

func scn_mut_teleport():
	_b = base_scene()
	_aux = {"home": [], "period": 40}
	for o in _b.objs:
		_aux.home.append(o.translation)
	yield(settle(), "completed")
	var fps = yield(measure_fps(), "completed")
	_aux.period = int(max(4, ceil(0.42 * fps)))
	var n = _aux.period * (4 if slow_mode else 6)
	note("fps %.1f, jump period %d frames, %d frames per pass" % [fps, _aux.period, n])
	yield(replay("teleporting", n, "_step_teleport"), "completed")
	yield(check("settled"), "completed")

func _step_camera(k):
	if k < 0:
		cam.translation = Vector3(0, 0, 14)
		cam.rotation = Vector3()
		return
	var a = k * 0.02
	cam.translation = Vector3(sin(a) * 6.0, sin(a * 0.7) * 3.0, 14.0 - 4.0 * (1.0 - cos(a)))
	cam.rotation = Vector3(-sin(a * 0.7) * 0.2, sin(a) * 0.4, sin(a * 1.3) * 0.1)

func scn_mut_camera_moves():
	_b = _transparent_scene(90)
	yield(settle(), "completed")
	yield(replay("camera_path", 60 if slow_mode else 150, "_step_camera"), "completed")
	_step_camera(-1)
	yield(check("settled"), "completed")

func scn_mut_mirror_flip():
	_b = base_scene()
	yield(settle(), "completed")
	for i in range(0, 40, 3):
		_b.objs[i].scale = Vector3(-1, 1, 1)
	yield(watch("mirrored", 0.9), "completed")
	for i in range(0, 40, 3):
		_b.objs[i].scale = Vector3(1, 1, 1)
	yield(watch("unmirrored", 0.9), "completed")
	yield(check("settled"), "completed")

# ------------------------------------------------------------------ materials

func scn_mut_material_change():
	_b = base_scene()
	yield(settle(), "completed")
	_b.mat.albedo_color = Color(0.3, 0.9, 0.5)
	yield(watch("colour", 0.5), "completed")
	_b.mat.flags_unshaded = true # another shader
	yield(watch("unshaded", 0.6), "completed")
	_b.mat.flags_unshaded = false
	_b.mat.flags_transparent = true # moves everything to the alpha pass
	_b.mat.albedo_color = Color(0.3, 0.9, 0.5, 0.6)
	yield(watch("transparent", 0.6), "completed")
	_b.mat.flags_transparent = false
	_b.mat.albedo_texture = ML.make_texture(32, 8)
	_b.mat.params_cull_mode = SpatialMaterial.CULL_FRONT
	yield(watch("texture_and_cull", 0.6), "completed")
	var np = SpatialMaterial.new()
	np.params_grow = true
	np.params_grow_amount = 0.04
	np.params_cull_mode = SpatialMaterial.CULL_FRONT
	np.flags_unshaded = true
	np.albedo_color = Color(0, 0, 0)
	_b.mat.params_cull_mode = SpatialMaterial.CULL_BACK
	_b.mat.next_pass = np # every object is drawn twice now
	yield(watch("next_pass", 0.6), "completed")
	yield(check("settled"), "completed")

func scn_mut_material_override():
	_b = base_scene()
	var other = std_material(Color(1.0, 0.4, 0.3))
	var custom = _shader_material(SH_WORLD_FRAGMENT) # not a candidate
	var inst = _shader_material(SH_INSTANCE) # not a candidate either
	yield(settle(), "completed")
	for i in range(0, 40, 2):
		_b.objs[i].material_override = other
	yield(watch("override_set", 0.6), "completed")
	for i in range(0, 40, 4):
		_b.objs[i].material_override = custom
	for i in range(1, 40, 4):
		_b.objs[i].material_override = inst
	yield(watch("override_not_mergeable", 0.6), "completed")
	for i in range(40):
		_b.objs[i].material_override = null
	yield(watch("override_cleared", 0.6), "completed") # falls back to the surface material: none
	for i in range(40):
		_b.objs[i].set_surface_material(0, other if i % 2 else _b.mat)
	yield(watch("instance_surface_material", 0.6), "completed")
	yield(check("settled"), "completed")

func scn_mut_surface_material():
	add_env()
	add_dir_light()
	var ma = std_material()
	var mb = std_material(Color(0.4, 0.7, 1.0))
	var mc = SpatialMaterial.new()
	mc.flags_unshaded = true
	mc.albedo_color = Color(1.0, 0.8, 0.2)
	var meshes = []
	for i in range(40):
		var mesh = ML.make_mesh(i % 4, 4 + i % 5, 4 + i % 3, 1 | 8 | 64, 600 + i)
		mesh.surface_set_material(0, ma)
		meshes.append(mesh)
		add_mi(mesh, grid_pos(i, 8, 40, 1.7, 1.6))
		add_mi(mesh, grid_pos(i, 8, 40, 1.7, 1.6) + Vector3(0.6, 0.3, 1.0)) # two instances of each
	yield(settle(), "completed")
	yield(check("before"), "completed")
	for i in range(0, 40, 2):
		meshes[i].surface_set_material(0, mb)
	yield(watch("surface_material_changed", 0.6), "completed")
	for i in range(0, 40, 3):
		meshes[i].surface_set_material(0, mc)
	for i in range(1, 40, 3):
		meshes[i].surface_set_material(0, null)
	yield(watch("surface_material_changed_again", 0.6), "completed")
	yield(check("settled"), "completed")

# ------------------------------------------------------------------ visibility, lifetime, tree

func scn_mut_visibility():
	_b = base_scene()
	yield(settle(), "completed")
	for i in range(0, 40, 3):
		_b.objs[i].visible = false
	yield(watch("hidden", 0.6), "completed")
	for i in range(0, 40, 3):
		_b.objs[i].visible = true
	yield(watch("shown", 0.6), "completed")
	world.visible = false
	yield(watch("all_hidden", 0.3), "completed")
	world.visible = true
	yield(watch("all_shown", 0.6), "completed")
	yield(check("settled"), "completed")

func scn_mut_free_instance():
	_b = base_scene()
	yield(settle(), "completed")
	for i in range(0, 40, 4):
		_b.objs[i].free()
	for i in range(1, 40, 4):
		_b.objs[i].queue_free()
	yield(watch("freed", 0.7), "completed")
	# new instances of the meshes that lost theirs, some in the same places
	var m = _b.mat
	for i in range(0, 40, 4):
		_b.objs[i] = add_mi(lib(i), grid_pos(i, 8, 40, 1.7, 1.6), m)
	for i in range(1, 40, 4):
		_b.objs[i] = add_mi(lib(i), grid_pos(i, 8, 40, 1.7, 1.6) + Vector3(0.2, 0.2, 0.5), m)
	yield(watch("recreated", 0.9), "completed")
	yield(check("settled"), "completed")

# Meshes and instances made through the server, so that a mesh can go while instances of it are
# still there (a MeshInstance node would keep its mesh alive).
func scn_mut_free_mesh():
	_b = base_scene(24, 8)
	var scenario = world.get_world().scenario
	var meshes = []
	var insts = []
	for i in range(16):
		var arrays = ML.make_arrays(i % 4, 4 + i % 5, 5, 1 | 8 | 64, 800 + i)
		var mesh = VisualServer.mesh_create()
		VisualServer.mesh_add_surface_from_arrays(mesh, VisualServer.PRIMITIVE_TRIANGLES, arrays)
		VisualServer.mesh_surface_set_material(mesh, 0, _b.mat.get_rid())
		meshes.append(mesh)
		for j in range(3):
			var inst = VisualServer.instance_create2(mesh, scenario)
			VisualServer.instance_set_transform(inst, Transform(Basis(Vector3(0, 1, 0), 0.5 * j), Vector3(i - 7.5, 3.6 + 0.8 * j, 1.0)))
			insts.append(inst)
	yield(settle(), "completed")
	yield(check("before"), "completed")
	for i in range(0, 16, 2):
		VisualServer.free_rid(meshes[i]) # its three instances are still there
	yield(watch("mesh_freed_under_instances", 0.7), "completed")
	# the orphaned instances get another mesh
	for i in range(0, 16, 2):
		for j in range(3):
			VisualServer.instance_set_base(insts[i * 3 + j], meshes[i + 1])
	yield(watch("instances_rebased", 0.9), "completed")
	for i in range(1, 16, 2):
		VisualServer.mesh_clear(meshes[i]) # no surfaces left, the instances stay
	yield(watch("mesh_cleared", 0.6), "completed")
	for inst in insts:
		VisualServer.free_rid(inst)
	for i in range(1, 16, 2):
		VisualServer.free_rid(meshes[i])
	yield(watch("all_freed", 0.6), "completed")
	yield(check("settled"), "completed")

func scn_mut_swap_mesh():
	_b = base_scene()
	yield(settle(), "completed")
	for i in range(0, 40, 2):
		_b.objs[i].mesh = lib(100 + i)
	yield(watch("other_mesh", 0.9), "completed")
	for i in range(0, 40, 4):
		_b.objs[i].mesh = lib(i) # back to the first one
	for i in range(2, 40, 4):
		_b.objs[i].mesh = null
	yield(watch("back_and_none", 0.9), "completed")
	for i in range(2, 40, 4):
		_b.objs[i].mesh = lib_big(0) if i == 2 else lib(200 + i)
	yield(watch("big_and_new", 0.9), "completed")
	yield(check("settled"), "completed")

func scn_mut_reparent():
	_b = base_scene()
	var holder = Spatial.new()
	holder.transform = Transform(Basis(Vector3(0, 0, 1), 0.2), Vector3(0.3, 0.2, 1.0))
	world.add_child(holder)
	yield(settle(), "completed")
	var out = []
	for i in range(0, 40, 3):
		out.append(_b.objs[i])
		world.remove_child(_b.objs[i])
	yield(watch("out_of_tree", 0.6), "completed")
	for i in range(out.size()):
		if i % 2 == 0:
			world.add_child(out[i]) # same place as before
		else:
			holder.add_child(out[i]) # under a transformed parent
	yield(watch("back_in_tree", 0.9), "completed")
	holder.translation += Vector3(0.5, 0, 0) # moves its children
	yield(watch("parent_moved", 0.9), "completed")
	yield(check("settled"), "completed")

func scn_mut_layers():
	_b = base_scene()
	_b.omni.light_cull_mask = 1
	var d2 = add_dir_light(Vector3(-20, -100, 0), Color(0.4, 0.5, 1.0), 0.6)
	d2.light_cull_mask = 2
	yield(settle(), "completed")
	for i in range(0, 40, 2):
		_b.objs[i].layers = 2
	yield(watch("layers_changed", 0.6), "completed")
	cam.cull_mask = 1
	yield(watch("camera_mask_changed", 0.6), "completed")
	cam.cull_mask = 0xFFFFF
	for i in range(0, 40, 4):
		_b.objs[i].layers = 3
	yield(watch("layers_changed_again", 0.6), "completed")
	yield(check("settled"), "completed")

# ------------------------------------------------------------------ mesh data

func scn_mut_update_region():
	add_env()
	add_dir_light()
	var m = std_material()
	var meshes = []
	var alt = []
	for i in range(30):
		# uncompressed, so that the vertex buffer of one fits the other exactly
		meshes.append(ML.make_mesh(i % 4, 5, 4, 1 | 8 | 64, 900 + i, ML.C_NONE))
		var other = ML.make_mesh((i + 1) % 4, 5, 4, 1 | 8 | 64, 950 + i, ML.C_NONE)
		alt.append(VisualServer.mesh_surface_get_array(other.get_rid(), 0))
		if alt[i].size() != 960:
			note("unexpected vertex buffer size %d" % alt[i].size())
		add_mi(meshes[i], grid_pos(i, 10, 30, 1.6, 2.4) + Vector3(0, 0.5, 0), m)
		add_mi(meshes[i], grid_pos(i, 10, 30, 1.6, 2.4) + Vector3(0, -0.5, 0), m).rotation = Vector3(0.5, 1.0, 0)
	yield(settle(), "completed")
	yield(check("before"), "completed")
	for i in range(0, 30, 2):
		meshes[i].surface_update_region(0, 0, alt[i]) # the whole buffer
	for i in range(1, 30, 4):
		var part = alt[i].subarray(32 * 6, 32 * 18 - 1) # some vertices in the middle (32 bytes each)
		meshes[i].surface_update_region(0, 32 * 6, part)
	yield(watch("updated", 0.9), "completed")
	yield(check("settled"), "completed")
	# again and again: these surfaces are taken to change all the time now
	for r in range(3):
		for i in range(0, 30, 2):
			meshes[i].surface_update_region(0, 0, alt[(i + 2 * r + 2) % 30])
		yield(watch("updated_again_%d" % r, 0.5), "completed")

func scn_mut_surface_remove_add():
	add_env()
	add_dir_light()
	var m = std_material()
	var m2 = std_material(Color(1.0, 0.6, 0.3))
	var meshes = []
	for i in range(30):
		var mesh = ArrayMesh.new()
		for s in range(3):
			ML.add_surface(mesh, (i + s) % 4, 4 + s, 4, 1 | 8 | 64, 1000 + i * 3 + s)
			mesh.surface_set_material(s, m if s != 1 else m2)
		meshes.append(mesh)
		var mi = add_mi(mesh, grid_pos(i, 10, 30, 1.6, 2.2))
		mi.rotation = Vector3(0.2, 0.4 * i, 0)
	yield(settle(), "completed")
	yield(check("before"), "completed")
	for i in range(0, 30, 2):
		meshes[i].surface_remove(1) # the middle one: the last one moves down
	yield(watch("surface_removed", 0.7), "completed")
	for i in range(0, 30, 2):
		ML.add_surface(meshes[i], i % 4, 6, 5, 1 | 8 | 64, 1200 + i)
		meshes[i].surface_set_material(2, m2)
	for i in range(1, 30, 4):
		meshes[i].surface_remove(0)
		meshes[i].surface_remove(0)
		meshes[i].surface_remove(0)
		ML.add_surface(meshes[i], 1, 5, 5, 1 | 8 | 64, 1300 + i)
		meshes[i].surface_set_material(0, m)
	yield(watch("surface_added", 0.9), "completed")
	yield(check("settled"), "completed")

func _step_rebuild(k):
	var mesh_list = _aux.meshes
	var kk = 0 if k < 0 else k
	for i in range(mesh_list.size()):
		var mesh = mesh_list[i]
		while mesh.get_surface_count() > 0:
			mesh.surface_remove(0)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _aux.shapes[(kk + i) % _aux.shapes.size()])
		mesh.surface_set_material(0, _b.mat)

func scn_mut_rebuild_every_frame():
	_b = base_scene(32, 8)
	_aux = {"meshes": [], "shapes": []}
	for s in range(6):
		_aux.shapes.append(ML.make_arrays(s % 4, 4 + s, 5, 1 | 8 | 64, 1400 + s))
	for i in range(8):
		var mesh = ArrayMesh.new()
		_aux.meshes.append(mesh)
		add_mi(mesh, Vector3(i * 1.7 - 6.0, 4.6, 1.0))
		add_mi(mesh, Vector3(i * 1.7 - 6.0, -4.6, 1.0))
	_step_rebuild(-1)
	yield(settle(), "completed")
	yield(replay("procedural_meshes", 40 if slow_mode else 120, "_step_rebuild"), "completed")
	_step_rebuild(3)
	yield(watch("rebuilding_stopped", 0.9), "completed")
	yield(check("settled"), "completed")

func _many_objects(count):
	# count objects, none of them repeated with the same material (no automatic instancing)
	var mats = []
	for i in range(4):
		mats.append(std_material(Color(0.4 + 0.2 * i, 1.0 - 0.2 * i, 0.5 + 0.1 * i)))
	var nodes = []
	var nmesh = count / 4
	var cols = 64
	for i in range(count):
		var mesh = lib(3000 + i % nmesh, 1 | 64)
		var mi = MeshInstance.new()
		mi.mesh = mesh
		mi.material_override = mats[(i / nmesh) % 4]
		mi.translation = grid_pos(i, cols, count, 0.27, 0.36, -1.0 + 0.5 * ((i / nmesh) % 4))
		mi.scale = Vector3(0.3, 0.3, 0.3)
		nodes.append(mi)
	return nodes

func scn_mut_add_2000():
	_b = base_scene(16, 8)
	var nodes = _many_objects(2000)
	yield(settle(), "completed")
	for nd in nodes:
		world.add_child(nd) # all in one frame
	yield(watch("added_2000", 1.5), "completed")
	yield(check("settled"), "completed")

func scn_mut_remove_2000():
	_b = base_scene(16, 8)
	var nodes = _many_objects(2000)
	for nd in nodes:
		world.add_child(nd)
	yield(settle(1.8), "completed")
	yield(check("with_2000"), "completed")
	for nd in nodes:
		nd.free() # all in one frame
	yield(watch("removed_2000", 0.9), "completed")
	yield(check("settled"), "completed")

# ------------------------------------------------------------------ skeletons and blend shapes

func scn_mut_skeleton():
	_b = base_scene(24, 8)
	var skm = make_skinned_mesh(5)
	var sks = []
	var mis = []
	for i in range(8):
		var sk = make_skeleton(world, Vector3(i * 1.7 - 6.0, 4.4, 1.0))
		var mi = MeshInstance.new()
		mi.mesh = skm if i < 4 else make_skinned_mesh(30 + i)
		mi.material_override = _b.mat
		sk.add_child(mi)
		sks.append(sk)
		mis.append(mi)
	yield(settle(), "completed")
	yield(check("no_skeleton_attached"), "completed")
	for mi in mis:
		mi.skeleton = NodePath("..")
	yield(watch("attached", 0.7), "completed")
	for i in range(8):
		sks[i].set_bone_pose(1, Transform(Basis(Vector3(1, 0, 0), 0.4 + 0.1 * i), Vector3()))
	yield(watch("posed", 0.5), "completed")
	for i in range(0, 8, 2):
		mis[i].skeleton = NodePath("")
	yield(watch("detached", 0.9), "completed")
	yield(check("settled"), "completed")

func scn_mut_blend_shapes():
	_b = base_scene(24, 8)
	var bm = make_blend_mesh(9)
	var mis = []
	for i in range(8):
		mis.append(add_mi(bm if i < 4 else make_blend_mesh(40 + i), Vector3(i * 1.7 - 6.0, 4.4, 1.0), _b.mat))
	yield(settle(), "completed")
	yield(check("weights_zero"), "completed")
	for i in range(8):
		mis[i].set("blend_shapes/grow", 0.15 * i)
	yield(watch("weights_set", 0.7), "completed")
	for i in range(8):
		mis[i].set("blend_shapes/grow", 0.0)
		mis[i].set("blend_shapes/twist", 0.5 if i % 2 else 0.0)
	yield(watch("weights_changed", 0.7), "completed")
	yield(check("settled"), "completed")

# ------------------------------------------------------------------ lights

func scn_mut_move_light():
	_b = base_scene(48, 8, 1.7, 1.4)
	var lights = _light_rig()
	yield(settle(), "completed")
	lights[0].translation += Vector3(4, 0, 0)
	lights[3].translation += Vector3(-5, 2, 0)
	lights[4].rotate_y(0.3)
	yield(watch("lights_moved", 0.6), "completed")
	lights[1].omni_range = 2.0
	lights[2].visible = false
	lights[5].light_cull_mask = 2
	yield(watch("light_range_visibility_mask", 0.6), "completed")
	lights[0].queue_free()
	var nl = add_omni(Vector3(0, 0, 3), 5.0, Color(1, 1, 1), 2.0)
	yield(watch("light_freed_and_added", 0.6), "completed")
	nl.translation = Vector3(2, 1, 3)
	yield(check("settled"), "completed")

func _step_light(k):
	var l = _aux.light
	if k < 0:
		l.translation = Vector3(-7, 0, 2.5)
		return
	l.translation = Vector3(-7 + k * 0.12, sin(k * 0.1) * 2.0, 2.5)

func scn_mut_light_sweeps():
	_b = base_scene(48, 8, 1.7, 1.4)
	_aux = {"light": add_omni(Vector3(-7, 0, 2.5), 3.0, Color(0.3, 1.0, 0.4), 3.0)}
	yield(settle(), "completed")
	yield(replay("light_path", 50 if slow_mode else 120, "_step_light"), "completed")

# ------------------------------------------------------------------ the switch itself, the window, debug modes

func _step_toggle(k):
	_step_move(k)
	if replay_pass == 2 and k >= 0:
		# off for a while, on again, while things move
		var seg = (k / _aux.toggle) % 3
		var want = seg != 1
		if want != merge_on:
			set_merge_now(want)

func scn_mut_toggle_while_moving():
	_b = base_scene()
	_aux = {"home": [], "period": 40, "toggle": 90}
	for o in _b.objs:
		_aux.home.append(o.translation)
	yield(settle(), "completed")
	var fps = yield(measure_fps(), "completed")
	_aux.period = int(max(4, ceil(0.42 * fps)))
	_aux.toggle = int(max(8, ceil(0.6 * fps)))
	var n = _aux.toggle * 4
	note("fps %.1f, off for %d frames out of every %d" % [fps, _aux.toggle, _aux.toggle * 3])
	yield(replay("switching", n, "_step_toggle"), "completed")
	_step_move(-1)
	yield(check("settled"), "completed")

func scn_mut_window_resize():
	_b = base_scene()
	yield(settle(), "completed")
	var old = OS.window_size
	OS.window_size = Vector2(800, 500)
	yield(frames(4), "completed")
	note("window %s -> %s, viewport %s" % [str(old), str(OS.window_size), str(get_viewport().size)])
	yield(watch("resized", 0.6), "completed")
	yield(check("resized_settled"), "completed")
	OS.window_size = Vector2(500, 380)
	yield(frames(4), "completed")
	yield(check("resized_smaller"), "completed")
	OS.window_size = old
	yield(frames(4), "completed")
	yield(check("restored"), "completed")

func scn_mut_debug_draw():
	VisualServer.set_debug_generate_wireframes(true)
	_b = base_scene(40, 8)
	# wireframes are only made for meshes created while the switch is on
	for i in range(8):
		add_mi(ML.make_mesh(i % 4, 5, 5, 1 | 8 | 64, 1500 + i), Vector3(i * 1.7 - 6.0, 0, 2.0), _b.mat)
	VisualServer.set_debug_generate_wireframes(false)
	yield(settle(), "completed")
	for mode in [Viewport.DEBUG_DRAW_OVERDRAW, Viewport.DEBUG_DRAW_WIREFRAME, Viewport.DEBUG_DRAW_UNSHADED]:
		get_viewport().debug_draw = mode
		yield(watch("debug_mode_%d" % mode, 0.3), "completed")
		get_viewport().debug_draw = Viewport.DEBUG_DRAW_DISABLED
		yield(watch("back_from_mode_%d" % mode, 0.4), "completed")
	yield(check("settled"), "completed")

# ------------------------------------------------------------------ the node types a game is made of

func _zoo():
	add_env()
	add_dir_light()
	add_omni(Vector3(0, 2, 6), 14.0, Color(1.0, 0.8, 0.6))
	var z = {"sprites": [], "anims": [], "labels": [], "prims": [], "csg": [], "imm": null, "extra": []}
	var texs = [ML.make_texture(32, 11, true), ML.make_texture(32, 12, true), ML.make_texture(64, 13)]
	# sprites: meshes that are rewritten in place when the sprite changes
	for i in range(24):
		var sp = Sprite3D.new()
		sp.texture = texs[i % 3]
		sp.pixel_size = 0.03 if i % 3 < 2 else 0.015
		# No two of them overlap at the same depth: which of two coplanar surfaces wins a pixel
		# depends on the order they are drawn in, and stock Godot does not keep that order from
		# frame to frame (it follows the order the culling returns things in).
		sp.translation = grid_pos(i, 12, 24, 1.3, 1.3) + Vector3(0, 4.2, 0.03 * i)
		sp.billboard = [SpatialMaterial.BILLBOARD_DISABLED, SpatialMaterial.BILLBOARD_ENABLED, SpatialMaterial.BILLBOARD_FIXED_Y][i % 3]
		sp.alpha_cut = [SpriteBase3D.ALPHA_CUT_DISABLED, SpriteBase3D.ALPHA_CUT_DISCARD, SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS][(i / 3) % 3]
		sp.shaded = (i / 9) % 2 == 1
		sp.double_sided = i % 2 == 0
		sp.rotation = Vector3(0, 0.3 * i, 0)
		world.add_child(sp)
		z.sprites.append(sp)
	var sf = SpriteFrames.new()
	for t in texs:
		sf.add_frame("default", t)
	for i in range(8):
		var an = AnimatedSprite3D.new()
		an.frames = sf
		an.frame = i % 3
		an.pixel_size = 0.014
		an.translation = Vector3(i * 1.3 - 7.2, 1.7, 0.03 * i)
		world.add_child(an)
		z.anims.append(an)
	for i in range(6):
		var lb = Label3D.new()
		lb.text = "Run %d" % i
		lb.pixel_size = 0.02
		lb.translation = Vector3(i * 1.4 + 3.4 - 1.0, 2.4, 0.03 * i + 0.5)
		lb.scale = Vector3(0.8, 0.8, 0.8)
		lb.billboard = SpatialMaterial.BILLBOARD_ENABLED if i % 2 else SpatialMaterial.BILLBOARD_DISABLED
		world.add_child(lb)
		z.labels.append(lb)
	# primitive meshes: remade when a property changes
	var m = std_material()
	var kinds = [CubeMesh, SphereMesh, CylinderMesh, PrismMesh, CapsuleMesh, PlaneMesh, QuadMesh]
	for i in range(21):
		var pm = kinds[i % kinds.size()].new()
		if pm is SphereMesh:
			pm.radial_segments = 8 + i
			pm.rings = 4 + i / 2
			pm.radius = 0.4
			pm.height = 0.8
		elif pm is CubeMesh:
			pm.size = Vector3(0.6, 0.7, 0.5 + 0.02 * i)
		elif pm is CylinderMesh:
			pm.top_radius = 0.2
			pm.bottom_radius = 0.4
			pm.height = 0.8
			pm.radial_segments = 6 + i
		elif pm is CapsuleMesh:
			pm.radius = 0.25
			pm.mid_height = 0.4
		elif pm is PrismMesh:
			pm.size = Vector3(0.7, 0.7, 0.5)
		elif pm is PlaneMesh:
			pm.size = Vector2(0.8, 0.8)
			pm.subdivide_width = i % 4
		else:
			pm.size = Vector2(0.8, 0.6)
		var mi = add_mi(pm, grid_pos(i, 7, 21, 1.3, 1.3) + Vector3(-4.5, -2.0, 0), m)
		mi.rotation = Vector3(0.5, 0.4 * i, 0)
		z.prims.append(mi)
	for i in range(4):
		var c
		if i % 2 == 0:
			c = CSGBox.new()
			c.width = 0.8
			c.height = 0.6
			c.depth = 0.7
		else:
			c = CSGSphere.new()
			c.radius = 0.45
		c.material = m
		c.translation = Vector3(i * 1.4 + 1.0, -1.0, 0)
		c.rotation = Vector3(0.4, 0.5 * i, 0)
		world.add_child(c)
		var hole = CSGCylinder.new()
		hole.operation = CSGShape.OPERATION_SUBTRACTION
		hole.radius = 0.2
		hole.height = 2.0
		c.add_child(hole)
		z.csg.append(c)
	var im = ImmediateGeometry.new()
	im.material_override = m
	im.translation = Vector3(6.5, -1.0, 0)
	world.add_child(im)
	z.imm = im
	_zoo_immediate(im, 0.5)
	# overlay material on some meshes, and a mesh whose two surfaces differ in kind
	var overlay = SpatialMaterial.new()
	overlay.flags_transparent = true
	overlay.albedo_color = Color(1.0, 0.2, 0.2, 0.35)
	for i in range(6):
		var mi = add_mi(lib(i), Vector3(i * 1.4 + 0.5, -3.2, 0), m)
		if i % 2 == 0:
			mi.material_overlay = overlay
		z.extra.append(mi)
	var two = ArrayMesh.new()
	ML.add_surface(two, 0, 6, 5, 1 | 8 | 64, 31)
	ML.add_surface(two, 1, 6, 5, 1 | 8 | 64, 32)
	two.surface_set_material(0, m)
	two.surface_set_material(1, _shader_material(SH_INSTANCE)) # this surface cannot be merged
	for i in range(3):
		z.extra.append(add_mi(two, Vector3(i * 1.4 + 0.5, -4.6, 0)))
	var gp = Particles.new()
	var pmat = ParticlesMaterial.new()
	pmat.gravity = Vector3(0, 0, 0)
	pmat.initial_velocity = 0.6
	pmat.spread = 180.0
	gp.process_material = pmat
	gp.draw_pass_1 = lib(4)
	gp.amount = 10
	gp.lifetime = 3.0
	gp.preprocess = 1.5
	gp.material_override = m
	gp.translation = Vector3(-7.0, -4.8, 1.0)
	gp.scale = Vector3(0.5, 0.5, 0.5)
	gp.visible = xproc == ""
	world.add_child(gp)
	return z

func _zoo_immediate(im, size):
	im.clear()
	im.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(6):
		var a = i * TAU / 6.0
		im.set_normal(Vector3(0, 0, 1))
		im.add_vertex(Vector3(0, 0, 0))
		im.set_normal(Vector3(0, 0, 1))
		im.add_vertex(Vector3(cos(a + 1.0), sin(a + 1.0), 0) * size)
		im.set_normal(Vector3(0, 0, 1))
		im.add_vertex(Vector3(cos(a), sin(a), 0) * size)
	im.end()

func scn_static_node_zoo():
	_zoo()
	yield(secs(0.5), "completed")
	Engine.time_scale = 0.0 # the particles stand still
	yield(settle(), "completed")
	yield(check("sprites_labels_primitives_csg_immediate_particles"), "completed")
	Engine.time_scale = 1.0

func scn_mut_node_zoo():
	var z = _zoo()
	yield(secs(0.5), "completed")
	Engine.time_scale = 0.0
	yield(settle(), "completed")
	for i in range(z.sprites.size()):
		if i % 2 == 0:
			z.sprites[i].modulate = Color(1.0, 0.6, 0.6)
		if i % 3 == 0:
			z.sprites[i].flip_h = true
		if i % 4 == 0:
			z.sprites[i].region_enabled = true
			z.sprites[i].region_rect = Rect2(4, 4, 20, 20)
	for i in range(z.anims.size()):
		z.anims[i].frame = (i + 1) % 3
	yield(watch("sprites_changed", 0.7), "completed")
	for i in range(z.labels.size()):
		z.labels[i].text = "Run %d!" % (i * 7)
	yield(watch("labels_changed", 0.7), "completed")
	for i in range(z.prims.size()):
		var pm = z.prims[i].mesh
		if pm is SphereMesh:
			pm.radius = 0.5
		elif pm is CubeMesh:
			pm.size = Vector3(0.8, 0.5, 0.6)
		elif pm is CylinderMesh:
			pm.height = 1.0
		elif pm is PlaneMesh:
			pm.subdivide_depth = 2
	for i in range(z.csg.size()):
		z.csg[i].get_child(0).radius = 0.3
	_zoo_immediate(z.imm, 0.7)
	yield(watch("primitives_csg_immediate_changed", 0.9), "completed")
	for i in range(z.extra.size()):
		z.extra[i].material_overlay = null if z.extra[i].material_overlay != null else z.sprites[0].material_overlay
	yield(watch("overlay_changed", 0.6), "completed")
	yield(check("settled"), "completed")
	Engine.time_scale = 1.0

# What does the viewport texture hold between a change of the window size and the next frame?
# (Not a test of the feature: the long random run used to trip over this.)
func scn_dev_resize_grab():
	_b = base_scene()
	yield(settle(), "completed")
	for on in [true, false, true, false]:
		yield(set_merge(on), "completed")
		var before = grab()
		OS.window_size = Vector2(720, 520)
		yield(frames(4), "completed")
		OS.window_size = Vector2(640, 480)
		yield(get_tree(), "idle_frame")
		var first = grab()
		yield(get_tree(), "idle_frame")
		var second = grab()
		yield(frames(4), "completed")
		var later = grab()
		note("feature %s: back at 640x480: first grab %dx%d %s, second grab %dx%d %s (compared with a grab four frames later)" % ["on" if on else "off",
				first.get_width(), first.get_height(), describe(compare_images(first, later)), second.get_width(), second.get_height(), describe(compare_images(second, later))])
		scn_details_left = 3
	yield(set_merge(true), "completed")
	yield(check("after"), "completed")
