class_name Track
extends Node3D
## Strecke, Gelände und Wald. Alles entsteht aus POINTS und einem festen Seed,
## dadurch ist die Welt auf beiden Handys identisch.

const POINTS: Array[Vector2] = [
	Vector2(-100, 220), Vector2(60, 225), Vector2(200, 200), Vector2(290, 130), Vector2(250, 50),
	Vector2(150, 40), Vector2(110, -20), Vector2(170, -80), Vector2(280, -90), Vector2(330, -170),
	Vector2(250, -240), Vector2(120, -220), Vector2(40, -150), Vector2(-20, -60), Vector2(-100, -30),
	Vector2(-160, -90), Vector2(-130, -190), Vector2(-220, -250), Vector2(-320, -190), Vector2(-310, -80),
	Vector2(-230, 0), Vector2(-290, 90), Vector2(-320, 180), Vector2(-230, 235)]
const HALF_WIDTH := 5.0
const STEP := 2.0
const CELL := 4.0
const X0 := -440.0
const Z0 := -350.0
const NX := 221
const NZ := 176
const REACH := 32.0

var pts := PackedVector2Array()   # Mittellinie, gleichmäßig alle ~STEP Meter
var length := 0.0
var seg := 0.0
var grid_h := PackedFloat32Array()
var grid_d := PackedFloat32Array()
var grid_i := PackedInt32Array()  # nächster Punkt der Mittellinie, -1 = weit weg
var solids := {}                  # Vector2i (8-m-Zelle) -> Array[Vector3(x, z, radius)]
var posts: MultiMesh
var post_pos := PackedVector2Array()
var post_down := PackedByteArray()
var _noise := FastNoiseLite.new()
var _forest := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()

func build() -> void:
	_noise.seed = 7
	_noise.frequency = 0.0045
	_noise.fractal_octaves = 3
	_forest.seed = 21
	_forest.frequency = 0.011
	_rng.seed = 4711
	_build_line()
	_build_grid()
	_build_mesh()
	_build_scenery()

# --- Abfragen ---------------------------------------------------------------

func height(p: Vector2) -> float:
	var fx := clampf((p.x - X0) / CELL, 0.0, NX - 1.001)
	var fz := clampf((p.y - Z0) / CELL, 0.0, NZ - 1.001)
	var i := int(fx)
	var j := int(fz)
	fx -= i
	fz -= j
	var k := j * NX + i
	var b := grid_h[k + 1]
	var c := grid_h[k + NX]
	if fx + fz <= 1.0:
		var a := grid_h[k]
		return a + (b - a) * fx + (c - a) * fz
	var d := grid_h[k + NX + 1]
	return d + (c - d) * (1.0 - fx) + (b - d) * (1.0 - fz)

## Liefert Vector2(Strecke s in Metern, Abstand zur Mitte); s = -1 abseits.
func locate(p: Vector2) -> Vector2:
	var i := clampi(roundi((p.x - X0) / CELL), 0, NX - 1)
	var j := clampi(roundi((p.y - Z0) / CELL), 0, NZ - 1)
	var k := grid_i[j * NX + i]
	if k < 0:
		return Vector2(-1, 999)
	var n := pts.size()
	var best := 1e9
	var s := 0.0
	for o in range(-3, 4):
		var a := pts[posmod(k + o, n)]
		var ab := pts[posmod(k + o + 1, n)] - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var d := p.distance_to(a + ab * t)
		if d < best:
			best = d
			s = fposmod(k + o + t, n) * seg
	return Vector2(s, best)

func point_at(s: float) -> Vector2:
	var f := fposmod(s / seg, pts.size())
	var i := int(f)
	return pts[i % pts.size()].lerp(pts[(i + 1) % pts.size()], f - i)

func dir_at(s: float) -> Vector2:
	return (point_at(s + 2.0) - point_at(s - 2.0)).normalized()

func inside(p: Vector2) -> bool:
	return p.x > X0 + 20 and p.y > Z0 + 20 and p.x < X0 + NX * CELL - 24 and p.y < Z0 + NZ * CELL - 24

