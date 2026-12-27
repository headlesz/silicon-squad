extends Spatial
# Helpers of the merged-draws stress test: scenario bookkeeping, frame grabbing, image
# comparison, and the three kinds of exactness check (check / watch / replay).

const ML = preload("res://meshlib.gd")

var out_dir = ""
var world = null
var cam = null
var merge_on = true
var slow_mode = false # set for the AddressSanitizer binary: shorter replays
var save_all = false # also save a picture of every check that passes (to look at the scenes)

var scn = ""
var scn_fail = 0
var scn_checks = 0
var scn_inconclusive = 0
var scn_merged = 0 # largest drop in draw calls or surface changes seen with the feature on
var scn_t0 = 0
var scn_details_left = 0
var progress_ms = 0
var total_fail = 0
var total_scn = 0
var replay_pass = 0 # 0/1: reference passes (feature off), 2: feature on
var last_draws = [0, 0, 0, 0] # of the last check(): draw calls on, off, surface changes on, off

var _lib = {}

# Two-process mode, for binaries that cannot switch the feature while they run (release builds):
# one run started with the feature off records a digest of every picture ("record"), a second
# run started with it on compares ("verify"). Nothing is switched inside a run.
var xproc = ""
var xproc_path = ""
var xproc_data = {}

# ---------------------------------------------------------------- frames and time

func frames(n):
	for _i in range(n):
		yield(get_tree(), "idle_frame")

func secs(t):
	var t0 = OS.get_ticks_msec()
	yield(get_tree(), "idle_frame")
	while OS.get_ticks_msec() - t0 < t * 1000.0:
		yield(get_tree(), "idle_frame")

func settle(t = 1.3):
	yield(secs(t), "completed")

# The render thread reads the variable at the start of every frame it draws. It is idle when
# force_sync() returns, so setenv never runs while it is in getenv.
func set_merge(on):
	set_merge_now(on)
	yield(frames(3), "completed")

func set_merge_now(on):
	if xproc != "":
		return
	VisualServer.force_sync()
	OS.set_environment("GODOT_GLES3_MERGE_DRAWS", "1" if on else "0")
	merge_on = on

func xproc_load():
	var f = File.new()
	if f.open(xproc_path, File.READ) == OK:
		xproc_data = parse_json(f.get_as_text())
		f.close()

func xproc_save():
	var f = File.new()
	f.open(xproc_path, File.WRITE)
	f.store_string(to_json(xproc_data))
	f.close()

# One step of the two-process mode: digests is what this run saw (a list); stable says whether
# this run would vouch for it (the picture did not change by itself).
func _xproc_step(kind, label, digests, stable, extra):
	var key = scn + "|" + kind + "|" + label
	var status = "PASS"
	var detail = ""
	if xproc == "record":
		xproc_data[key] = {"d": digests, "stable": stable, "extra": extra}
		detail = "recorded=%d" % digests.size()
		if not stable:
			status = "INCONCLUSIVE"
	else:
		if not xproc_data.has(key) or not xproc_data[key]["stable"] or not stable:
			status = "INCONCLUSIVE"
			detail = "no_stable_reference"
		else:
			var ref = xproc_data[key]["d"]
			var bad = 0
			var first_bad = -1
			if kind == "replay":
				for k in range(digests.size()):
					if k >= ref.size() or digests[k] != ref[k]:
						bad += 1
						if first_bad < 0:
							first_bad = k
			else:
				# every picture of this run has to be the one picture of the reference
				for k in range(digests.size()):
					if digests[k] != ref[0]:
						bad += 1
						if first_bad < 0:
							first_bad = k
			detail = "compared=%d bad=%d first_bad=%d reference_%s this_run_%s" % [digests.size(), bad, first_bad, str(xproc_data[key]["extra"]), str(extra)]
			if bad > 0:
				status = "FAIL"
	_record(status)
	print("XPROC ", scn, " ", kind, ":", label, " ", status, " ", detail)
	return status

func grab():
	VisualServer.force_sync()
	progress_ms = OS.get_ticks_msec()
	return get_viewport().get_texture().get_data()

func digest(img):
	var ctx = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(img.get_data())
	return ctx.finish().hex_encode()

func rinfo(what):
	return VisualServer.get_render_info(what)

func measure_fps():
	var t0 = OS.get_ticks_usec()
	yield(frames(20), "completed")
	var dt = (OS.get_ticks_usec() - t0) / 1000000.0
	if xproc != "":
		return 90.0 # both runs have to draw the same frames
	return 20.0 / max(dt, 0.0001)

# ---------------------------------------------------------------- scenarios

