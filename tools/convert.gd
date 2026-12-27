extends SceneTree

# Build-time tool (not shipped): converts text scenes/resources (.tscn/.tres) to
# Godot's binary format (.scn/.res) and writes "<file>.remap" entries, which is
# exactly what Godot's own exporter does with "convert text resources to binary".
#
# env CS_CONV_LIST : optional file with one res:// path per line (default: all)
# env CS_CONV_OUT  : report file (json lines)

var report := []

func list_all(dir_path: String, out: Array) -> void:
	var d = Directory.new()
	if d.open(dir_path) != OK:
		return
	d.list_dir_begin(true, false)
	while true:
		var f = d.get_next()
		if f == "":
			break
		var p = dir_path.plus_file(f)
		if d.current_is_dir():
			if f in ["_bench", "_tools", ".import"]:
				continue
			list_all(p, out)
		elif f.ends_with(".tscn") or f.ends_with(".tres"):
			out.append(p)
	d.list_dir_end()

func _initialize():
	var paths := []
	var lst = OS.get_environment("CS_CONV_LIST")
	if lst != "":
		var f = File.new()
		f.open(lst, File.READ)
		while not f.eof_reached():
			var l = f.get_line().strip_edges()
			if l != "":
				paths.append(l)
		f.close()
	else:
		list_all("res://", paths)
	paths.sort()
	print("CONVERT: %d files" % paths.size())
	var ok := 0
	var skipped := 0
	var failed := 0
	var dir = Directory.new()
	for p in paths:
		var ext = "scn" if p.ends_with(".tscn") else "res"
		var dst = p + ".converted." + ext
		var remap = p + ".remap"
		# always convert from the original text file, never through an old remap
		if dir.file_exists(remap):
			dir.remove(remap)
		var t0 = OS.get_ticks_usec()
		var res = ResourceLoader.load(p, "", true)
		var t_load = (OS.get_ticks_usec() - t0) / 1000.0
		if res == null:
			failed += 1
			report.append({"path": p, "status": "load_failed"})
			print("CONVERT: load failed ", p)
			continue
		if res is GDNativeLibrary:
			skipped += 1
			report.append({"path": p, "status": "skipped", "why": res.get_class()})
			continue
		var err = ResourceSaver.save(dst, res, 0)
		if err != OK:
			failed += 1
			report.append({"path": p, "status": "save_failed", "err": err})
			print("CONVERT: save failed ", p, " err ", err)
			continue
		var f = File.new()
		f.open(remap, File.WRITE)
		f.store_string("[remap]\n\npath=\"%s\"\n" % dst)
		f.close()
		ok += 1
		report.append({"path": p, "status": "ok", "class": res.get_class(), "text_load_ms": stepify(t_load, 0.1)})
		res = null
	var out = OS.get_environment("CS_CONV_OUT")
	if out != "":
		var f = File.new()
		f.open(out, File.WRITE)
		for r in report:
			f.store_line(to_json(r))
		f.close()
	print("CONVERT: done ok=%d skipped=%d failed=%d" % [ok, skipped, failed])
	quit()
