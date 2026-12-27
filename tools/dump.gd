extends SceneTree

# Build-time verification tool (not shipped): writes a canonical fingerprint of
# every resource listed in CS_DUMP_LIST, as the engine sees it after loading.
# Run once against the original text files and once against the converted
# binary files; identical fingerprints mean the conversion is lossless.

var memo := {}
var visiting := {}

func canon(v) -> String:
	match typeof(v):
		TYPE_OBJECT:
			if v == null:
				return "null"
			if not (v is Resource):
				return "obj<" + v.get_class() + ">"
			var p: String = v.resource_path
			if p != "" and p.find("::") == -1:
				return "ext<" + p + ">"
			var id = v.get_instance_id()
			if memo.has(id):
				return memo[id]
			if visiting.has(id):
				return "cycle<" + v.get_class() + ">"
			visiting[id] = true
			var s = "sub<" + v.get_class() + ">{"
			for prop in v.get_property_list():
				if not (prop.usage & PROPERTY_USAGE_STORAGE):
					continue
				if prop.name in ["resource_path", "resource_local_to_scene", "resource_name"]:
					if prop.name == "resource_path":
						continue
				s += prop.name + "=" + canon(v.get(prop.name)) + ";"
			s += "}"
			visiting.erase(id)
			if s.length() > 96:
				s = "sub<" + v.get_class() + ">#" + s.md5_text()
			memo[id] = s
			return s
		TYPE_ARRAY:
			var s = "["
			for e in v:
				s += canon(e) + ","
			return s + "]"
		TYPE_DICTIONARY:
			var s = "{"
			for k in v:
				s += canon(k) + ":" + canon(v[k]) + ","
			return s + "}"
		_:
			var s = var2str(v)
			if s.length() > 256:
				return "big#" + s.md5_text()
			return s

func _initialize():
	var paths := []
	var f = File.new()
	f.open(OS.get_environment("CS_DUMP_LIST"), File.READ)
	while not f.eof_reached():
		var l = f.get_line().strip_edges()
		if l != "":
			paths.append(l)
	f.close()
	var full = OS.get_environment("CS_DUMP_FULL")
	var o = File.new()
	o.open(OS.get_environment("CS_DUMP_OUT"), File.WRITE)
	var n := 0
	for p in paths:
		memo.clear()
		visiting.clear()
		var res = ResourceLoader.load(p, "", true)
		if res == null:
			o.store_line(p + "\tLOAD_FAILED")
			continue
		var s: String
		var extra := ""
		if res is PackedScene:
			var b = res._bundled
			s = canon(b)
			extra = "nodes=%d" % res.get_state().get_node_count()
		else:
			s = res.get_class() + "{"
			for prop in res.get_property_list():
				if not (prop.usage & PROPERTY_USAGE_STORAGE) or prop.name == "resource_path":
					continue
				s += prop.name + "=" + canon(res.get(prop.name)) + ";"
			s += "}"
		o.store_line("%s\t%s\t%s\tlen=%d" % [p, s.md5_text(), extra, s.length()])
		if full != "" and p == full:
			var ff = File.new()
			ff.open(OS.get_environment("CS_DUMP_OUT") + ".full", File.WRITE)
			ff.store_string(s)
			ff.close()
		n += 1
		res = null
	o.close()
	print("DUMP: done %d" % n)
	quit()