func begin_scn(name):
	scn = name
	scn_fail = 0
	scn_checks = 0
	scn_inconclusive = 0
	scn_merged = 0
	scn_details_left = 3
	scn_t0 = OS.get_ticks_msec()
	progress_ms = scn_t0
	print("SCN_BEGIN ", name)

func end_scn():
	var status = "PASS"
	if scn_fail > 0:
		status = "FAIL"
	elif scn_inconclusive > 0:
		status = "INCONCLUSIVE"
	elif scn_checks == 0:
		status = "NOCHECK"
	if status != "PASS":
		total_fail += 1
	total_scn += 1
	print("SCN_END ", scn, " ", status, " checks=", scn_checks, " fails=", scn_fail, " inconclusive=", scn_inconclusive, " merged=", scn_merged, " ms=", OS.get_ticks_msec() - scn_t0)

func note(text):
	progress_ms = OS.get_ticks_msec()
	print("NOTE ", scn, " ", text)

func reset_world():
	if world != null:
		world.queue_free()
		world = null
	Engine.time_scale = 1.0
	get_viewport().debug_draw = Viewport.DEBUG_DRAW_DISABLED
	yield(set_merge(true), "completed")
	world = Spatial.new()
	world.name = "World"
	add_child(world)
	cam = Camera.new()
	world.add_child(cam)
	cam.translation = Vector3(0, 0, 14)
	cam.fov = 50
	cam.near = 0.1
	cam.far = 400.0
	cam.current = true
	yield(frames(1), "completed")

# ---------------------------------------------------------------- scene building

func add_env(ambient = Color(0.25, 0.25, 0.3), bg = Color(0.05, 0.06, 0.09)):
	var we = WorldEnvironment.new()
	var e = Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = bg
	e.ambient_light_color = ambient
	e.ambient_light_energy = 1.0
	we.environment = e
	world.add_child(we)
	return e

func add_dir_light(rot_deg = Vector3(-50, 30, 0), color = Color(1, 1, 1), energy = 1.0):
	var l = DirectionalLight.new()
	l.rotation_degrees = rot_deg
	l.light_color = color
	l.light_energy = energy
	world.add_child(l)
	return l

func add_omni(pos, rng, color, energy = 1.5):
	var l = OmniLight.new()
	l.translation = pos
	l.omni_range = rng
	l.light_color = color
	l.light_energy = energy
	world.add_child(l)
	return l

func add_spot(pos, target, rng, angle, color, energy = 2.5):
	var l = SpotLight.new()
	world.add_child(l)
	l.look_at_from_position(pos, target, Vector3(0.1, 1, 0.2))
	l.spot_range = rng
	l.spot_angle = angle
	l.light_color = color
	l.light_energy = energy
	return l

func add_mi(mesh, pos, mat = null, parent = null):
	var mi = MeshInstance.new()
	mi.mesh = mesh
	if mat != null:
		mi.material_override = mat
	mi.translation = pos
	if parent == null:
		world.add_child(mi)
	else:
		parent.add_child(mi)
	return mi

# Position i of a grid centred on the origin, in the plane facing the camera.
func grid_pos(i, cols, total, sx = 1.2, sy = 1.2, z = 0.0):
	var rows = int(ceil(float(total) / cols))
	var cx = i % cols
	var cy = i / cols
	return Vector3((cx - (cols - 1) * 0.5) * sx, ((rows - 1) * 0.5 - cy) * sy, z)

# Deterministic pseudo-random numbers in 0..1 (no state).
func prand(i, salt = 0):
	var x = sin(float(i) * 12.9898 + float(salt) * 78.233) * 43758.5453
	return x - floor(x)

# Distinct small meshes, made once: mesh number i always is the same mesh.
func lib(i, flags = 1 | 8 | 64, compress = 2194432):
	var key = str(i) + "/" + str(flags) + "/" + str(compress)
	if not _lib.has(key):
		_lib[key] = ML.make_mesh(i % 4, 3 + (i * 5) % 9, 3 + (i * 3) % 7, flags, i, compress)
	return _lib[key]

func lib_big(which):
	var key = "big" + str(which)
	if not _lib.has(key):
		if which == 0: # indexed, more than 65535 vertices: 32 bit indices
			_lib[key] = ML.make_mesh(0, 300, 230, 1 | 8 | 64, 99)
		elif which == 1: # not indexed, more than 65535 vertices
			_lib[key] = ML.make_mesh(1, 110, 101, 1 | 8, 98)
		elif which == 2: # indexed 32 bit, uncompressed, all arrays
			_lib[key] = ML.make_mesh(3, 280, 240, 1 | 2 | 4 | 8 | 16 | 64, 97, 0)
		elif which == 3: # another one with the layout of the first: they share a page
			_lib[key] = ML.make_mesh(1, 290, 235, 1 | 8 | 64, 96)
	return _lib[key]

