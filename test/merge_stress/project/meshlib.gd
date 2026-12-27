extends Reference
# Procedural meshes for the merged-draws stress test. Everything is deterministic (no RNG).

const F_NORMAL = 1
const F_TANGENT = 2
const F_COLOR = 4
const F_UV = 8
const F_UV2 = 16
const F_BONES = 32
const F_INDEX = 64
const F_ALL = 1 | 2 | 4 | 8 | 16 | 64

# Compress flag sets (numeric values of VisualServer::ArrayFormat in 3.5).
const C_NONE = 0
const C_VERTEX = 512
const C_OCT = 2097152
const C_DYNAMIC = 1048576
const C_DEFAULT = 2194432 # normal, tangent, colour, uv, uv2, weights + octahedral
const C_DEFAULT_NO_OCT = 97280
const C_ALL = 2194432 | 512 | 131072 # also half float vertices and (ignored) index compression

static func surf_point(shape, u, v, sd):
	var a = u * TAU
	var b = v * PI
	if shape == 0: # blob
		var r = 0.5 + 0.08 * sin(a * (2 + sd % 3) + sd) * sin(b * (1 + sd % 4))
		return Vector3(r * sin(b) * cos(a), r * cos(b), r * sin(b) * sin(a))
	elif shape == 1: # torus
		var R = 0.36
		var r2 = 0.14 + 0.03 * sin(a * (1 + sd % 5))
		var bb = v * TAU
		return Vector3((R + r2 * cos(bb)) * cos(a), r2 * sin(bb), (R + r2 * cos(bb)) * sin(a))
	elif shape == 2: # wavy sheet (open)
		return Vector3(u - 0.5, 0.12 * sin(u * 6.0 + sd) * cos(v * 5.0 + sd * 0.7), v - 0.5)
	else: # open cone
		var rr = 0.15 + 0.3 * v + 0.03 * sin(a * (3 + sd % 3))
		return Vector3(rr * cos(a), 0.5 - v, rr * sin(a))

static func _vertex(shape, u, v, sd):
	var p = surf_point(shape, u, v, sd)
	var pu = surf_point(shape, u + 0.002, v, sd) - p
	var pv = surf_point(shape, u, v + 0.002, sd) - p
	var n = pu.cross(pv)
	if n.length() < 1e-12:
		n = p
	if n.length() < 1e-12:
		n = Vector3(0, 1, 0)
	n = n.normalized()
	var t = pu
	if t.length() < 1e-12:
		t = Vector3(1, 0, 0)
	t = t.normalized()
	return [p, n, t]