## Leitpfosten umfahren
func hit_posts(p: Vector2, r: float) -> bool:
	var hit := false
	var loc := locate(p)
	if loc.x < 0.0 or loc.y < 4.0:
		return false
	var c := int(loc.x / 30.0) * 2
	for o in range(-2, 4):
		var k := posmod(c + o, post_pos.size())
		if post_down[k] == 0 and post_pos[k].distance_to(p) < r:
			post_down[k] = 1
			hit = true
			var away := (post_pos[k] - p).normalized()
			var ax := Vector3(away.y, 0, -away.x).normalized()
			posts.set_instance_transform(k, Transform3D(Basis(ax, 1.45), _v3(post_pos[k])))
	return hit

func reset_posts() -> void:
	for k in post_pos.size():
		post_down[k] = 0
		posts.set_instance_transform(k, _post_xf(k))

# --- Aufbau -----------------------------------------------------------------

func _v3(p: Vector2, up := 0.0) -> Vector3:
	return Vector3(p.x, height(p) + up, p.y)

func _build_line() -> void:
	var raw := PackedVector2Array()
	var n := POINTS.size()
	for i in n:
		for k in 40:
			raw.append(POINTS[i].cubic_interpolate(POINTS[(i + 1) % n], POINTS[posmod(i - 1, n)], POINTS[(i + 2) % n], k / 40.0))
	raw.append(raw[0])
	length = 0.0
	for i in raw.size() - 1:
		length += raw[i].distance_to(raw[i + 1])
	var count := roundi(length / STEP)
	seg = length / count
	var acc := 0.0
	var nxt := 0.0
	for i in raw.size() - 1:
		var l := raw[i].distance_to(raw[i + 1])
		while nxt <= acc + l and pts.size() < count:
			pts.append(raw[i].lerp(raw[i + 1], (nxt - acc) / l))
			nxt += seg
		acc += l

func _hill(p: Vector2) -> float:
	return _noise.get_noise_2d(p.x, p.y) * 26.0

func _build_grid() -> void:
	var total := NX * NZ
	grid_h.resize(total)
	grid_d.resize(total)
	grid_d.fill(999.0)
	grid_i.resize(total)
	grid_i.fill(-1)
	var ws := PackedFloat32Array()
	ws.resize(total)
	var wh := PackedFloat32Array()
	wh.resize(total)
	var n := pts.size()
	# Höhenprofil der Straße glätten
	var rh := PackedFloat32Array()
	rh.resize(n)
	for i in n:
		var sum := 0.0
		for o in range(-6, 7):
			sum += _hill(pts[posmod(i + o * 4, n)])
		rh[i] = sum / 13.0
	var r := int(REACH / CELL)
	for k in n:
		var p := pts[k]
		var dir := (pts[(k + 1) % n] - p).normalized()
		var ci := roundi((p.x - X0) / CELL)
		var cj := roundi((p.y - Z0) / CELL)
		var h := rh[k]
		for j in range(cj - r, cj + r + 1):
			for i in range(ci - r, ci + r + 1):
				var dx := X0 + i * CELL - p.x
				var dz := Z0 + j * CELL - p.y
				var d2 := dx * dx + dz * dz
				var c := j * NX + i
				var w := 1.0 / ((d2 + 2.0) * (d2 + 2.0))
				ws[c] += w
				wh[c] += w * h
				var d := sqrt(d2)
				if d < absf(grid_d[c]):
					grid_d[c] = d if dir.x * dz - dir.y * dx >= 0.0 else -d
					grid_i[c] = k
	for j in NZ:
		for i in NX:
			var c := j * NX + i
			var p := Vector2(X0 + i * CELL, Z0 + j * CELL)
			var rough := _hill(p) + _noise.get_noise_2d(p.x * 6.0, p.y * 6.0) * 2.5
			var border: float = maxf(absf(p.x) - 390.0, absf(p.y) - 290.0)
			rough += maxf(border, 0.0) * 0.45
			if ws[c] > 0.0:
				# feiner Abstand zum Segment statt nur zum Punkt
				var a := pts[posmod(grid_i[c] - 1, n)]
				var b := pts[(grid_i[c] + 1) % n]
				var t := (b - a).normalized()
				if absf(grid_d[c]) < 12.0:
					grid_d[c] = t.x * (p.y - pts[grid_i[c]].y) - t.y * (p.x - pts[grid_i[c]].x)
				grid_h[c] = lerpf(wh[c] / ws[c], rough, smoothstep(7.5, REACH - 2.0, absf(grid_d[c])))
			else:
				grid_h[c] = rough