func std_material(color = Color(0.85, 0.85, 0.85)):
	var m = SpatialMaterial.new()
	m.albedo_color = color
	if not _lib.has("tex"):
		_lib["tex"] = ML.make_texture(64, 1)
	m.albedo_texture = _lib["tex"]
	return m

# A basic lit scene of n distinct meshes that share one material.
func base_scene(n = 40, cols = 8, sx = 1.7, sy = 1.6):
	add_env()
	add_dir_light()
	var omni = add_omni(Vector3(-3, 2, 4), 9.0, Color(1.0, 0.7, 0.5))
	var mat = std_material()
	var objs = []
	for i in range(n):
		var mi = add_mi(lib(i), grid_pos(i, cols, n, sx, sy), mat)
		mi.rotation = Vector3(0.3 + 0.1 * (i % 5), 0.2 * (i % 7), 0.0)
		objs.append(mi)
	return {"mat": mat, "objs": objs, "omni": omni}

# ---------------------------------------------------------------- comparing

func _safe(s):
	return s.replace(":", "_").replace("/", "_").replace(" ", "_")

func save_png(img, name):
	if out_dir == "":
		return
	var c = img.duplicate()
	c.convert(Image.FORMAT_RGBA8)
	c.flip_y()
	c.save_png(out_dir + "/" + _safe(scn) + "__" + _safe(name) + ".png")

# [] when both images are byte for byte the same; otherwise
# [pixels that differ, x0, y0, x1, y1, pixels that differ after conversion to 8 bit, largest 8 bit difference]
func compare_images(a, b):
	if a.get_width() != b.get_width() or a.get_height() != b.get_height() or a.get_format() != b.get_format():
		return [-1, 0, 0, 0, 0, -1, 0]
	var da = a.get_data()
	var db = b.get_data()
	if da == db:
		return []
	if scn_details_left <= 0:
		return [-2, 0, 0, 0, 0, -2, 0]
	scn_details_left -= 1
	var w = a.get_width()
	var h = a.get_height()
	var bpp = da.size() / (w * h)
	var row = w * bpp
	var a8 = a.duplicate()
	a8.convert(Image.FORMAT_RGBA8)
	var b8 = b.duplicate()
	b8.convert(Image.FORMAT_RGBA8)
	var ea = a8.get_data()
	var eb = b8.get_data()
	var nd = 0
	var n8 = 0
	var max8 = 0
	var x0 = w
	var y0 = h
	var x1 = -1
	var y1 = -1
	for y in range(h):
		var ra = da.subarray(y * row, (y + 1) * row - 1)
		var rb = db.subarray(y * row, (y + 1) * row - 1)
		if ra == rb:
			continue
		var sa = ea.subarray(y * w * 4, (y + 1) * w * 4 - 1)
		var sb = eb.subarray(y * w * 4, (y + 1) * w * 4 - 1)
		for x in range(w):
			var o = x * bpp
			var diff = false
			for k in range(bpp):
				if ra[o + k] != rb[o + k]:
					diff = true
					break
			if diff:
				nd += 1
				x0 = int(min(x0, x))
				x1 = int(max(x1, x))
				y0 = int(min(y0, y))
				y1 = int(max(y1, y))
				var d8 = 0
				for k in range(4):
					d8 = int(max(d8, abs(sa[x * 4 + k] - sb[x * 4 + k])))
				if d8 > 0:
					n8 += 1
					max8 = int(max(max8, d8))
	return [nd, x0, y0, x1, y1, n8, max8]

func describe(r):
	if r.size() == 0:
		return "same"
	if r[0] == -1:
		return "SIZE_OR_FORMAT_DIFFERS"
	if r[0] == -2:
		return "DIFFERS(not_counted)"
	# the image is upside down in memory: report rows as they are in the saved PNG
	return "DIFFERS(pixels=%d,bbox=%d,%d-%d,%d,pixels_8bit=%d,max_8bit=%d)" % [r[0], r[1], r[2], r[3], r[4], r[5], r[6]]

func _record(status):
	if status == "FAIL":
		scn_fail += 1
	elif status == "INCONCLUSIVE":
		scn_inconclusive += 1

