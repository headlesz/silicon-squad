extends Node

# Dev-only benchmark / smoke-test driver. Never shipped with the game.
# Driven by a JSON plan (env CS_BENCH_PLAN); appends JSON lines to CS_BENCH_OUT.

var plan := []
var step := -1
var cur := {}
var t_step := 0.0
var last_usec := 0
var frames := []
var acc := {}
var acc_n := 0
var out_path := ""
var shot_dir := ""
var g = null
var load_t0 := 0
var load_old_scene = null
var phase := ""
var spin_speed := 0.0
var hitches := []
var tick_ms := 0.0
var tick_n := 0
var free_ms := 0.0
var free_n := 0
var tick_last := 0
var test_mirror = null
var ab_state := 1
var ab_t := 0.0
var ab_frames := [0, 0]
var ab_ms := [0.0, 0.0]
var ab_free_n := [0, 0]
var ab_free_ms := [0.0, 0.0]
var ab_last_tick := 0
var ab_tick_n := [0, 0]
var ab_tick_ms := [0.0, 0.0]
var post_frames := []
var ft_weapon = null
var ft_idx = 0
var ft_last = 0
var ft_shots = 0
var ft_first := -1.0
var ft_lastshot := -1.0
var ft_frames := 0
var nt_label = null
var nt_t0 := 0
var nt_count := 0
var nt_chars := 0
var post_load_ms := 0.0

const MON = {
	"proc_ms": Performance.TIME_PROCESS,
	"phys_ms": Performance.TIME_PHYSICS_PROCESS,
	"draw_calls": Performance.RENDER_DRAW_CALLS_IN_FRAME,
	"objects": Performance.RENDER_OBJECTS_IN_FRAME,
	"verts": Performance.RENDER_VERTICES_IN_FRAME,
	"mat_changes": Performance.RENDER_MATERIAL_CHANGES_IN_FRAME,
	"shader_changes": Performance.RENDER_SHADER_CHANGES_IN_FRAME,
	"surf_changes": Performance.RENDER_SURFACE_CHANGES_IN_FRAME,
	"draw2d": Performance.RENDER_2D_DRAW_CALLS_IN_FRAME,
	"nodes": Performance.OBJECT_NODE_COUNT,
	"phys_active": Performance.PHYSICS_3D_ACTIVE_OBJECTS,
	"phys_pairs": Performance.PHYSICS_3D_COLLISION_PAIRS,
	"vram_mb": Performance.RENDER_VIDEO_MEM_USED,
	"mem_mb": Performance.MEMORY_STATIC,
}

func _ready():
	pause_mode = Node.PAUSE_MODE_PROCESS
	var plan_path = OS.get_environment("CS_BENCH_PLAN")
	if plan_path == "":
		set_process(false)
		return
	var f = File.new()
	if f.open(plan_path, File.READ) != OK:
		print("BENCH: cannot open plan")
		set_process(false)
		return
	plan = parse_json(f.get_as_text())
	f.close()
	out_path = OS.get_environment("CS_BENCH_OUT")
	shot_dir = OS.get_environment("CS_BENCH_SHOTS")
	g = get_node("/root/Global")
	# Benchmarks run uncapped unless told otherwise (the port's settings add-on applies vsync).
	if OS.get_environment("CS_BENCH_KEEP_DISPLAY") != "1":
		OS.vsync_enabled = false
		Engine.target_fps = 0
	if OS.get_environment("CS_BENCH_AUDIO") != "1":
		AudioServer.set_bus_mute(0, true)
	last_usec = OS.get_ticks_usec()
	emit({"event": "start", "engine": Engine.get_version_info()["string"], "debug": OS.is_debug_build(),
		"vsync": OS.vsync_enabled, "win": [OS.window_size.x, OS.window_size.y],
		"vp": [get_viewport().size.x, get_viewport().size.y], "screen": [OS.get_screen_size().x, OS.get_screen_size().y],
		"gpu": VisualServer.get_video_adapter_name()})
	next_step()

