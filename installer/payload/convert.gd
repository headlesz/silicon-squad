extends SceneTree

# Converts the text scenes and resources of a pack to Godot's binary format, the way Godot's own
# exporter does ("convert text resources to binary"). Reads res://, writes to a folder outside.
#   SS_LIST  text file, one res:// path per line      SS_OUT  folder the results go to
# Says on stderr (which is not buffered) how each file went: "SS ok", "SS skip" or "SS fail".

func _init():
	var list = File.new()
	var out = OS.get_environment("SS_OUT")
	if out == "" or list.open(OS.get_environment("SS_LIST"), File.READ) != OK:
		printerr("SS abort")
		quit(1)
		return
	var dir = Directory.new()
	while not list.eof_reached():
		var p = list.get_line().strip_edges()
		if p == "":
			continue
		var res = ResourceLoader.load(p, "", true)
		if res == null:
			printerr("SS fail")
			continue
		if res is GDNativeLibrary:
			printerr("SS skip")
			continue
		var dst = out.plus_file(p.substr(6)) + ".converted." + ("scn" if p.ends_with(".tscn") else "res")
		dir.make_dir_recursive(dst.get_base_dir())
		printerr("SS ok" if ResourceSaver.save(dst, res, 0) == OK else "SS fail")
		res = null
	list.close()
	printerr("SS done")
	quit()