# The scene must be frozen. Feature on, on again (control), off, off again (control), on.
func check(label):
	scn_checks += 1
	if xproc != "":
		yield(frames(3), "completed")
		var xa = grab()
		var xdc = rinfo(VisualServer.INFO_DRAW_CALLS_IN_FRAME)
		yield(frames(2), "completed")
		var xb = grab()
		var st = _xproc_step("check", label, [digest(xa)], xa.get_data() == xb.get_data(), "draws=%d" % xdc)
		if xproc == "record" or st != "PASS":
			save_png(xa, label + ("__feature_off_run" if xproc == "record" else "__this_run"))
		return
	yield(set_merge(true), "completed")
	var a = grab()
	var dc_on = rinfo(VisualServer.INFO_DRAW_CALLS_IN_FRAME)
	var sc_on = rinfo(VisualServer.INFO_SURFACE_CHANGES_IN_FRAME)
	yield(frames(2), "completed")
	var a2 = grab()
	yield(set_merge(false), "completed")
	var b = grab()
	var dc_off = rinfo(VisualServer.INFO_DRAW_CALLS_IN_FRAME)
	var sc_off = rinfo(VisualServer.INFO_SURFACE_CHANGES_IN_FRAME)
	yield(frames(2), "completed")
	var b2 = grab()
	yield(set_merge(true), "completed")
	var c = grab()
	var r_ctl_off = compare_images(b, b2)
	var r_ctl_on = compare_images(a, a2)
	var r1 = compare_images(a, b)
	var r2 = compare_images(c, b)
	var status = "PASS"
	var flicker = ""
	if r_ctl_off.size() > 0:
		status = "INCONCLUSIVE"
	elif r_ctl_on.size() > 0 or r1.size() > 0 or r2.size() > 0:
		status = "FAIL"
		# Does the picture of this scene change by itself with the feature off? (Stock Godot does
		# not keep the draw order of things that tie from frame to frame.)
		yield(set_merge(false), "completed")
		var fl = yield(count_changes(2.0), "completed")
		yield(set_merge(true), "completed")
		flicker = " feature_off_picture_changes=%d/%d_frames" % [fl[0], fl[1]]
		if fl[0] > 0:
			status = "INCONCLUSIVE"
	_record(status)
	last_draws = [dc_on, dc_off, sc_on, sc_off]
	scn_merged = int(max(scn_merged, max(dc_off - dc_on, sc_off - sc_on)))
	if status == "PASS" and save_all:
		save_png(a, label + "__view")
	if status != "PASS":
		save_png(a, label + "__on")
		save_png(b, label + "__off")
		if r_ctl_on.size() > 0:
			save_png(a2, label + "__on_again")
		if r_ctl_off.size() > 0:
			save_png(b2, label + "__off_again")
		if r2.size() > 0:
			save_png(c, label + "__on_after_off")
	print("CHECK ", scn, " ", label, " ", status, " draws_on=", dc_on, " draws_off=", dc_off, " surf_on=", sc_on, " surf_off=", sc_off,
			" on_vs_off=", describe(r1), " on2_vs_off=", describe(r2), " control_on=", describe(r_ctl_on), " control_off=", describe(r_ctl_off), flicker)

# Right after a change, with the feature on and the scene static from now on: grabs every frame
# for a while, then compares them all with one frame drawn with the feature off.
func watch(label, duration = 0.8):
	scn_checks += 1
	var uniq = [] # [image, index of the first frame, number of frames]
	var last = null
	var n = 0
	var t0 = OS.get_ticks_msec()
	var times = []
	var t_last = OS.get_ticks_usec()
	while true:
		yield(get_tree(), "idle_frame")
		var img = grab()
		var t_now = OS.get_ticks_usec()
		times.append((t_now - t_last) / 1000.0)
		t_last = t_now
		var d = img.get_data()
		if last == null or d != last:
			uniq.append([img, n, 1])
			last = d
		else:
			uniq[uniq.size() - 1][2] += 1
		n += 1
		if OS.get_ticks_msec() - t0 >= duration * 1000.0:
			break
	if xproc != "":
		var ds = []
		for u in uniq:
			ds.append(digest(u[0]))
		if xproc == "record":
			# the reference is the picture the scene ends up with; it should be the only one
			ds = [ds[ds.size() - 1]]
		var st = _xproc_step("watch", label, ds, xproc != "record" or uniq.size() == 1, "frames=%d" % n)
		if st == "FAIL":
			save_png(uniq[0][0], label + "__this_run_first_frame")
		return
	yield(set_merge(false), "completed")
	var ref = grab()
	yield(frames(2), "completed")
	var ref2 = grab()
	var r_ctl = compare_images(ref, ref2)
	var bad = 0
	var first_bad = -1
	var first_desc = "same"
	for u in uniq:
		var r = compare_images(u[0], ref)
		if r.size() > 0:
			bad += u[2]
			if first_bad < 0:
				first_bad = u[1]
				first_desc = describe(r)
				save_png(u[0], label + "__on_frame%d" % u[1])
				save_png(ref, label + "__off")
	var status = "PASS"
	var flicker = ""
	if r_ctl.size() > 0:
		status = "INCONCLUSIVE"
		save_png(ref, label + "__off")
		save_png(ref2, label + "__off_again")
	elif bad > 0:
		status = "FAIL"
		# still with the feature off: does the picture change by itself?
		var fl = yield(count_changes(max(2.0, duration)), "completed")
		flicker = " feature_off_picture_changes=%d/%d_frames" % [fl[0], fl[1]]
		if fl[0] > 0:
			status = "INCONCLUSIVE"
	_record(status)
	times.sort()
	print("WATCH ", scn, " ", label, " ", status, " frames=", n, " distinct=", uniq.size(), " bad_frames=", bad, " first_bad=", first_bad,
			" first_diff=", first_desc, " control_off=", describe(r_ctl), " frame_ms_median=%.1f frame_ms_max=%.1f" % [times[times.size() / 2], times[times.size() - 1]], flicker)
	yield(set_merge(true), "completed")

