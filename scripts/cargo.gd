class_name Cargo
extends Node3D
## Herausgeschleuderte Ladung: fliegt, springt, bleibt kurz liegen. Reine Optik,
## die Teile behindern niemanden. Je Sorte ein einziger Zeichenaufruf, sonst ruckelt
## der Browser nach jedem Aufprall.

const MAX := 110
var track: Track
var items: Array = []   # [Lage, Tempo, Drehachse, Drehtempo, Alter, flüssig, Radius, Sorte, Größe]
var _heaps: Array[MultiMesh] = []
var _clouds: Array[CPUParticles3D] = []   # zwei, weil beim Rammen beide Tanks platzen
var _mat := LowPoly.material()

func _mesh(kind: int) -> ArrayMesh:
	var lp := LowPoly.new()
	match kind:
		0:   # Stamm
			lp.cyl(Vector3(0, 0, -2.6), Vector3(0, 0, 2.6), 0.23, 0.2, 7, Color("7d5640"), Color("e2b87f"))
		1:   # Milch
			lp.cyl(Vector3(0, -0.3, 0), Vector3(0, 0.05, 0), 0.25, 0.42, 7, Color("f8f6ef"))
			lp.cyl(Vector3(0, 0.05, 0), Vector3(0, 0.35, 0), 0.42, 0.12, 7, Color("fffdf6"))
		2:   # Schotterbrocken
			lp.box(Vector3.ZERO, Vector3(0.5, 0.4, 0.45), Color("8e867d"), Vector2(0.6, 0.7))
			lp.box(Vector3(0.6, 0.1, 0.3), Vector3(0.3, 0.28, 0.32), Color("a89f94"), Vector2(0.7, 0.6))
			lp.box(Vector3(-0.4, 0.0, -0.5), Vector3(0.34, 0.3, 0.3), Color("9b938a"), Vector2(0.6, 0.6))
		4:   # abgesprengtes Tankblech
			lp.box(Vector3.ZERO, Vector3(0.95, 0.07, 0.7), Color("c9ced0"), Vector2(0.7, 0.8))
			lp.box(Vector3(0.1, 0.05, 0.1), Vector3(0.6, 0.05, 0.4), Color("8f979a"), Vector2(0.6, 0.5))
		3:   # Fisch
			lp.cyl(Vector3(0, 0, -0.75), Vector3(0, 0, -0.2), 0.08, 0.3, 6, Color("6fa3bf"))
			lp.cyl(Vector3(0, 0, -0.2), Vector3(0, 0, 0.6), 0.3, 0.07, 6, Color("8fc0d4"))
			lp.box(Vector3(0, 0, 0.8), Vector3(0.07, 0.62, 0.4), Color("4f86a5"), Vector2(1, 0.6))
			for s: float in [-1.0, 1.0]:
				lp.box(Vector3(0.2 * s, 0.09, -0.45), Vector3(0.08, 0.1, 0.1), Color("1c2426"))
	return lp.done()

func _ready() -> void:
	for kind in 5:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _mesh(kind)
		mm.instance_count = MAX
		mm.visible_instance_count = 0
		mm.custom_aabb = AABB(Vector3(-500, -100, -500), Vector3(1000, 300, 1000))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = _mat
		add_child(mi)
		_heaps.append(mm)
	for i in 2:
		_build_cloud()

func throw_out(kind: int, xf: Transform3D, vel: Vector3) -> void:
	if items.size() >= MAX:
		items.pop_front()
	var ax := Vector3(randf_range(-0.4, 0.4), randf_range(-1, 1), randf_range(-1, 1)).normalized()
	items.append([xf, vel, ax, randf_range(2.0, 6.0), 0.0, kind == 1, 0.22 if kind != 1 else 0.1, kind, 1.0])

## Tankkammer platzt: Milchfontäne, Blechteile und eine kurze weiße Wolke
func burst(at: Vector3, vel: Vector3, turn: Basis) -> void:
	for i in 16:
		var a := TAU * i / 16.0 + randf() * 0.3
		var w := randf_range(1.5, 6.5)
		throw_out(1, Transform3D(turn.scaled(Vector3.ONE * randf_range(0.6, 1.3)), at), vel + Vector3(cos(a) * w, randf_range(3.5, 10.0), sin(a) * w))
	for i in 5:
		throw_out(4, Transform3D(turn.rotated(Vector3.UP, randf() * TAU), at), vel + Vector3(randf_range(-6, 6), randf_range(5.0, 11.0), randf_range(-6, 6)))
	_puff(at)

func _puff(at: Vector3) -> void:
	_clouds.reverse()
	_clouds[0].position = at
	_clouds[0].restart()

func _build_cloud() -> void:
	var p := CPUParticles3D.new()
	_clouds.append(p)
	p.emitting = false
	p.local_coords = false
	var sm := SphereMesh.new()
	sm.radial_segments = 6
	sm.rings = 3
	sm.radius = 0.6
	sm.height = 1.1
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	sm.material = m
	p.mesh = sm
	p.amount = 26
	p.lifetime = 0.8
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 100.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 9.0
	p.damping_min = 6.0
	p.damping_max = 9.0
	p.gravity = Vector3(0, -2, 0)
	p.scale_amount_min = 0.7
	p.scale_amount_max = 2.0
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(1, 1, 0.97, 0.9), Color(1, 1, 1, 0)])
	p.color_ramp = g
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)

## Alle Sorten und die Wolke einmal unter der Straße zeichnen (siehe Truck.warm)
func warm_up(at: Vector3) -> void:
	for kind in 5:
		throw_out(kind, Transform3D(Basis(), at), Vector3.ZERO)
		items[-1][4] = 13.5
	_puff(at)
	_show()

func clear() -> void:
	items.clear()
	_show()

func _show() -> void:
	var n := [0, 0, 0, 0, 0]
	for it: Array in items:
		var xf: Transform3D = it[0]
		_heaps[it[7]].set_instance_transform(n[it[7]], xf if it[8] == 1.0 else Transform3D(xf.basis.scaled(Vector3.ONE * it[8]), xf.origin))
		n[it[7]] += 1
	for k in 5:
		if _heaps[k].visible_instance_count != n[k]:
			_heaps[k].visible_instance_count = n[k]

func _process(dt: float) -> void:
	if track == null or items.is_empty():
		return
	dt = minf(dt, 0.05)
	var moved := false
	for k in range(items.size() - 1, -1, -1):
		var it: Array = items[k]
		it[4] += dt
		if it[4] > 14.0:
			items.remove_at(k)
			moved = true
			continue
		if it[4] > 13.0:
			it[8] = maxf(14.0 - it[4], 0.01)
			moved = true
		if it[1] == Vector3.ZERO:
			continue
		moved = true
		it[1].y -= 13.0 * dt
		var n: Transform3D = it[0]
		n.origin += it[1] * dt
		n.basis = n.basis.rotated(it[2], it[3] * dt)
		var g: float = track.height(Vector2(n.origin.x, n.origin.z)) + it[6]
		if n.origin.y < g:
			n.origin.y = g
			if it[5]:   # Flüssiges platscht zur Pfütze
				n.basis = Basis(Vector3.UP, randf() * TAU).scaled(Vector3(2.6, 0.18, 2.2))
				it[1] = Vector3.ZERO
			elif it[1].length() < 2.5:
				it[1] = Vector3.ZERO
			else:
				it[1] = Vector3(it[1].x * 0.62, absf(it[1].y) * 0.45, it[1].z * 0.62)
				it[3] *= 0.6
		it[0] = n
	if moved:
		_show()
