extends SceneTree

# Regression test for the Bullet "deferred shape reload" engine patch.
# Prints deterministic result lines; run on the stock and the patched engine
# and diff the outputs.  Lines starting with "TIME" are timings (not diffed).

var root_node: Spatial
var space: PhysicsDirectSpaceState
var out := []

func emit(tag: String, v):
	var line = "%s %s" % [tag, str(v)]
	out.append(line)
	print("PT " + line)

func r3(v: Vector3) -> String:
	return "(%.3f,%.3f,%.3f)" % [v.x, v.y, v.z]

func ray(from: Vector3, to: Vector3, mask := 0x7fffffff, areas := false) -> String:
	var res = space.intersect_ray(from, to, [], mask, true, areas)
	if res.empty():
		return "miss"
	var nm = "rid"
	if res.collider != null:
		nm = res.collider.name
	return "%s@%s n%s s%d" % [nm, r3(res.position), r3(res.normal), res.shape]

func ray_down(x: float, z: float, mask := 0x7fffffff) -> String:
	return ray(Vector3(x, 50, z), Vector3(x, -50, z), mask)

func box(e: Vector3) -> BoxShape:
	var b = BoxShape.new()
	b.extents = e
	return b

func add_shape_node(body: Node, shape: Shape, pos: Vector3, nm := "") -> CollisionShape:
	var cs = CollisionShape.new()
	cs.shape = shape
	cs.translation = pos
	if nm != "":
		cs.name = nm
	body.add_child(cs)
	return cs

func make_trimesh(size: float) -> ConcavePolygonShape:
	var s = ConcavePolygonShape.new()
	var f = PoolVector3Array()
	f.append(Vector3(-size, 0, -size)); f.append(Vector3(size, 0, -size)); f.append(Vector3(size, 0, size))
	f.append(Vector3(-size, 0, -size)); f.append(Vector3(size, 0, size)); f.append(Vector3(-size, 0, size))
	s.set_faces(f)
	return s

func _initialize():
	root_node = Spatial.new()
	root_node.name = "T"
	get_root().add_child(root_node)
	space = root_node.get_world().direct_space_state
	run()

func frames(n: int):
	for i in n:
		yield(self, "physics_frame")