# A deterministic animation, frame k drawn after call(stepper, k). Drawn twice with the feature
# off (the second time to show it repeats exactly) and once with it on; every frame is compared.
func replay(label, n, stepper):
	scn_checks += 1
	if xproc != "":
		var passes = [[], []]
		for pass_i in range(-1, 2 if xproc == "record" else 1):
			replay_pass = 0
			call(stepper, -1)
			yield(frames(3), "completed")
			for k in range(n):
				call(stepper, k)
				yield(get_tree(), "idle_frame")
				if pass_i >= 0:
					passes[pass_i].append(digest(grab()))
		_xproc_step("replay", label, passes[0], xproc != "record" or passes[0] == passes[1], "frames=%d" % n)
		return
	var hashes = [[], [], []]
	var kept = {} # frame -> image of the pass with the feature on, where it differs
	var ctl_bad = 0
	var bad = 0
	var first_bad = -1
	# A pass that is not looked at comes first: what a pass leaves behind (the order in which
	# lights were paired with objects, for one) is then the same before each of the others.
	for pass_i in range(-1, 3):
		replay_pass = int(max(pass_i, 0))
		call(stepper, -1) # back to the initial state
		yield(set_merge(pass_i == 2), "completed")
		for k in range(n):
			call(stepper, k)
			yield(get_tree(), "idle_frame")
			if pass_i < 0:
				continue
			var img = grab()
			var hsh = digest(img)
			hashes[pass_i].append(hsh)
			if pass_i == 1 and hsh != hashes[0][k]:
				ctl_bad += 1
			if pass_i == 2 and hsh != hashes[1][k]:
				bad += 1
				if first_bad < 0:
					first_bad = k
				if kept.size() < 2:
					kept[k] = img
	# Draw the reference of the first frames that differ again, for the PNGs and the numbers.
	var first_desc = "same"
	replay_pass = 1
	yield(set_merge(false), "completed")
	for k in kept.keys():
		call(stepper, -1)
		for j in range(k + 1):
			call(stepper, j)
		yield(frames(3), "completed")
		var ref = grab()
		var r = compare_images(kept[k], ref)
		if k == first_bad:
			first_desc = describe(r)
			if digest(ref) != hashes[1][k]:
				first_desc += "(reference redrawn differs from its replay)"
		save_png(kept[k], label + "__on_frame%d" % k)
		save_png(ref, label + "__off_frame%d" % k)
	var status = "PASS"
	if ctl_bad > 0:
		status = "INCONCLUSIVE"
	elif bad > 0:
		status = "FAIL"
	_record(status)
	print("REPLAY ", scn, " ", label, " ", status, " frames=", n, " bad_frames=", bad, " first_bad=", first_bad, " first_diff=", first_desc, " control_bad_frames=", ctl_bad)
	replay_pass = 0
	yield(set_merge(true), "completed")

# Grabs every frame for a while with the feature as it is set, and counts how many times the
# picture changes although nothing in the scene does.
func count_changes(duration):
	var last = null
	var changes = 0
	var n = 0
	var t0 = OS.get_ticks_msec()
	while true:
		yield(get_tree(), "idle_frame")
		var d = grab().get_data()
		if last != null and d != last:
			changes += 1
		last = d
		n += 1
		if OS.get_ticks_msec() - t0 >= duration * 1000.0:
			break
	return [changes, n]
