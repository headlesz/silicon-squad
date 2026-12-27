extends SceneTree

# Compiles GDScript sources to the engine's bytecode format (.gdc), the form scripts have in an
# exported game. Usage:
#   <engine> --path <any project> -s compile_scripts.gd   with the environment variable
#   GDC_LIST = text file, one "<source.gd><tab><output.gdc>" per line (absolute paths)

func _init():
	var list_path = OS.get_environment("GDC_LIST")
	var f = File.new()
	if list_path == "" or f.open(list_path, File.READ) != OK:
		print("GDC: cannot open list")
		quit(1)
		return
	var ok = 0
	var failed = 0
	while not f.eof_reached():
		var parts = f.get_line().split("\t")
		if parts.size() != 2:
			continue
		var src = File.new()
		if src.open(parts[0], File.READ) != OK:
			print("GDC: cannot read ", parts[0])
			failed += 1
			continue
		var script = GDScript.new()
		script.source_code = src.get_as_text()
		src.close()
		var code = script.get_as_byte_code()
		if code.size() == 0:
			print("GDC: no bytecode for ", parts[0])
			failed += 1
			continue
		var dst = File.new()
		if dst.open(parts[1], File.WRITE) != OK:
			print("GDC: cannot write ", parts[1])
			failed += 1
			continue
		dst.store_buffer(code)
		dst.close()
		ok += 1
	f.close()
	print("GDC: compiled ", ok, ", failed ", failed)
	quit(1 if failed > 0 else 0)