func run():
	yield(self, "physics_frame")

	# --- 1. many shapes on one static body, queried immediately (no physics frame in between)
	var sb = StaticBody.new()
	sb.name = "Grid"
	root_node.add_child(sb)
	var nodes := []
	for i in 400:
		var x = (i % 20) * 3.0
		var z = int(i / 20) * 3.0
		nodes.append(add_shape_node(sb, box(Vector3(1, 0.5 + (i % 5) * 0.1, 1)), Vector3(x, 0, z)))
	var acc := []
	for i in [0, 1, 19, 20, 137, 399]:
		acc.append(ray_down((i % 20) * 3.0, int(i / 20) * 3.0))
	emit("1.immediate", acc)
	emit("1.gap", ray_down(1.5, 1.5))

	# --- 2. move shapes, query immediately
	nodes[0].translation = Vector3(-10, 2, -10)
	nodes[137].translation.y = 5
	emit("2.moved", [ray_down(0, 0), ray_down(-10, -10), ray_down((137 % 20) * 3.0, int(137 / 20) * 3.0)])

	# --- 3. disable / enable
	nodes[1].disabled = true
	emit("3.disabled", ray_down(3, 0))
	nodes[1].disabled = false
	emit("3.enabled", ray_down(3, 0))
	nodes[1].disabled = true
	yield(frames(2), "completed")
	emit("3.disabled_after_frames", ray_down(3, 0))
	nodes[1].disabled = false

	# --- 4. remove shapes
	nodes[19].free()
	nodes[20].queue_free()
	emit("4.removed_now", [ray_down(19 * 3.0, 0), ray_down(0, 3.0)])
	yield(frames(2), "completed")
	emit("4.removed_later", [ray_down(19 * 3.0, 0), ray_down(0, 3.0), ray_down(6, 0)])

	# --- 5. change shape data after attach
	var shp5: BoxShape = nodes[2].shape
	shp5.extents = Vector3(1, 4, 1)
	emit("5.resized", ray_down(6, 0))
	shp5.extents = Vector3(0.1, 0.2, 0.1)
	emit("5.shrunk", [ray_down(6, 0), ray_down(6.5, 0)])

	# --- 6. shared shape between bodies
	var shared = box(Vector3(2, 1, 2))
	var a6 = StaticBody.new(); a6.name = "A6"; a6.translation = Vector3(100, 0, 0)
	var b6 = StaticBody.new(); b6.name = "B6"; b6.translation = Vector3(110, 0, 0)
	root_node.add_child(a6); root_node.add_child(b6)
	add_shape_node(a6, shared, Vector3.ZERO)
	add_shape_node(b6, shared, Vector3.ZERO)
	add_shape_node(b6, shared, Vector3(0, 5, 0))
	emit("6.shared", [ray_down(100, 0), ray_down(110, 0)])
	shared.extents = Vector3(2, 3, 2)
	emit("6.shared_resized", [ray_down(100, 0), ray_down(110, 0)])
	a6.free()
	shared.extents = Vector3(2, 0.5, 2)
	emit("6.after_free", [ray_down(100, 0), ray_down(110, 0)])

	# --- 7. server API: free a shape RID while a body still uses it (single concave shape)
	var ps = PhysicsServer
	var sp = root_node.get_world().space
	var body7 = ps.body_create(PhysicsServer.BODY_MODE_STATIC)
	ps.body_set_space(body7, sp)
	ps.body_set_state(body7, PhysicsServer.BODY_STATE_TRANSFORM, Transform(Basis(), Vector3(200, 0, 0)))
	var tri7 = ps.shape_create(PhysicsServer.SHAPE_CONCAVE_POLYGON)
	var f7 = PoolVector3Array([Vector3(-5, 0, -5), Vector3(5, 0, -5), Vector3(5, 0, 5), Vector3(-5, 0, -5), Vector3(5, 0, 5), Vector3(-5, 0, 5)])
	ps.shape_set_data(tri7, f7)
	ps.body_add_shape(body7, tri7)
	ps.body_set_collision_layer(body7, 1)
	emit("7.concave", ray_down(200, 0))
	ps.free_rid(tri7)
	ps.body_set_collision_layer(body7, 2)   # refreshes the broadphase proxy
	ps.body_set_collision_mask(body7, 3)
	emit("7.after_shape_free", ray_down(200, 0))
	yield(frames(2), "completed")
	emit("7.after_frames", ray_down(200, 0))
	var box7 = ps.shape_create(PhysicsServer.SHAPE_BOX)
	ps.shape_set_data(box7, Vector3(1, 1, 1))
	ps.body_add_shape(body7, box7)
	ps.body_add_shape(body7, box7, Transform(Basis(), Vector3(0, 4, 0)))
	ps.body_set_shape_disabled(body7, 1, true)
	var r7 = ray_down(200, 0)
	emit("7.readded", r7)
	ps.body_remove_shape(body7, 0)
	r7 = ray_down(200, 0)
	emit("7.removed0", r7)
	ps.body_clear_shapes(body7)
	emit("7.cleared", ray_down(200, 0))
	ps.free_rid(body7)
	ps.free_rid(box7)
	emit("7.freed", ray_down(200, 0))

	# --- 8. dynamic bodies with several shapes falling on a compound floor
	var floor8 = StaticBody.new(); floor8.name = "Floor8"; floor8.translation = Vector3(300, 0, 0)
	root_node.add_child(floor8)
	for i in 9:
		add_shape_node(floor8, box(Vector3(2, 0.5, 2)), Vector3((i % 3) * 4 - 4, 0, int(i / 3) * 4 - 4))
	var rbs := []
	for i in 5:
		var rb = RigidBody.new()
		rb.name = "RB%d" % i
		rb.translation = Vector3(300 + (i - 2) * 2.0, 3 + i, 0)
		root_node.add_child(rb)
		add_shape_node(rb, box(Vector3(0.4, 0.4, 0.4)), Vector3.ZERO)
		var sph = SphereShape.new(); sph.radius = 0.3
		add_shape_node(rb, sph, Vector3(0, 0.6, 0))
		rbs.append(rb)
	yield(frames(150), "completed")
	acc = []
	for rb in rbs:
		acc.append("%.1f" % rb.translation.y)
	emit("8.rest_heights", acc)
	# change a resting body's shapes, then let it settle again
	rbs[0].get_child(1).free()
	add_shape_node(rbs[0], box(Vector3(0.4, 1.0, 0.4)), Vector3(0, 1.4, 0))
	rbs[0].sleeping = false
	rbs[1].mass = 5.0
	rbs[1].continuous_cd = true
	rbs[2].mode = RigidBody.MODE_STATIC
	add_shape_node(rbs[2], box(Vector3(0.2, 0.2, 0.2)), Vector3(0, 2, 0))
	rbs[2].mode = RigidBody.MODE_RIGID
	rbs[3].mode = RigidBody.MODE_KINEMATIC
	add_shape_node(rbs[3], box(Vector3(0.2, 0.2, 0.2)), Vector3(0, 2, 0))
	rbs[3].collision_layer = 4
	yield(frames(90), "completed")
	acc = []
	for rb in rbs:
		acc.append("%.1f" % rb.translation.y)
	emit("8.rest_heights2", acc)
	emit("8.ray_rb3", ray(Vector3(300 + 2.0, 20, 0), Vector3(300 + 2.0, rbs[3].translation.y + 1.5, 0), 4).split("@")[0])

	# --- 9. kinematic body sliding over a compound, shapes changing under it
	var kb = KinematicBody.new(); kb.name = "KB"; kb.translation = Vector3(300 - 4, 2, 4)
	root_node.add_child(kb)
	var cap = CapsuleShape.new(); cap.radius = 0.4; cap.height = 1.0
	var kcs = add_shape_node(kb, cap, Vector3.ZERO)
	kcs.rotation_degrees.x = 90
	var vel = Vector3(3, -5, 0)
	for i in 60:
		yield(self, "physics_frame")
		vel = kb.move_and_slide(Vector3(3, vel.y - 0.5, 0), Vector3.UP)
		if i == 20:
			add_shape_node(floor8, box(Vector3(0.5, 2, 6)), Vector3(2, 1, 4), "Wall")   # wall in the way
		if i == 40:
			floor8.get_node("Wall").free()
	emit("9.kinematic", "%.1f,%.1f on_floor=%s" % [kb.translation.x - 300, kb.translation.y, str(kb.is_on_floor())])

	# --- 10. areas
	var ar = Area.new(); ar.name = "Area10"; ar.translation = Vector3(400, 0, 0)
	root_node.add_child(ar)
	add_shape_node(ar, box(Vector3(1, 1, 1)), Vector3.ZERO)
	var st10 = StaticBody.new(); st10.name = "S10"; st10.translation = Vector3(404, 0, 0)
	root_node.add_child(st10)
	add_shape_node(st10, box(Vector3(0.5, 0.5, 0.5)), Vector3.ZERO)
	var k10 = KinematicBody.new(); k10.name = "K10"; k10.translation = Vector3(400, 0, 0)
	root_node.add_child(k10)
	add_shape_node(k10, box(Vector3(0.3, 0.3, 0.3)), Vector3.ZERO)
	yield(frames(3), "completed")
	acc = []
	for b in ar.get_overlapping_bodies():
		acc.append(b.name)
	acc.sort()
	emit("10.overlap", acc)
	add_shape_node(ar, box(Vector3(1, 1, 1)), Vector3(4, 0, 0))   # now reaches S10
	yield(frames(3), "completed")
	acc = []
	for b in ar.get_overlapping_bodies():
		acc.append(b.name)
	acc.sort()
	emit("10.overlap_grown", acc)
	ar.get_child(1).disabled = true
	k10.get_child(0).disabled = true
	yield(frames(3), "completed")
	acc = []
	for b in ar.get_overlapping_bodies():
		acc.append(b.name)
	acc.sort()
	emit("10.overlap_shrunk", acc)
	emit("10.area_ray", ray(Vector3(400, 20, 0), Vector3(400, -20, 0), 0x7fffffff, true).split("@")[0])

	# --- 11. body scale
	var s11 = StaticBody.new(); s11.name = "S11"; s11.translation = Vector3(500, 0, 0)
	root_node.add_child(s11)
	add_shape_node(s11, box(Vector3(1, 1, 1)), Vector3.ZERO)
	add_shape_node(s11, box(Vector3(1, 1, 1)), Vector3(3, 0, 0))
	emit("11.unscaled", [ray_down(500, 0), ray_down(506, 0)])
	s11.scale = Vector3(2, 2, 2)
	emit("11.scaled", [ray_down(500, 0), ray_down(506, 0)])

	# --- 12. reparent / leave and re-enter the tree with pending changes
	var s12 = StaticBody.new(); s12.name = "S12"; s12.translation = Vector3(600, 0, 0)
	add_shape_node(s12, box(Vector3(1, 1, 1)), Vector3.ZERO)       # shapes added before entering the tree
	add_shape_node(s12, box(Vector3(1, 2, 1)), Vector3(3, 0, 0))
	root_node.add_child(s12)
	emit("12.enter", [ray_down(600, 0), ray_down(603, 0)])
	root_node.remove_child(s12)
	add_shape_node(s12, box(Vector3(1, 3, 1)), Vector3(6, 0, 0))
	emit("12.out_of_tree", ray_down(600, 0))
	root_node.add_child(s12)
	emit("12.reenter", [ray_down(600, 0), ray_down(606, 0)])
	s12.free()
	emit("12.freed", ray_down(600, 0))

	# --- 13. timing: body with many shapes (the level-load pattern)
	var t0 = OS.get_ticks_usec()
	var big = StaticBody.new(); big.name = "Big"; big.translation = Vector3(0, -500, 0)
	for i in 3000:
		add_shape_node(big, box(Vector3(1, 1, 1)), Vector3((i % 60) * 3.0, 0, int(i / 60) * 3.0))
	root_node.add_child(big)
	var first = ray(Vector3(0, -400, 0), Vector3(0, -600, 0))
	var t1 = OS.get_ticks_usec()
	print("PT TIME build_3000_shapes_ms %.1f" % ((t1 - t0) / 1000.0))
	emit("13.big", [first, ray(Vector3(59 * 3.0, -400, 49 * 3.0), Vector3(59 * 3.0, -600, 49 * 3.0))])
	t0 = OS.get_ticks_usec()
	big.free()
	t1 = OS.get_ticks_usec()
	print("PT TIME free_3000_shapes_ms %.1f" % ((t1 - t0) / 1000.0))
	emit("13.big_freed", ray(Vector3(0, -400, 0), Vector3(0, -600, 0)))
	yield(frames(2), "completed")

	var path = OS.get_environment("PT_OUT")
	if path != "":
		var f = File.new()
		f.open(path, File.WRITE)
		for l in out:
			f.store_line(l)
		f.close()
	print("PT DONE")
	quit()