func emit(d: Dictionary):
	d["t"] = OS.get_ticks_msec()
	var line = to_json(d)
	print("BENCH " + line)
	if out_path != "":
		var f = File.new()
		var mode = File.READ_WRITE if f.file_exists(out_path) else File.WRITE
		if f.open(out_path, mode) == OK:
			f.seek_end()
			f.store_line(line)
			f.close()

func next_step():
	step += 1
	t_step = 0.0
	phase = ""
	if step >= plan.size():
		emit({"event": "done"})
		get_tree().quit()
		set_process(false)
		return
	cur = plan[step]
	match cur["cmd"]:
		"level":
			start_level(int(cur["index"]))
		"scene":
			load_old_scene = g.current_scene
			load_t0 = OS.get_ticks_usec()
			phase = "loading"
			g.goto_scene(cur["path"])
		"measure":
			frames = []
			hitches = []
			tick_ms = 0.0
			tick_n = 0
			free_ms = 0.0
			free_n = 0
			tick_last = Engine.get_physics_frames()
			acc = {}
			acc_n = 0
			for k in MON:
				acc[k] = 0.0
			spin_speed = float(cur.get("spin", 0.0))
		"abmeasure":
			# {"cmd":"abmeasure","env":"NAME","sec":8,"period":0.5,"label":"..."}: flips the switch every period and
			# measures both settings in the same run (the first 60 ms after a flip are left out)
			ab_state = 1
			ab_t = 0.0
			ab_frames = [0, 0]
			ab_ms = [0.0, 0.0]
			ab_free_n = [0, 0]
			ab_free_ms = [0.0, 0.0]
			ab_tick_n = [0, 0]
			ab_tick_ms = [0.0, 0.0]
			ab_last_tick = Engine.get_physics_frames()
			OS.set_environment(cur["env"], "1")
		"shot":
			shot(cur.get("name", "shot_%d" % step))
			next_step()
		"set":
			# e.g. {"cmd":"set","prop":"draw_distance","value":400}
			g.set(cur["prop"], cur["value"])
			next_step()
		"action":
			if cur.get("pressed", true):
				Input.action_press(cur["name"])
			else:
				Input.action_release(cur["name"])
			next_step()
		"mirror":
			# {"cmd":"mirror","dist":3.0,"size":4.0,"yaw":0}: a mirror standing in front of the player (test of reflections);
			# "remove": true takes it away again
			if is_instance_valid(test_mirror):
				test_mirror.queue_free()
				test_mirror = null
			if not cur.get("remove", false) and is_instance_valid(g.player):
				var mi = MeshInstance.new()
				var qm = QuadMesh.new()
				qm.size = Vector2(float(cur.get("size", 4.0)), float(cur.get("size", 4.0)))
				mi.mesh = qm
				var mat = SpatialMaterial.new()
				mat.albedo_color = Color(0.9, 0.9, 0.9)
				mat.metallic = 1.0
				mat.roughness = 0.0
				mat.params_cull_mode = SpatialMaterial.CULL_DISABLED
				mi.material_override = mat
				g.player.get_parent().add_child(mi)
				# the direction the camera looks in, level with the ground
				var view_cam = g.player.get_viewport().get_camera()
				var basis = (view_cam.global_transform.basis if view_cam != null else g.player.global_transform.basis).rotated(Vector3.UP, deg2rad(float(cur.get("yaw", 0.0))))
				var fwd = -basis.z
				fwd.y = 0.0
				fwd = fwd.normalized()
				var pos = g.player.global_transform.origin + fwd * float(cur.get("dist", 3.0)) + Vector3(0, float(cur.get("height", 1.0)), 0)
				# the quad faces +Z: turn it towards the player
				mi.global_transform = Transform(Basis(Vector3.UP, atan2(-fwd.x, -fwd.z)), pos)
				# a red frame behind it, so that it can be told from the scene in a picture
				var frame = MeshInstance.new()
				var fq = QuadMesh.new()
				fq.size = qm.size + Vector2(0.3, 0.3)
				frame.mesh = fq
				var fmat = SpatialMaterial.new()
				fmat.albedo_color = Color(1, 0, 0)
				fmat.flags_unshaded = true
				fmat.params_cull_mode = SpatialMaterial.CULL_DISABLED
				frame.material_override = fmat
				mi.add_child(frame)
				frame.transform = Transform(Basis(), Vector3(0, 0, -0.02))
				test_mirror = mi
				var cam = g.player.get_viewport().get_camera()
				if cam != null:
					var co = cam.global_transform.origin
					var cf = -cam.global_transform.basis.z
					emit({"event": "camera", "pos": [co.x, co.y, co.z], "fwd": [cf.x, cf.y, cf.z], "fov": cam.fov, "near": cam.near, "far": cam.far, "cull_mask": cam.cull_mask, "player_scale": [g.player.scale.x, g.player.scale.y, g.player.scale.z]})
				emit({"event": "mirror", "pos": [pos.x, pos.y, pos.z], "player": [g.player.global_transform.origin.x, g.player.global_transform.origin.y, g.player.global_transform.origin.z], "fwd": [fwd.x, fwd.y, fwd.z]})
			next_step()
		"fullscreen":
			g.menu._on_Full_Screen_toggled(bool(cur["on"]))
			next_step()
		"res":
			g.menu._on_Resolution_List_item_activated(int(cur["index"]))
			next_step()
		"vsync":
			OS.vsync_enabled = bool(cur["on"])
			next_step()
		"info":
			emit({"event": "info", "label": cur.get("label", ""), "fullscreen": OS.window_fullscreen,
				"borderless": OS.window_borderless, "win": [OS.window_size.x, OS.window_size.y],
				"real_win": [OS.get_real_window_size().x, OS.get_real_window_size().y],
				"pos": [OS.window_position.x, OS.window_position.y],
				"vp": [get_viewport().size.x, get_viewport().size.y],
				"screen": [OS.get_screen_size().x, OS.get_screen_size().y],
				"dpi": OS.get_screen_dpi(), "scale": OS.get_screen_scale(), "vsync": OS.vsync_enabled,
				"refresh": OS.get_screen_refresh_rate(), "global_res": g.resolution, "global_full": g.full_screen})
			next_step()
		"env":
			OS.set_environment(str(cur["name"]), str(cur["value"]))
			next_step()
		"psetting":
			# {"cmd":"psetting","name":"rendering/...","value":true}
			ProjectSettings.set_setting(str(cur["name"]), cur["value"])
			next_step()
		"cap":
			# {"cmd":"cap","fps":240}  (0 = uncapped)
			Engine.target_fps = int(cur["fps"])
			next_step()
		"firetest":
			# {"cmd":"firetest","sec":3,"weapon":<index or -1>,"label":"..."}: hold fire, count shots
			ft_weapon = g.player.weapon
			var widx = int(cur.get("weapon", -1))
			if widx >= 0:
				ft_weapon.weapon1 = widx
				ft_weapon.current_weapon = widx
			ft_idx = ft_weapon.current_weapon
			if ft_idx == null:
				emit({"event": "firetest", "label": cur.get("label", ""), "error": "no weapon"})
				next_step()
			else:
				ft_weapon.magazine_ammo[ft_idx] = 5000
				ft_last = ft_weapon.magazine_ammo[ft_idx]
				ft_shots = 0
				ft_first = -1.0
				ft_lastshot = -1.0
				ft_frames = 0
				Input.action_press("mouse_1")
		"notifytest":
			# {"cmd":"notifytest","chars":30}: time the HUD notification reveal
			nt_label = null
			nt_t0 = OS.get_ticks_usec()
			nt_count = g.player.UI.get_node("Notification_Box").get_child_count()
			var msg = ""
			for i in range(int(cur.get("chars", 30))):
				msg += "x"
			nt_chars = msg.length()
			g.player.UI.notify(msg, Color(1, 1, 1))
		"cometest":
			# {"cmd":"cometest"}: time the settings panel opening animation
			nt_t0 = OS.get_ticks_usec()
			g.menu.get_node("Settings").come()
		"loadscripts":
			# {"cmd":"loadscripts","list":"/abs/path/list.txt"}: load every listed res:// script and report failures
			var lf = File.new()
			var bad = []
			var n_ok = 0
			if lf.open(str(cur["list"]), File.READ) == OK:
				while not lf.eof_reached():
					var rel = lf.get_line().strip_edges()
					if rel == "":
						continue
					var sc = load("res://" + rel)
					if sc == null or not (sc is GDScript) or not sc.can_instance():
						bad.append(rel)
					else:
						n_ok += 1
				lf.close()
			emit({"event": "loadscripts", "ok": n_ok, "bad": bad})
			next_step()
		"call":
			# {"cmd":"call","node":"/root/...","method":"name","args":[...]}
			var n = get_node_or_null(str(cur["node"]))
			if n != null:
				n.callv(str(cur["method"]), cur.get("args", []))
			else:
				emit({"event": "error", "what": "no node " + str(cur["node"])})
			next_step()
		"setprop":
			var n2 = get_node_or_null(str(cur["node"]))
			if n2 != null:
				n2.set(str(cur["prop"]), cur["value"])
			else:
				emit({"event": "error", "what": "no node " + str(cur["node"])})
			next_step()
		"winsize":
			OS.set_window_size(Vector2(float(cur["w"]), float(cur["h"])))
			next_step()
		"flycam":
			# {"cmd":"flycam","points":16,"sec":1.0,"label":"L3"}: a camera of its own is flown to places spread
			# over the level and turns once at each (the player stays where it is); frame times over the tour
			fly_points = _fly_points(int(cur.get("points", 16)))
			fly_i = 0
			fly_t = 0.0
			fly_frames = []
			fly_point_fps = []
			fly_point_n = 0
			fly_point_ms = 0.0
			fly_draws = 0.0
			fly_draws_n = 0
			if fly_points.empty() or not is_instance_valid(g.current_scene):
				emit({"event": "error", "what": "flycam: no places"})
				next_step()
			else:
				fly_prev_cam = get_viewport().get_camera()
				fly_cam = Camera.new()
				if is_instance_valid(fly_prev_cam):
					fly_cam.far = fly_prev_cam.far
					fly_cam.near = fly_prev_cam.near
					fly_cam.fov = fly_prev_cam.fov
					fly_cam.cull_mask = fly_prev_cam.cull_mask
					fly_cam.environment = fly_prev_cam.environment
				g.current_scene.add_child(fly_cam)
				fly_cam.current = true
				_fly_place()
		"freeze":
			# Stops everything that moves so that consecutive frames are identical.
			var on = bool(cur.get("on", true))
			get_tree().paused = on
			Engine.time_scale = 0.0 if on else 1.0
			next_step()
		"rotate":
			if is_instance_valid(g.player):
				g.player.rotate_y(deg2rad(float(cur["deg"])))
			next_step()
		"pitch":
			if is_instance_valid(g.player) and g.player.get("rotation_helper") != null:
				g.player.rotation_helper.rotation.x = deg2rad(float(cur["deg"]))
			next_step()
		"prof_start":
			OS.set_environment("CS_GDPROF_CMD", "start")
			next_step()
		"prof_dump":
			OS.set_environment("CS_GDPROF_CMD", "dump:" + str(cur["path"]))
			next_step()
		"quit":
			emit({"event": "done"})
			get_tree().quit()
			set_process(false)
		_:
			pass

