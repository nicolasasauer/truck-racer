class_name LowPoly
extends RefCounted
## Baut einfarbige, flach schattierte Meshes aus Grundkörpern.

var st := SurfaceTool.new()

func _init() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

func tri(a: Vector3, b: Vector3, c: Vector3, center: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-10:
		return
	if n.dot((a + b + c) / 3.0 - center) < 0.0:
		var t := b
		b = c
		c = t
		n = -n
	n = n.normalized()
	for v: Vector3 in [a, b, c]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(v)

func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, center: Vector3, col: Color) -> void:
	tri(a, b, c, center, col)
	tri(a, c, d, center, col)

## Quader mit Mittelpunkt c und Größe s. top skaliert die Oberseite (x, z).
func box(c: Vector3, s: Vector3, col: Color, top := Vector2.ONE, shift := 0.0) -> void:
	var h := s * 0.5
	var p: Array[Vector3] = []
	for y: float in [-1.0, 1.0]:
		var k := top if y > 0.0 else Vector2.ONE
		var dz := shift if y > 0.0 else 0.0
		for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			p.append(c + Vector3(q.x * h.x * k.x, y * h.y, q.y * h.z * k.y + dz))
	quad(p[0], p[1], p[2], p[3], c, col)
	quad(p[4], p[5], p[6], p[7], c, col)
	for i in 4:
		var j := (i + 1) % 4
		quad(p[i], p[j], p[4 + j], p[4 + i], c, col)

## Zylinder/Kegel von a nach b.
func cyl(a: Vector3, b: Vector3, ra: float, rb: float, n: int, col: Color, cap := Color(0, 0, 0, 0)) -> void:
	var ax := (b - a).normalized()
	var u := ax.cross(Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT).normalized()
	var w := ax.cross(u)
	var m := (a + b) * 0.5
	if cap.a == 0.0:
		cap = col
	for i in n:
		var t0 := TAU * i / n
		var t1 := TAU * (i + 1) / n
		var d0 := u * cos(t0) + w * sin(t0)
		var d1 := u * cos(t1) + w * sin(t1)
		quad(a + d0 * ra, a + d1 * ra, b + d1 * rb, b + d0 * rb, m, col)
		tri(a, a + d0 * ra, a + d1 * ra, m, cap)
		tri(b, b + d0 * rb, b + d1 * rb, m, cap)

func done() -> ArrayMesh:
	return st.commit()

static func material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.9
	m.metallic_specular = 0.2
	return m