# A (nu x nv) grid over a parametric surface. Returns the arrays for add_surface_from_arrays.
static func make_arrays(shape, nu, nv, flags, sd):
	var gp = []
	var gn = []
	var gt = []
	for j in range(nv + 1):
		var v = float(j) / nv
		for i in range(nu + 1):
			var u = float(i) / nu
			var r = _vertex(shape, u, v, sd)
			gp.append(r[0])
			gn.append(r[1])
			gt.append(r[2])
	# Front faces are clockwise in Godot: pick the winding that agrees with the normals.
	var w = nu + 1
	var mid = (nv / 2) * w + nu / 2
	var fn = (gp[mid + w] - gp[mid]).cross(gp[mid + 1] - gp[mid])
	var flip = fn.dot(gn[mid]) < 0.0
	var order = []
	for j in range(nv):
		for i in range(nu):
			var i0 = j * w + i
			var i1 = i0 + 1
			var i2 = i0 + w
			var i3 = i2 + 1
			if flip:
				order.append_array([i0, i2, i1, i1, i2, i3])
			else:
				order.append_array([i0, i1, i2, i1, i3, i2])

	var verts = PoolVector3Array()
	var normals = PoolVector3Array()
	var tangents = PoolRealArray()
	var colors = PoolColorArray()
	var uvs = PoolVector2Array()
	var uv2s = PoolVector2Array()
	var bones = PoolIntArray()
	var weights = PoolRealArray()
	var src = []
	if flags & F_INDEX:
		src = range(gp.size())
	else:
		src = order
	# Sized first and then filled: appending copies the whole array every time under
	# AddressSanitizer, which takes minutes for the large meshes.
	var count = src.size()
	verts.resize(count)
	if flags & F_NORMAL:
		normals.resize(count)
	if flags & F_TANGENT:
		tangents.resize(count * 4)
	if flags & F_COLOR:
		colors.resize(count)
	if flags & F_UV:
		uvs.resize(count)
	if flags & F_UV2:
		uv2s.resize(count)
	if flags & F_BONES:
		bones.resize(count * 4)
		weights.resize(count * 4)
	var q = 0
	for k in src:
		var j = k / w
		var i = k % w
		var u = float(i) / nu
		var v = float(j) / nv
		verts[q] = gp[k]
		if flags & F_NORMAL:
			normals[q] = gn[k]
		if flags & F_TANGENT:
			var t = gt[k]
			tangents[q * 4] = t.x
			tangents[q * 4 + 1] = t.y
			tangents[q * 4 + 2] = t.z
			tangents[q * 4 + 3] = 1.0
		if flags & F_COLOR:
			colors[q] = Color(0.55 + 0.45 * sin(u * 7.0 + sd), 0.55 + 0.45 * cos(v * 5.0 + sd * 2.0), 0.55 + 0.45 * sin((u + v) * 3.0), 1.0)
		if flags & F_UV:
			uvs[q] = Vector2(u * 2.0, v * 2.0)
		if flags & F_UV2:
			uv2s[q] = Vector2(u, v)
		if flags & F_BONES:
			bones[q * 4] = 0
			bones[q * 4 + 1] = 1
			bones[q * 4 + 2] = 2
			bones[q * 4 + 3] = 0
			var w1 = clamp(1.0 - abs(v - 0.5) * 2.0, 0.0, 1.0)
			var w0 = clamp(1.0 - v * 2.0, 0.0, 1.0)
			var w2 = clamp(v * 2.0 - 1.0, 0.0, 1.0)
			var ws = w0 + w1 + w2
			weights[q * 4] = w0 / ws
			weights[q * 4 + 1] = w1 / ws
			weights[q * 4 + 2] = w2 / ws
			weights[q * 4 + 3] = 0.0
		q += 1
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	if flags & F_NORMAL:
		arrays[Mesh.ARRAY_NORMAL] = normals
	if flags & F_TANGENT:
		arrays[Mesh.ARRAY_TANGENT] = tangents
	if flags & F_COLOR:
		arrays[Mesh.ARRAY_COLOR] = colors
	if flags & F_UV:
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	if flags & F_UV2:
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	if flags & F_BONES:
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
	if flags & F_INDEX:
		arrays[Mesh.ARRAY_INDEX] = PoolIntArray(order)
	return arrays

static func make_mesh(shape, nu, nv, flags, sd, compress = 2194432):
	var m = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, make_arrays(shape, nu, nv, flags, sd), [], compress)
	return m

static func add_surface(m, shape, nu, nv, flags, sd, compress = 2194432):
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, make_arrays(shape, nu, nv, flags, sd), [], compress)

# Other primitive types. n: size parameter. flags: F_NORMAL, F_COLOR, F_INDEX.
static func make_prim_arrays(prim, n, flags, sd):
	var verts = PoolVector3Array()
	var normals = PoolVector3Array()
	var colors = PoolColorArray()
	var pts = []
	if prim == Mesh.PRIMITIVE_POINTS:
		for i in range(n):
			var t = float(i) / n
			var a = t * TAU * (3 + sd % 4)
			var y = 1.0 - 2.0 * t
			var r = sqrt(max(0.0, 1.0 - y * y))
			pts.append(Vector3(r * cos(a), y, r * sin(a)) * 0.5)
	elif prim == Mesh.PRIMITIVE_LINES:
		for i in range(n):
			var a = float(i) / n * TAU
			var p = Vector3(cos(a), sin(a * (2 + sd % 3)) * 0.4, sin(a)) * 0.5
			pts.append(p * 0.4)
			pts.append(p)
	elif prim == Mesh.PRIMITIVE_LINE_STRIP or prim == Mesh.PRIMITIVE_LINE_LOOP:
		for i in range(n):
			var a = float(i) / n * TAU
			var q = 2 + sd % 3
			pts.append(Vector3(cos(a) * (0.35 + 0.12 * cos(q * a)), 0.2 * sin(q * a), sin(a) * (0.35 + 0.12 * cos(q * a))))
	elif prim == Mesh.PRIMITIVE_TRIANGLE_STRIP:
		for i in range(n):
			var a = float(i) / n * TAU * 1.5
			var c = Vector3(cos(a) * 0.4, float(i) / n - 0.5, sin(a) * 0.4)
			var side = Vector3(cos(a + sd), 0.3, sin(a + sd)).normalized() * 0.08
			pts.append(c - side)
			pts.append(c + side)
	elif prim == Mesh.PRIMITIVE_TRIANGLE_FAN:
		pts.append(Vector3(0, 0.15, 0))
		for i in range(n + 1):
			var a = -float(i) / n * TAU
			pts.append(Vector3(cos(a), 0.05 * sin(a * (3 + sd % 3)), sin(a)) * 0.5)
	else: # triangles: separate little triangles
		for i in range(n):
			var a = float(i) / n * TAU
			var c = Vector3(cos(a), sin(a * 2.0) * 0.3, sin(a)) * 0.4
			pts.append(c)
			pts.append(c + Vector3(0.0, 0.1, 0.0))
			pts.append(c + Vector3(cos(a + 1.5), 0.0, sin(a + 1.5)) * 0.1)
	var idx = PoolIntArray()
	for i in range(pts.size()):
		var p = pts[i]
		verts.append(p)
		if flags & F_NORMAL:
			var nn = p
			if nn.length() < 1e-6:
				nn = Vector3(0, 1, 0)
			normals.append(nn.normalized())
		if flags & F_COLOR:
			var t = float(i) / pts.size()
			colors.append(Color(0.5 + 0.5 * sin(t * 9.0 + sd), 0.5 + 0.5 * cos(t * 5.0), 0.5 + 0.5 * sin(t * 3.0 + 1.0), 1.0))
		idx.append(i)
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	if flags & F_NORMAL:
		arrays[Mesh.ARRAY_NORMAL] = normals
	if flags & F_COLOR:
		arrays[Mesh.ARRAY_COLOR] = colors
	if flags & F_INDEX:
		arrays[Mesh.ARRAY_INDEX] = idx
	return arrays