func _build_mesh() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	var meadow := Color("a3ab62").srgb_to_linear()
	var meadow2 := Color("bdb56e").srgb_to_linear()
	var wood := Color("6f8557").srgb_to_linear()
	var ch := 22
	for cj in range(0, NZ - 1, ch):
		for ci in range(0, NX - 1, ch):
			var v := PackedVector3Array()
			var nn := PackedVector3Array()
			var uv := PackedVector2Array()
			var col := PackedColorArray()
			var idx := PackedInt32Array()
			var ex := mini(ci + ch, NX - 1)
			var ez := mini(cj + ch, NZ - 1)
			var w := ex - ci + 1
			for j in range(cj, ez + 1):
				for i in range(ci, ex + 1):
					var c := j * NX + i
					var x := X0 + i * CELL
					var z := Z0 + j * CELL
					v.append(Vector3(x, grid_h[c], z))
					var hx := grid_h[j * NX + mini(i + 1, NX - 1)] - grid_h[j * NX + maxi(i - 1, 0)]
					var hz := grid_h[mini(j + 1, NZ - 1) * NX + i] - grid_h[maxi(j - 1, 0) * NX + i]
					nn.append(Vector3(-hx, 2.0 * CELL, -hz).normalized())
					uv.append(Vector2(grid_d[c], absf(grid_d[c])))
					var f := smoothstep(-0.15, 0.1, _forest.get_noise_2d(x, z))
					var m := meadow.lerp(meadow2, 0.5 + 0.5 * _noise.get_noise_2d(x * 9.0, z * 9.0))
					col.append(m.lerp(wood, f))
			for j in ez - cj:
				for i in ex - ci:
					var a := j * w + i
					idx.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_NORMAL] = nn
			arr[Mesh.ARRAY_TEX_UV] = uv
			arr[Mesh.ARRAY_COLOR] = col
			arr[Mesh.ARRAY_INDEX] = idx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			mesh.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)

func add_solid(p: Vector2, r: float) -> void:
	var c := Vector2i((p / 8.0).floor())
	if not solids.has(c):
		solids[c] = []
	solids[c].append(Vector3(p.x, p.y, r))

func _fir() -> ArrayMesh:
	var lp := LowPoly.new()
	lp.cyl(Vector3(0, -0.6, 0), Vector3(0, 2.0, 0), 0.32, 0.26, 5, Color("5b4334"))
	lp.cyl(Vector3(0, 1.4, 0), Vector3(0, 5.2, 0), 2.3, 0.5, 7, Color("4a7668"))
	lp.cyl(Vector3(0, 3.8, 0), Vector3(0, 7.6, 0), 1.75, 0.35, 7, Color("548272"))
	lp.cyl(Vector3(0, 6.2, 0), Vector3(0, 10.2, 0), 1.2, 0.0, 7, Color("608e7c"))
	return lp.done()

func _birch() -> ArrayMesh:
	var lp := LowPoly.new()
	lp.cyl(Vector3(0, -0.6, 0), Vector3(0, 4.0, 0), 0.22, 0.15, 5, Color("e6dfd0"))
	lp.cyl(Vector3(0, 2.6, 0), Vector3(0, 4.6, 0), 0.9, 1.9, 7, Color("cf9a58"))
	lp.cyl(Vector3(0, 4.6, 0), Vector3(0, 7.4, 0), 1.9, 0.5, 7, Color("ddb06a"))
	return lp.done()

func _rock() -> ArrayMesh:
	var lp := LowPoly.new()
	lp.cyl(Vector3(0, -0.5, 0), Vector3(0.1, 0.6, 0), 1.2, 0.95, 6, Color("8b8a85"))
	lp.cyl(Vector3(0.1, 0.6, 0), Vector3(0.2, 1.1, 0.1), 0.95, 0.35, 6, Color("a09e97"))
	return lp.done()