func start_level(i: int):
	g.CURRENT_LEVEL = i
	g.objective_complete = false
	g.objectives = 0
	g.menu.in_game = true
	g.menu.visible = false
	get_tree().paused = false
	load_old_scene = g.current_scene
	load_t0 = OS.get_ticks_usec()
	phase = "loading"
	g.goto_scene(g.LEVELS[i])

var fly_cam = null
var fly_prev_cam = null
var fly_points = []
var fly_i = 0
var fly_t = 0.0
var fly_frames = []
var fly_point_fps = []
var fly_point_n = 0
var fly_point_ms = 0.0
var fly_draws = 0.0
var fly_draws_n = 0

func _fly_collect(n: Node, out: Array):
	if n is MeshInstance and n.is_visible_in_tree() and n.mesh != null:
		out.append(n.global_transform.origin)
	for c in n.get_children():
		_fly_collect(c, out)

# Places spread over the level: where meshes are, each new one as far as possible from those chosen so far.
func _fly_points(k: int) -> Array:
	var all = []
	_fly_collect(g.current_scene, all)
	if all.empty():
		return []
	if all.size() > 6000:
		var thin = []
		var stride = int(ceil(all.size() / 6000.0))
		for i in range(0, all.size(), stride):
			thin.append(all[i])
		all = thin
	var chosen = []
	var first = all[0]
	if is_instance_valid(g.player):
		first = g.player.global_transform.origin
	chosen.append(first)
	var dist = []
	for p in all:
		dist.append(p.distance_squared_to(first))
	while chosen.size() < k:
		var best = -1
		var best_d = -1.0
		for i in range(all.size()):
			if dist[i] > best_d:
				best_d = dist[i]
				best = i
		if best < 0 or best_d <= 0.0001:
			break
		var np = all[best]
		chosen.append(np)
		for i in range(all.size()):
			var d = all[i].distance_squared_to(np)
			if d < dist[i]:
				dist[i] = d
	return chosen