static func make_prim_mesh(prim, n, flags, sd, compress = 2194432):
	var m = ArrayMesh.new()
	m.add_surface_from_arrays(prim, make_prim_arrays(prim, n, flags, sd), [], compress)
	return m

# One quad (two triangles), optionally indexed; tiny, for scenes with very many surfaces.
static func quad_arrays(size, sd, indexed):
	var verts = PoolVector3Array()
	var normals = PoolVector3Array()
	var colors = PoolColorArray()
	var h = size * 0.5
	var c = Color(0.5 + 0.5 * sin(sd * 0.37), 0.5 + 0.5 * sin(sd * 0.91 + 1.0), 0.5 + 0.5 * sin(sd * 1.73 + 2.0), 1.0)
	var p = [Vector3(-h, -h, 0), Vector3(-h, h, 0), Vector3(h, h, 0), Vector3(h, -h, 0)]
	var order = [0, 1, 2, 0, 2, 3]
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	if indexed:
		for i in range(4):
			verts.append(p[i])
			normals.append(Vector3(0, 0, 1))
			colors.append(c)
		arrays[Mesh.ARRAY_INDEX] = PoolIntArray(order)
	else:
		for i in order:
			verts.append(p[i])
			normals.append(Vector3(0, 0, 1))
			colors.append(c)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	return arrays

# Deterministic noise texture.
static func make_texture(size, sd, with_alpha = false):
	var img = Image.new()
	img.create(size, size, false, Image.FORMAT_RGBA8)
	img.lock()
	for y in range(size):
		for x in range(size):
			var fx = float(x) / size
			var fy = float(y) / size
			var r = 0.5 + 0.5 * sin((fx * 6.0 + sd) * TAU * 0.5) * cos(fy * TAU * 2.0)
			var g = 0.5 + 0.5 * sin((fx + fy) * TAU * (1 + sd % 3))
			var b = 0.5 + 0.5 * cos((fx - fy) * TAU * 2.0 + sd)
			var a = 1.0
			if with_alpha:
				a = clamp(0.5 + 0.6 * sin(fx * TAU * 3.0) * sin(fy * TAU * 3.0), 0.0, 1.0)
			img.set_pixel(x, y, Color(0.3 + 0.7 * r, 0.3 + 0.7 * g, 0.3 + 0.7 * b, a))
	img.unlock()
	var tex = ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_MIPMAPS | Texture.FLAG_REPEAT | Texture.FLAG_FILTER)
	return tex

static func make_normal_texture(size, sd):
	var img = Image.new()
	img.create(size, size, false, Image.FORMAT_RGBA8)
	img.lock()
	for y in range(size):
		for x in range(size):
			var fx = float(x) / size
			var fy = float(y) / size
			var nx = 0.35 * sin(fx * TAU * 4.0 + sd)
			var ny = 0.35 * cos(fy * TAU * 4.0)
			var nz = sqrt(max(0.0, 1.0 - nx * nx - ny * ny))
			img.set_pixel(x, y, Color(nx * 0.5 + 0.5, ny * 0.5 + 0.5, nz * 0.5 + 0.5, 1.0))
	img.unlock()
	var tex = ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_MIPMAPS | Texture.FLAG_REPEAT | Texture.FLAG_FILTER)
	return tex