func _build_scenery() -> void:
	var kinds := [{}, {}, {}]  # je Chunk eine Liste Transforms
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/tree.gdshader")
	var step := 6.4
	var x := X0 + 6.0
	while x < X0 + (NX - 2) * CELL:
		var z := Z0 + 6.0
		while z < Z0 + (NZ - 2) * CELL:
			var p := Vector2(x + _rng.randf_range(-2.6, 2.6), z + _rng.randf_range(-2.6, 2.6))
			z += step
			var gi := roundi((p.y - Z0) / CELL) * NX + roundi((p.x - X0) / CELL)
			var d := absf(grid_d[gi])
			var f := _forest.get_noise_2d(p.x, p.y)
			var roll := _rng.randf()
			var size := _rng.randf_range(0.75, 1.25)
			var rot := _rng.randf() * TAU
			if d < 10.5:
				continue
			var kind := -1
			if f > -0.05 and roll < 0.62:
				kind = 0
			elif f > -0.22 and roll < 0.16:
				kind = 1
			elif roll > 0.985:
				kind = 2
			elif d < 24.0 and roll > 0.93:
				kind = 1
			if kind < 0:
				continue
			var key := Vector2i((p / 88.0).floor())
			if not kinds[kind].has(key):
				kinds[kind][key] = []
			var b := Basis(Vector3.UP, rot).scaled(Vector3(size, size * _rng.randf_range(0.9, 1.15), size))
			kinds[kind][key].append(Transform3D(b, _v3(p)))
			add_solid(p, [0.45, 0.3, 1.1][kind] * size)
		x += step
	var meshes := [_fir(), _birch(), _rock()]
	for k in 3:
		for key: Vector2i in kinds[k]:
			var list: Array = kinds[k][key]
			var o := Vector3(key.x * 88.0 + 44.0, 0, key.y * 88.0 + 44.0)
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = meshes[k]
			mm.instance_count = list.size()
			for i in list.size():
				var t: Transform3D = list[i]
				t.origin -= o
				mm.set_instance_transform(i, t)
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.position = o
			mi.material_override = mat
			add_child(mi)
	_build_props()

func _post_xf(k: int) -> Transform3D:
	var d := dir_at((k / 2) * 30.0)
	return Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.y)), _v3(post_pos[k]))