func _fly_place():
	if not is_instance_valid(fly_cam):
		return
	var here = fly_points[fly_i] + Vector3(0, 1.6, 0)
	var there = fly_points[(fly_i + 1) % fly_points.size()] + Vector3(0, 1.6, 0)
	fly_cam.global_transform = Transform(Basis(), here)
	var flat = Vector3(there.x - here.x, 0, there.z - here.z)
	if flat.length() > 0.01:
		fly_cam.look_at(here + flat, Vector3(0, 1, 0))

func shot(name: String):
	if shot_dir == "":
		return
	var img = get_viewport().get_texture().get_data()
	img.flip_y()
	if img.get_width() > 1280:
		img.resize(1280, int(1280.0 * img.get_height() / img.get_width()), Image.INTERPOLATE_BILINEAR)
	img.save_png(shot_dir + "/" + name + ".png")

func pct(sorted: Array, p: float) -> float:
	if sorted.empty():
		return 0.0
	return sorted[int(clamp(round(p * (sorted.size() - 1)), 0, sorted.size() - 1))]

func _process(delta):
	var now = OS.get_ticks_usec()
	var dt = (now - last_usec) / 1000.0
	last_usec = now
	t_step += dt / 1000.0
	if step < 0 or step >= plan.size():
		return
	match cur["cmd"]:
		"wait":
			if t_step >= float(cur["sec"]):
				next_step()
		"level", "scene":
			if phase == "loading":
				if g.loader == null and is_instance_valid(g.current_scene) and g.current_scene != load_old_scene and g.current_scene.is_inside_tree():
					var ms = (OS.get_ticks_usec() - load_t0) / 1000.0
					emit({"event": "loaded", "what": cur.get("index", cur.get("path", "")), "load_ms": ms})
					get_tree().paused = false
					phase = "settle"
					t_step = 0.0
					post_frames = []
					post_load_ms = ms
			elif phase == "settle":
				if post_frames.size() < 40:
					post_frames.append(stepify(dt, 0.01))
				if t_step >= float(cur.get("settle", 1.5)):
					# time until the game runs smoothly: frames after the load up to the first run of 3 fast ones
					var stall = 0.0
					var run = 0
					var acc_ms = 0.0
					for v in post_frames:
						acc_ms += v
						if v < 4.0:
							run += 1
							if run >= 3:
								break
						else:
							run = 0
							stall = acc_ms
					emit({"event": "post", "what": cur.get("index", cur.get("path", "")), "load_ms": post_load_ms,
						"stall_ms": stall, "ready_ms": post_load_ms + stall, "frames": post_frames.slice(0, 11)})
					next_step()
		"firetest":
			if phase == "":
				ft_frames += 1
				var cur_ammo = ft_weapon.magazine_ammo[ft_idx]
				if cur_ammo < ft_last:
					ft_shots += ft_last - cur_ammo
					if ft_first < 0:
						ft_first = t_step
					ft_lastshot = t_step
				ft_last = cur_ammo
				if t_step >= float(cur["sec"]):
					Input.action_release("mouse_1")
					var span = ft_lastshot - ft_first
					emit({"event": "firetest", "label": cur.get("label", ""), "weapon": ft_idx, "shots": ft_shots,
						"rate": ((ft_shots - 1) / span) if span > 0 else 0.0, "fps": ft_frames / t_step, "died": g.player.died})
					phase = "ft_wait"
					t_step = 0.0
			elif t_step >= 0.6:
				next_step()
		"notifytest":
			var box = g.player.UI.get_node("Notification_Box")
			if nt_label == null and box.get_child_count() > nt_count:
				nt_label = box.get_child(0)
			if nt_label != null and is_instance_valid(nt_label) and nt_label.visible_characters >= nt_chars:
				emit({"event": "notifytest", "chars": nt_chars, "reveal_ms": (OS.get_ticks_usec() - nt_t0) / 1000.0})
				next_step()
			elif t_step > 5.0:
				emit({"event": "notifytest", "error": "timeout"})
				next_step()
		"cometest":
			if g.menu.get_node("Settings").rect_size.y >= 600:
				emit({"event": "cometest", "open_ms": (OS.get_ticks_usec() - nt_t0) / 1000.0})
				next_step()
			elif t_step > 5.0:
				emit({"event": "cometest", "error": "timeout"})
				next_step()
		"abmeasure":
			ab_t += dt / 1000.0
			var tick_frame = Engine.get_physics_frames() != ab_last_tick
			ab_last_tick = Engine.get_physics_frames()
			if ab_t > 0.06:
				ab_frames[ab_state] += 1
				ab_ms[ab_state] += dt
				if not tick_frame:
					ab_free_n[ab_state] += 1
					ab_free_ms[ab_state] += dt
				else:
					ab_tick_n[ab_state] += 1
					ab_tick_ms[ab_state] += dt
			if ab_t >= float(cur.get("period", 0.5)):
				ab_t = 0.0
				ab_state = 1 - ab_state
				OS.set_environment(cur["env"], str(ab_state))
			if t_step >= float(cur["sec"]):
				OS.set_environment(cur["env"], "1")
				emit({"event": "abmeasure", "label": cur.get("label", ""), "env": cur["env"],
					"fps_on": 1000.0 * ab_frames[1] / max(ab_ms[1], 0.001), "fps_off": 1000.0 * ab_frames[0] / max(ab_ms[0], 0.001),
					"free_fps_on": 1000.0 * ab_free_n[1] / max(ab_free_ms[1], 0.001), "free_fps_off": 1000.0 * ab_free_n[0] / max(ab_free_ms[0], 0.001),
					"tick_ms_on": ab_tick_ms[1] / max(ab_tick_n[1], 1), "tick_ms_off": ab_tick_ms[0] / max(ab_tick_n[0], 1),
					"frames_on": ab_frames[1], "frames_off": ab_frames[0]})
				next_step()
		"flycam":
			fly_frames.append(dt)
			fly_point_n += 1
			fly_point_ms += dt
			fly_t += dt / 1000.0
			if fly_frames.size() % 40 == 1:
				fly_draws += Performance.get_monitor(Performance.RENDER_DRAW_CALLS_IN_FRAME)
				fly_draws_n += 1
			if is_instance_valid(fly_cam):
				fly_cam.rotate_y(deg2rad(360.0 / float(cur.get("sec", 1.0))) * dt / 1000.0)
			if fly_t >= float(cur.get("sec", 1.0)):
				fly_point_fps.append(stepify(1000.0 * fly_point_n / max(fly_point_ms, 0.001), 1.0))
				fly_point_n = 0
				fly_point_ms = 0.0
				fly_t = 0.0
				fly_i += 1
				if fly_i >= fly_points.size() or not is_instance_valid(fly_cam):
					var fs = fly_frames.duplicate()
					fs.sort()
					var ftotal = 0.0
					var o8 = 0
					var o16 = 0
					var o33 = 0
					for v in fs:
						ftotal += v
						if v > 8.34:
							o8 += 1
						if v > 16.7:
							o16 += 1
						if v > 33.4:
							o33 += 1
					emit({"event": "flycam", "label": cur.get("label", ""), "points": fly_points.size(), "frames": fs.size(),
						"fps_avg": 1000.0 * fs.size() / max(ftotal, 0.001), "ms_p50": pct(fs, 0.5), "ms_p99": pct(fs, 0.99),
						"ms_p999": pct(fs, 0.999), "ms_max": fs[fs.size() - 1], "over8": o8, "over16": o16, "over33": o33,
						"draws_avg": fly_draws / max(fly_draws_n, 1), "point_fps": fly_point_fps})
					print("BENCH_MARK flycam done " + str(cur.get("label", "")))
					if is_instance_valid(fly_cam):
						fly_cam.queue_free()
					fly_cam = null
					if is_instance_valid(fly_prev_cam):
						fly_prev_cam.current = true
					next_step()
				else:
					_fly_place()
		"measure":
			frames.append(dt)
			# frames in which a physics tick ran, and the others
			if Engine.get_physics_frames() != tick_last:
				tick_last = Engine.get_physics_frames()
				tick_ms += dt
				tick_n += 1
			else:
				free_ms += dt
				free_n += 1
			if dt > 16.7:
				hitches.append([stepify(t_step, 0.01), stepify(dt, 0.1), stepify(t_step * spin_speed, 1.0)])
			# The render counters are answered by the render thread, which has to finish its frame
			# first: asking every frame would keep the two threads from working side by side.
			if frames.size() % 40 == 1:
				for k in MON:
					acc[k] += Performance.get_monitor(MON[k])
				acc_n += 1
			if spin_speed != 0.0 and is_instance_valid(g.player):
				g.player.rotate_y(deg2rad(spin_speed) * delta)
			if t_step >= float(cur["sec"]):
				var s = frames.duplicate()
				s.sort()
				var total = 0.0
				for v in s:
					total += v
				var r = {"event": "measure", "label": cur.get("label", ""), "frames": s.size(),
					"fps_avg": 1000.0 * s.size() / total, "ms_avg": total / s.size(),
					"ms_p50": pct(s, 0.5), "ms_p99": pct(s, 0.99), "ms_max": s[s.size() - 1]}
				r["tick_n"] = tick_n
				r["tick_ms_avg"] = stepify(tick_ms / max(tick_n, 1), 0.001)
				r["free_n"] = free_n
				r["free_ms_avg"] = stepify(free_ms / max(free_n, 1), 0.001)
				r["tick_share"] = stepify(tick_ms / max(total, 0.001), 0.001)
				var h8 = 0
				var h16 = 0
				var h33 = 0
				var hitch_ms = 0.0
				for v in s:
					if v > 8.34:
						h8 += 1
					if v > 16.7:
						h16 += 1
						hitch_ms += v
					if v > 33.4:
						h33 += 1
				var hist = [0, 0, 0, 0, 0, 0, 0]
				for v in s:
					if v < 6.0:
						hist[0] += 1
					elif v < 7.6:
						hist[1] += 1
					elif v < 9.1:
						hist[2] += 1
					elif v < 15.0:
						hist[3] += 1
					elif v < 18.3:
						hist[4] += 1
					elif v < 26.5:
						hist[5] += 1
					else:
						hist[6] += 1
				r["hist"] = hist
				r["over8"] = h8
				r["over16"] = h16
				r["over33"] = h33
				r["hitch_ms"] = stepify(hitch_ms, 0.1)
				r["hitches"] = hitches
				for k in MON:
					var v = acc[k] / acc_n
					if k in ["proc_ms", "phys_ms"]:
						v *= 1000.0
					elif k in ["vram_mb", "mem_mb"]:
						v /= 1048576.0
					r[k] = stepify(v, 0.01)
				for k in ["fps_avg", "ms_avg", "ms_p50", "ms_p99", "ms_max"]:
					r[k] = stepify(r[k], 0.01)
				emit(r)
				next_step()
		_:
			pass