func _place(mesh: Mesh, p: Vector2, yaw: float, up := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = LowPoly.material()
	mi.position = _v3(p, up)
	mi.rotation.y = yaw
	add_child(mi)
	return mi

func _build_props() -> void:
	# Leitpfosten alle 30 m beidseitig
	var lp := LowPoly.new()
	lp.box(Vector3(0, 0.5, 0), Vector3(0.2, 1.2, 0.16), Color("f1ede2"))
	lp.box(Vector3(0, 0.86, 0), Vector3(0.22, 0.24, 0.18), Color("2b2b2d"))
	lp.box(Vector3(0, 0.86, 0.02), Vector3(0.1, 0.14, 0.2), Color("f2b13c"))
	posts = MultiMesh.new()
	posts.transform_format = MultiMesh.TRANSFORM_3D
	posts.mesh = lp.done()
	var cnt := int(length / 30.0)
	posts.instance_count = cnt * 2
	for i in cnt:
		var c := point_at(i * 30.0)
		var d := dir_at(i * 30.0)
		var r := Vector2(-d.y, d.x)
		post_pos.append(c + r * 6.4)
		post_pos.append(c - r * 6.4)
	post_down.resize(cnt * 2)
	reset_posts()
	var pm := MultiMeshInstance3D.new()
	pm.multimesh = posts
	pm.material_override = LowPoly.material()
	add_child(pm)

	# Kurventafeln außen an engen Kurven
	lp = LowPoly.new()
	lp.box(Vector3(-0.9, 0.6, 0), Vector3(0.12, 1.4, 0.12), Color("77736a"))
	lp.box(Vector3(0.9, 0.6, 0), Vector3(0.12, 1.4, 0.12), Color("77736a"))
	lp.box(Vector3(0, 1.5, 0), Vector3(2.6, 1.0, 0.12), Color("c5402e"))
	for q in 3:
		lp.box(Vector3(-0.85 + q * 0.85, 1.5, 0), Vector3(0.3, 0.9, 0.18), Color("f4efe4"))
	var sign_mesh := lp.done()
	var last := -100.0
	var s := 0.0
	while s < length:
		var a := dir_at(s - 9.0).angle_to(dir_at(s + 9.0))
		if absf(a) > 0.42 and s - last > 16.0:
			last = s
			var d := dir_at(s)
			var out := Vector2(-d.y, d.x) * -signf(a)
			var p := point_at(s) + out * 8.4
			_place(sign_mesh, p, atan2(out.x, out.y))
			add_solid(p, 0.9)
		s += 4.0

	# Holzpolter am Rand
	lp = LowPoly.new()
	for row in 3:
		for q in 5 - row:
			var y := 0.4 + row * 0.62
			var xx := (q - (4 - row) * 0.5) * 0.74
			lp.cyl(Vector3(xx, y, -2.6), Vector3(xx, y, 2.6), 0.36, 0.36, 7, Color("6f4f3a"), Color("d9b07a"))
	var pile := lp.done()
	for k: int in [90, 420, 760, 1180, 1540, 1900, 2230]:
		var d := dir_at(k)
		var r := Vector2(-d.y, d.x) * (1.0 if k % 40 == 0 else -1.0)
		var p := point_at(k) + r * 9.6
		_place(pile, p, atan2(d.x, d.y))
		for o: float in [-1.8, 0.0, 1.8]:
			add_solid(p + d * o, 1.6)

	# Schwarzwaldhöfe
	lp = LowPoly.new()
	lp.box(Vector3(0, 1.0, 0), Vector3(9, 4.0, 13), Color("eadfc8"))
	lp.box(Vector3(0, 4.0, 0), Vector3(9.2, 2.4, 13.2), Color("6b4530"))
	lp.box(Vector3(0, 7.6, 0), Vector3(12.5, 6.0, 17), Color("7a4a3a"), Vector2(0.02, 0.62))
	for q in 4:
		for side: float in [-1.0, 1.0]:
			lp.box(Vector3(4.6 * side, 4.0, -4.6 + q * 3.0), Vector3(0.16, 1.1, 1.1), Color("ffd98a"))
	var house := lp.done()
	for k: int in [40, 700, 1330, 2060]:
		var d := dir_at(k)
		var p := point_at(k) - Vector2(-d.y, d.x) * 27.0
		if absf(locate(p).y) < 18.0:
			continue
		_place(house, p, atan2(d.x, d.y))
		for o: float in [-4.5, 0.0, 4.5]:
			add_solid(p + d * o, 5.0)

	# Start-/Zielbogen aus Stämmen
	lp = LowPoly.new()
	for side: float in [-1.0, 1.0]:
		lp.cyl(Vector3(7.2 * side, -1, 0), Vector3(7.2 * side, 6.6, 0), 0.4, 0.34, 7, Color("7d5a41"), Color("d9b07a"))
	lp.cyl(Vector3(-8.2, 6.3, 0), Vector3(8.2, 6.3, 0), 0.34, 0.34, 7, Color("7d5a41"), Color("d9b07a"))
	lp.box(Vector3(0, 5.1, 0), Vector3(11, 1.5, 0.14), Color("f4efe4"))
	for q in 11:
		lp.box(Vector3(-5.0 + q, 4.5 if q % 2 else 4.85, 0), Vector3(0.96, 0.33, 0.2), Color("26302f"))
	var d0 := dir_at(0.0)
	_place(lp.done(), point_at(0.0), atan2(d0.x, d0.y))
	var lab := Label3D.new()
	lab.text = "START · ZIEL"
	lab.font = load("res://fonts/bold.woff2")
	lab.font_size = 128
	lab.pixel_size = 0.0068
	lab.modulate = Color("c5402e")
	lab.outline_size = 0
	lab.position = _v3(point_at(0.0), 5.4) - Vector3(d0.x, 0, d0.y) * 0.12
	lab.rotation.y = atan2(-d0.x, -d0.y)
	add_child(lab)
	for side: float in [-7.2, 7.2]:
		add_solid(point_at(0.0) + Vector2(-d0.y, d0.x) * side, 0.45)
