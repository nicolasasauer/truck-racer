class_name Truck
extends Node3D
## Sichtbarer LKW. Fährt entweder über TruckSim (eigener) oder zeigt
## empfangene Zustände (Mitspieler).

const CREAM := Color("f0e6d2")
const STEEL := Color("4a4d50")
const DARK := Color("35383b")
const GLASS := Color("27414d")
const LIGHT := Color("fff0b8")
const CHROME := Color("d5d8d8")

var kind := 0
var load_max := 14
var load_left := 14:   # weniger Ladung macht den Auflieger leichter
	set(v):
		load_left = v
		sim.set_cargo(float(v) / load_max)
var cargo: Cargo       # Ablage für herausfliegende Teile
var _logs_n: Array[ArrayMesh] = []
var _tanks: Array[Dictionary] = []   # Tankkammern: {z, full, wreck, ok}
var rammed := 0.0                     # s seit dem Rammen: Was der Mitspieler jetzt meldet, fällt hinten herunter
var _shaken := 0.0                    # Pause, damit ein Unfall nur einmal zählt
var quiet := false     # im Menü kein Motorlärm
var sim := TruckSim.new()
var track: Track
var remote := false
## Der Browser baut Shader erst beim ersten Zeichnen und steht so lange still. Deshalb wird der
## LKW im Countdown ein paar Bilder lang kaum sichtbar durchscheinend gezeichnet.
var warm := 0
static var _glass: StandardMaterial3D   # hält diesen Shader danach fest
var ghost := false       # immer durchscheinend (eigene frühere Fahrt)
var tractor := Node3D.new()
var trailer := Node3D.new()
var _body1 := Node3D.new()
var _body2 := Node3D.new()
var _wheels: Array = []          # je Fahrzeugteil [MultiMesh, Räder]
static var _wheel_mesh: ArrayMesh
var _load_m: MeshInstance3D      # die Ladung als ein Netz
var _load_dirty := false
var _mat: StandardMaterial3D
var _lamp: StandardMaterial3D
var _dust: Array[CPUParticles3D] = []
var _splash: CPUParticles3D
var _roll := 0.0
var _roll_v := 0.0
var _pitch := 0.0
var _pitch_v := 0.0
var _spin := 0.0
var _engine := AudioStreamPlayer.new()
var _gravel := AudioStreamPlayer.new()
var _air := AudioStreamPlayer.new()
var _crash := AudioStreamPlayer.new()
var _was_brk := false
var throttle_vis := 0.0
var gear := 1
var _buf: Array[PackedFloat32Array] = []   # [Zeit, x, z, a1, a2, Tempo, Lenkung]
var _clock := 0.0      # Versatz zur Uhr des Mitspielers
var _jitter := 0.0
var _delay := 0.12
var solid := false      # Mitspieler ist gerade ein festes Hindernis
var jumped := false     # hat sich eben zurückgesetzt
var _err := Vector2.ZERO
var _err_a := Vector2.ZERO
var _shown := Vector2.ZERO
var _last_t := 0.0

## Modell tauschen (auch mehrfach, z. B. in der Auswahl im Menü)
func set_model(k: int, paint: Color) -> void:
	kind = clampi(k, 0, Catalog.TRUCKS.size() - 1)
	sim.configure(Catalog.TRUCKS[kind])
	load_max = Catalog.TRUCKS[kind].units
	_logs_n.clear()
	_tanks.clear()
	for n in [tractor, trailer]:
		if n.get_parent():
			n.queue_free()
	tractor = Node3D.new()
	trailer = Node3D.new()
	_body1 = Node3D.new()
	_body2 = Node3D.new()
	_wheels.clear()
	_dust.clear()
	_build(paint)
	refill()
	sim.p2 = sim.trailer_pos()

func set_track(t: Track) -> void:
	track = t
	sim.track = t
	for d in _dust:
		_dust_color(d)

func refresh_dust() -> void:
	for d in _dust:
		_dust_color(d)

func _dust_color(d: CPUParticles3D) -> void:
	if track:
		(d.mesh as SphereMesh).material.albedo_color = track.dust

func setup(t: Track, k: int, paint: Color, is_remote := false) -> void:
	remote = is_remote
	set_model(k, paint)
	set_track(t)
	if not remote:
		for d: Array in [[_engine, "engine"], [_gravel, "gravel"]]:
			var w: AudioStreamWAV = load("res://audio/%s.wav" % d[1])
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_end = 44100
			d[0].stream = w
			d[0].volume_db = -60.0
			add_child(d[0])
			d[0].play()
		_air.stream = load("res://audio/air.wav")
		_air.volume_db = -16.0
		_crash.stream = load("res://audio/hit.wav")
		add_child(_air)
		add_child(_crash)

func _mesh(parent: Node3D, m: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	parent.add_child(mi)
	return mi

## Alle Räder eines Fahrzeugteils in einem Zug zeichnen: Im Browser kostet jeder Zeichenaufruf,
## die Schatten zählen noch einmal extra.
func _wheels_on(parent: Node3D, list: Array, mat: Material) -> void:
	if _wheel_mesh == null:
		var lp := LowPoly.new()
		lp.cyl(Vector3(-0.25, 0, 0), Vector3(0.25, 0, 0), 0.54, 0.54, 12, Color("26282a"))
		lp.cyl(Vector3(-0.28, 0, 0), Vector3(0.28, 0, 0), 0.3, 0.3, 6, Color("d8d2c4"))
		_wheel_mesh = lp.done()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _wheel_mesh
	mm.instance_count = list.size()
	mm.custom_aabb = AABB(Vector3(-2, -0.5, -8), Vector3(4, 2.5, 16))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	parent.add_child(mi)
	_wheels.append([mm, list])

func _turn_wheels() -> void:
	var roll := Basis(Vector3.RIGHT, _spin)
	var lead := Basis(Vector3.UP, -sim.steer) * roll
	for w: Array in _wheels:
		var i := 0
		for d: Array in w[1]:   # [Ort, Breite, gelenkt]
			w[0].set_instance_transform(i, Transform3D((lead if d[2] else roll) * Basis.from_scale(Vector3(d[1] * 2.0, 1, 1)), d[0]))
			i += 1

## Was noch geladen ist, als ein einziges Netz
func _pack() -> void:
	_load_dirty = false
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for i in mini(load_left, _logs_n.size()):
		st.append_from(_logs_n[i], 0, Transform3D.IDENTITY)
		any = true
	for t in _tanks:
		st.append_from(t.full if t.ok else t.wreck, 0, Transform3D.IDENTITY)
		any = true
	_load_m.visible = any
	if any:
		_load_m.mesh = st.commit()

func _build(paint: Color) -> void:
	add_child(tractor)
	add_child(trailer)
	tractor.add_child(_body1)
	trailer.add_child(_body2)
	var mat := LowPoly.material()
	_mat = mat
	var lp := LowPoly.new()
	match kind:
		1: _cab_long(lp, paint)
		2: _cab_short(lp, paint)
		3: _cab_aero(lp, paint)
		_: _cab_classic(lp, paint)
	_mesh(_body1, lp.done(), mat)
	var at := []
	for s: float in [-1.0, 1.0]:
		at.append([Vector3(1.05 * s, 0.54, -sim.front), 0.36, true])
		at.append([Vector3(0.98 * s, 0.54, sim.rear), 0.58, false])
		if kind == 1:
			at.append([Vector3(0.98 * s, 0.54, sim.rear - 1.2), 0.58, false])
	_wheels_on(tractor, at, mat)
	lp = LowPoly.new()
	match kind:
		1: _tank(lp, paint)
		2: _tipper(lp, paint)
		3: _reefer(lp, paint)
		_: _logs(lp, paint)
	var back := sim.axle + 1.8
	lp.box(Vector3(0, 0.95, back - 0.05), Vector3(2.3, 0.3, 0.12), DARK)
	_mesh(_body2, lp.done(), mat)
	_load_m = _mesh(_body2, null, mat)
	_load_dirty = true
	at = []
	for z: float in [sim.axle - 0.62, sim.axle + 0.63]:
		for s: float in [-1.0, 1.0]:
			at.append([Vector3(0.98 * s, 0.54, z), 0.5, false])
	_wheels_on(trailer, at, mat)
	lp = LowPoly.new()
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(0.9 * s, 0.95, back + 0.02), Vector3(0.4, 0.2, 0.08), Color.WHITE)
	_lamp = StandardMaterial3D.new()
	_lamp.albedo_color = Color("8c1f1a")
	_lamp.emission = Color("ff3b26")
	_lamp.emission_enabled = true
	_mesh(_body2, lp.done(), _lamp).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_build_dust()
	_build_splash()

## Rahmen, Kupplungsplatte, Kotflügel, Tanks: bei allen gleich
func _chassis(lp: LowPoly, nose: float) -> void:
	var tail := sim.rear + 0.8
	lp.box(Vector3(0, 0.82, (tail - nose) / 2), Vector3(1.0, 0.32, tail + nose - 0.2), STEEL)
	lp.box(Vector3(0, 1.06, sim.hitch), Vector3(1.1, 0.16, 1.1), DARK)
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(1.0 * s, 1.24, sim.rear - (0.6 if kind == 1 else 0.0)), Vector3(0.66, 0.08, 2.6 if kind == 1 else 1.4), STEEL)

func _mirrors(lp: LowPoly, z: float, y: float) -> void:
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(1.38 * s, y, z), Vector3(0.22, 0.7, 0.14), DARK)

func _cab_classic(lp: LowPoly, paint: Color) -> void:
	_chassis(lp, 2.6)
	lp.box(Vector3(0, 0.78, -2.72), Vector3(2.4, 0.62, 0.5), DARK)
	lp.box(Vector3(0, 1.5, -1.65), Vector3(2.4, 1.1, 2.2), paint)
	lp.box(Vector3(0, 1.62, -1.65), Vector3(2.44, 0.24, 2.24), CREAM)
	lp.box(Vector3(0, 2.6, -1.6), Vector3(2.36, 1.12, 2.1), GLASS, Vector2(0.92, 0.88), 0.08)
	lp.box(Vector3(0, 2.6, -0.78), Vector3(2.38, 1.14, 0.62), paint, Vector2(0.92, 0.96))
	lp.box(Vector3(0, 3.24, -1.45), Vector3(2.22, 0.2, 1.95), paint, Vector2(0.94, 0.9))
	lp.box(Vector3(0, 3.42, -2.1), Vector3(1.9, 0.14, 0.14), STEEL)
	for i in 4:
		lp.box(Vector3(-0.72 + i * 0.48, 3.52, -2.14), Vector3(0.28, 0.24, 0.16), Color("ffe9a8"))
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(0.88 * s, 1.08, -2.8), Vector3(0.44, 0.28, 0.4), LIGHT)
		lp.box(Vector3(1.0 * s, 0.8, 0.45), Vector3(0.6, 0.6, 1.3), Color("9aa0a2"))
	_mirrors(lp, -2.45, 2.5)
	lp.cyl(Vector3(0.95, 1.0, -0.35), Vector3(0.95, 3.75, -0.35), 0.1, 0.1, 6, CHROME)

func _cab_long(lp: LowPoly, paint: Color) -> void:
	_chassis(lp, 3.4)
	lp.box(Vector3(0, 0.72, -3.5), Vector3(2.5, 0.5, 0.34), CHROME)
	lp.box(Vector3(0, 1.55, -2.35), Vector3(1.55, 1.15, 2.1), paint, Vector2(0.9, 0.96), 0.03)
	lp.box(Vector3(0, 1.45, -3.42), Vector3(1.2, 0.95, 0.1), CHROME)
	for i in 5:
		lp.box(Vector3(-0.44 + i * 0.22, 1.45, -3.49), Vector3(0.08, 0.8, 0.06), DARK)
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(1.02 * s, 1.2, -2.35), Vector3(0.52, 0.26, 1.7), paint.darkened(0.12), Vector2(0.8, 0.7))
		lp.box(Vector3(1.02 * s, 1.25, -3.2), Vector3(0.36, 0.32, 0.2), LIGHT)
		lp.cyl(Vector3(1.0 * s, 0.75, -0.95), Vector3(1.0 * s, 0.75, 0.55), 0.36, 0.36, 8, CHROME)
		lp.cyl(Vector3(1.12 * s, 1.0, 0.62), Vector3(1.12 * s, 4.1, 0.62), 0.12, 0.12, 7, CHROME, DARK)
	lp.box(Vector3(0, 1.6, -0.35), Vector3(2.3, 1.3, 1.9), paint)
	lp.box(Vector3(0, 2.68, -0.5), Vector3(2.24, 0.9, 1.5), GLASS, Vector2(0.92, 0.72), 0.14)
	lp.box(Vector3(0, 2.72, 0.2), Vector3(2.26, 1.0, 0.8), paint, Vector2(0.94, 0.95))
	lp.box(Vector3(0, 3.24, -0.1), Vector3(2.12, 0.18, 1.3), paint)
	lp.box(Vector3(0, 1.5, -0.35), Vector3(2.34, 0.18, 1.94), CREAM)
	for i in 5:
		lp.box(Vector3(-0.8 + i * 0.4, 3.4, -0.6), Vector3(0.18, 0.14, 0.18), Color("ffb347"))
	_mirrors(lp, -1.05, 2.5)

func _cab_short(lp: LowPoly, paint: Color) -> void:
	_chassis(lp, 2.4)
	lp.box(Vector3(0, 0.8, -2.5), Vector3(2.44, 0.7, 0.5), DARK)
	for i in 3:
		lp.box(Vector3(-0.8 + i * 0.8, 0.8, -2.77), Vector3(0.4, 0.5, 0.06), Color("e8b23a"))
	lp.box(Vector3(0, 1.62, -1.6), Vector3(2.4, 1.3, 1.8), paint)
	lp.box(Vector3(0, 2.68, -1.55), Vector3(2.34, 0.86, 1.7), GLASS, Vector2(0.94, 0.9), 0.05)
	lp.box(Vector3(0, 2.68, -0.9), Vector3(2.36, 0.88, 0.45), paint, Vector2(0.94, 1.0))
	lp.box(Vector3(0, 3.2, -1.5), Vector3(2.3, 0.2, 1.8), paint)
	lp.box(Vector3(0, 3.28, -2.3), Vector3(2.3, 0.1, 0.5), DARK)
	for s: float in [-1.0, 1.0]:
		lp.cyl(Vector3(0.75 * s, 3.3, -1.3), Vector3(0.75 * s, 3.6, -1.3), 0.16, 0.12, 7, Color("ff9d2e"))
		lp.box(Vector3(0.85 * s, 1.3, -2.52), Vector3(0.4, 0.4, 0.1), LIGHT)
		lp.box(Vector3(1.0 * s, 0.8, 0.2), Vector3(0.55, 0.6, 1.0), DARK)
	_mirrors(lp, -2.2, 2.4)
	lp.cyl(Vector3(-0.95, 1.0, -0.45), Vector3(-0.95, 3.5, -0.45), 0.11, 0.11, 6, DARK)

func _cab_aero(lp: LowPoly, paint: Color) -> void:
	_chassis(lp, 2.6)
	lp.box(Vector3(0, 0.85, -1.75), Vector3(2.44, 0.75, 2.4), paint.darkened(0.25))
	lp.box(Vector3(0, 1.75, -1.72), Vector3(2.44, 1.1, 2.4), paint, Vector2(0.98, 0.94), 0.06)
	lp.box(Vector3(0, 2.75, -1.62), Vector3(2.38, 0.95, 2.26), GLASS, Vector2(0.94, 0.78), 0.24)
	lp.box(Vector3(0, 2.75, -0.8), Vector3(2.4, 0.97, 0.66), paint, Vector2(0.94, 1.0))
	lp.box(Vector3(0, 3.68, -1.1), Vector3(2.24, 0.92, 1.5), paint, Vector2(0.92, 0.45), 0.36)
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(0.8 * s, 1.3, -2.93), Vector3(0.62, 0.14, 0.1), Color("dff4ff"))
		lp.box(Vector3(1.14 * s, 0.85, 0.7), Vector3(0.12, 0.8, 2.2), paint.darkened(0.25))
		lp.box(Vector3(1.12 * s, 2.3, -0.3), Vector3(0.08, 2.3, 0.6), paint)
	lp.box(Vector3(0, 0.75, -2.95), Vector3(1.5, 0.3, 0.08), DARK)
	_mirrors(lp, -2.5, 2.6)

func _frame(lp: LowPoly, paint: Color) -> void:
	var l := sim.pin + sim.axle + 2.5
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(0.45 * s, 1.24, sim.axle + 1.75 - l / 2), Vector3(0.18, 0.26, l), paint.darkened(0.25))

func _logs(lp: LowPoly, paint: Color) -> void:
	_frame(lp, paint)
	for z: float in [-4.2, -1.3, 1.2, 3.4]:
		lp.box(Vector3(0, 1.42, z), Vector3(2.4, 0.16, 0.2), STEEL)
		for s: float in [-1.0, 1.0]:
			lp.box(Vector3(1.18 * s, 2.35, z), Vector3(0.1, 1.9, 0.16), CREAM)
	lp.box(Vector3(0, 2.2, -4.72), Vector3(2.4, 2.0, 0.12), STEEL)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for row in 3:
		for q in (5 if row % 2 == 0 else 4):
			var x := (q - (2.0 if row % 2 == 0 else 1.5)) * 0.45
			var y := 1.74 + row * 0.42
			var e := rng.randf_range(-0.3, 0.35)
			var one := LowPoly.new()
			one.cyl(Vector3(x, y, -4.55), Vector3(x, y, 4.1 + e), 0.225, 0.2, 7,
				Color("8a5f42").lerp(Color("6c4a37"), rng.randf()), Color("e2b87f"))
			_logs_n.append(one.done())

## Tank aus einzelnen Kammern. Bei einem Aufprall platzt die nächstgelegene,
## übrig bleibt eine aufgerissene Wanne.
func _tank(lp: LowPoly, paint: Color) -> void:
	_frame(lp, paint)
	var n: int = Catalog.TRUCKS[kind].units
	var a := -sim.pin - 0.75
	var b := sim.axle + 1.75
	var l := (b - a) / n
	var metal := Color("c9ced0")
	var inside := Color("7d8588")
	lp.box(Vector3(0, 1.44, (a + b) / 2), Vector3(1.5, 0.16, b - a), DARK)
	for q in n:
		var z0 := a + q * l
		var z1 := z0 + l
		var m := (z0 + z1) / 2
		var full := LowPoly.new()
		var r0 := 0.86 if q == 0 else 1.16
		var r1 := 0.86 if q == n - 1 else 1.16
		full.cyl(Vector3(0, 2.6, z0 + 0.03), Vector3(0, 2.6, z1 - 0.03), r0, r1, 12, metal if q % 2 == 0 else metal.darkened(0.07), metal.darkened(0.25))
		full.cyl(Vector3(0, 2.6, m - 0.07), Vector3(0, 2.6, m + 0.07), 1.19, 1.19, 12, paint)
		full.cyl(Vector3(0, 3.7, m), Vector3(0, 3.92, m), 0.24, 0.24, 8, STEEL)
		var wreck := LowPoly.new()
		# untere Schale mit gezackter Risskante
		for k in 7:
			var t0 := PI * (0.98 + k * 0.149)
			var t1 := t0 + PI * 0.149
			var up := 0.18 if k in [0, 6] else 0.0
			var p0 := Vector3(cos(t0) * 1.14, 2.6 + sin(t0) * 1.14 + up * (q % 3) * 0.6, 0)
			var p1 := Vector3(cos(t1) * 1.14, 2.6 + sin(t1) * 1.14 + up * ((q + 1) % 3) * 0.6, 0)
			var zz := Vector3(0, 0, z0 + 0.05)
			var ze := Vector3(0, 0, z1 - 0.05)
			wreck.quad(p0 + zz, p1 + zz, p1 + ze, p0 + ze, Vector3(0, 2.6, m), metal.darkened(0.15))
			wreck.quad(p0 * Vector3(0.97, 1, 1) + zz + Vector3(0, 0.03, 0), p1 * Vector3(0.97, 1, 1) + zz + Vector3(0, 0.03, 0), p1 * Vector3(0.97, 1, 1) + ze + Vector3(0, 0.03, 0), p0 * Vector3(0.97, 1, 1) + ze + Vector3(0, 0.03, 0), Vector3(0, -9, m), inside)
		wreck.box(Vector3(0, 1.62, m), Vector3(1.0, 0.06, l - 0.2), Color("f8f6ef"))   # Rest Milch
		_tanks.append({z = m, full = full.done(), wreck = wreck.done(), ok = true})

func _tipper(lp: LowPoly, paint: Color) -> void:
	_frame(lp, paint)
	var a := -sim.pin - 0.65
	var b := sim.axle + 1.7
	var m := (a + b) / 2
	var l := b - a
	lp.box(Vector3(0, 1.5, m), Vector3(1.9, 0.2, l), paint.darkened(0.2))
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(1.1 * s, 2.2, m), Vector3(0.14, 1.4, l), paint)
		for q in 5:
			lp.box(Vector3(1.2 * s, 2.2, lerpf(a + 0.3, b - 0.3, q / 4.0)), Vector3(0.12, 1.4, 0.16), paint.darkened(0.25))
	lp.box(Vector3(0, 2.3, a + 0.07), Vector3(2.3, 1.6, 0.14), paint)
	lp.box(Vector3(0, 2.15, b - 0.07), Vector3(2.3, 1.3, 0.14), paint.darkened(0.1))
	lp.box(Vector3(0, 2.2, m), Vector3(2.06, 1.0, l - 0.3), Color("9b938a"))
	for q in 3:
		lp.cyl(Vector3(0.1 * (q - 1), 2.65, lerpf(a + 1.2, b - 1.2, q / 2.0)), Vector3(0, 3.35 - 0.12 * (q % 2), lerpf(a + 1.2, b - 1.2, q / 2.0)), 1.0, 0.12, 8, Color("ada59a"))

func _reefer(lp: LowPoly, paint: Color) -> void:
	_frame(lp, paint)
	var a := -sim.pin - 0.7
	var b := sim.axle + 1.75
	var m := (a + b) / 2
	var l := b - a
	lp.box(Vector3(0, 2.75, m), Vector3(2.44, 2.6, l), Color("eef0ee"))
	lp.box(Vector3(0, 1.75, m), Vector3(2.48, 0.3, l + 0.02), paint)
	# schräge Farbstreifen
	for s: float in [-1.0, 1.0]:
		for q in 2:
			var z := m + 0.6 + q * 1.0
			lp.quad(Vector3(1.235 * s, 1.9, z), Vector3(1.235 * s, 1.9, z + 0.6), Vector3(1.235 * s, 4.03, z - 0.7), Vector3(1.235 * s, 4.03, z - 1.3), Vector3(0, 3, m), paint if q == 0 else paint.lightened(0.35))
	lp.box(Vector3(0, 3.4, a - 0.16), Vector3(1.7, 1.0, 0.34), Color("b9c0c4"))
	lp.cyl(Vector3(0, 3.4, a - 0.36), Vector3(0, 3.4, a - 0.3), 0.36, 0.36, 8, DARK)
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(0.58 * s, 2.75, b + 0.02), Vector3(1.1, 2.4, 0.05), Color("dfe3e1"))
		lp.box(Vector3(0.12 * s, 2.75, b + 0.06), Vector3(0.05, 2.3, 0.05), STEEL)

## Wasser, das beim Durchfahren einer Pfütze zu beiden Seiten wegspritzt
func _build_splash() -> void:
	_splash = CPUParticles3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.16, 0.16, 0.34)
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color("dbe7ee")
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.material = dm
	_splash.mesh = bm
	_splash.emitting = false
	_splash.amount = 160
	_splash.lifetime = 0.6
	_splash.local_coords = false
	_splash.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_splash.emission_box_extents = Vector3(1.7, 0.05, 1.2)
	_splash.direction = Vector3(0, 1, 0.3)
	_splash.spread = 62.0
	_splash.gravity = Vector3(0, -11, 0)
	_splash.particle_flag_align_y = false
	_splash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_splash.position = Vector3(0, 0.15, -sim.front)
	tractor.add_child(_splash)

func _build_dust() -> void:
	for k in 2:
		var d := CPUParticles3D.new()
		var sm := SphereMesh.new()
		sm.radial_segments = 5
		sm.rings = 2
		sm.radius = 0.5
		sm.height = 0.9
		var dm := StandardMaterial3D.new()
		dm.albedo_color = Color("cba77b")
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.vertex_color_use_as_albedo = true
		sm.material = dm
		d.mesh = sm
		d.amount = 40
		d.lifetime = 1.3
		d.local_coords = false
		d.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		d.emission_box_extents = Vector3(1.45, 0.1, 0.3)
		d.direction = Vector3(0, 0.16, -1)
		d.spread = 14.0
		d.initial_velocity_min = 0.8
		d.initial_velocity_max = 2.4
		d.gravity = Vector3(0, 0.5, 0)
		var cv := Curve.new()
		cv.max_value = 3.0
		cv.add_point(Vector2(0, 0.4))
		cv.add_point(Vector2(1, 2.6))
		d.scale_amount_curve = cv
		var gr := Gradient.new()
		gr.colors = PackedColorArray([Color(1, 1, 1, 0.62), Color(1, 1, 1, 0)])
		d.color_ramp = gr
		d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		d.position = Vector3(0, 0.3, sim.rear + 0.3 if k == 0 else sim.axle + 1.0)
		(tractor if k == 0 else trailer).add_child(d)
		_dust.append(d)
		_dust_color(d)

func refill() -> void:
	load_left = load_max
	_shaken = 0.0
	for t in _tanks:
		t.ok = true
	_load_dirty = true

func load_percent() -> int:
	return roundi(100.0 * load_left / load_max)

## Aufprall: Je härter, desto mehr geht verloren. Driften allein kostet nichts.
const HIT_MIN := 3.5   # m/s quer zum Hindernis, darunter hält die Ladung

static func loss_for(strength: float, total: int) -> int:
	if strength < HIT_MIN:
		return 0
	return maxi(1, roundi(total * clampf((strength - 2.0) / 14.0, 0.0, 1.0) * 0.4))

const BUMP_MIN := 1.5  # m/s gegen einen anderen LKW: Entlangschrammen kostet nichts

static func loss_for_bump(strength: float, total: int) -> int:
	if strength < BUMP_MIN:
		return 0
	return maxi(1, roundi(total * clampf((strength - 1.0) / 9.0, 0.0, 1.0) * 0.35))

func settle(dt: float) -> void:
	_shaken -= dt

## Gerammt, von wem auch immer: Die Ladung rutscht hinten herunter. Gleich nach dem Stoß aufrufen,
## denn sim.hit ist beim nächsten Bild schon wieder gelöscht.
func feel_bump() -> void:
	var v := sim.bump
	sim.bump = 0.0
	if v >= BUMP_MIN and _shaken <= 0.0:
		_shaken = 2.0   # wer nicht loslässt, verliert sonst in Sekunden alles
		lose(loss_for_bump(v, load_max), 0, true)

## n Teile fliegen beim Aufprall aus dem Auflieger, mit dem Schwung von vorher.
func lose(n: int, holes := 0, back := false) -> void:
	n = mini(n, load_left)
	_load_dirty = true
	for i in n:
		load_left -= 1
		if kind == 1:
			_burst(holes)
			continue
		if cargo == null:
			continue
		var f := Vector2.from_angle(sim.a2)
		var side: float = [-1.0, 1.0].pick_random()
		var z := randf_range(-2.5, sim.axle + 0.6)
		if kind == 0:
			z = 0.0
		elif kind == 3:
			z = sim.axle + 2.0
		var out: Vector2 = Vector2(-f.y, f.x) * side * randf_range(0.5, 3.5) - f * (2.0 if kind == 3 else 0.0)
		if back:
			z = sim.axle + (-0.6 if kind == 0 else 1.9)
			out = Vector2(-f.y, f.x) * side * randf_range(0.0, 1.6) - f * randf_range(3.0, 6.0)
		var xf := trailer.transform
		xf.origin = xf * Vector3(side * randf_range(0.2, 1.0), randf_range(2.6, 3.3), z)
		cargo.throw_out(kind, xf, Vector3(sim.hit_v.x * 0.8 + out.x, randf_range(1.0, 3.0) if back else randf_range(3.0, 6.5), sim.hit_v.y * 0.8 + out.y))

## Geplatzte Tankkammern als Bits, höchstens 10
func _holes() -> int:
	var bits := 0
	for i in _tanks.size():
		if not _tanks[i].ok:
			bits |= 1 << i
	return bits

## Die heile Tankkammer, die dem Aufprall am nächsten liegt, platzt. Beim Mitspieler nur eine aus
## allowed (Bits), falls seine Version das mitschickt.
func _burst(allowed := 0) -> void:
	var best := {}
	for i in _tanks.size():
		var t := _tanks[i]
		if allowed and not allowed >> i & 1:
			continue
		if t.ok and (best.is_empty() or absf(t.z - sim.hit_z) < absf(best.z - sim.hit_z)):
			best = t
	if best.is_empty():
		return
	best.ok = false
	_load_dirty = true
	if cargo:
		cargo.burst(trailer.transform * Vector3(0, 2.7, best.z), Vector3(sim.hit_v.x, 0, sim.hit_v.y) * 0.6, trailer.basis)
	if not remote:
		_crash.volume_db = 0.0
		_crash.pitch_scale = 0.7
		_crash.play()

## Ohne Kollision scheint der andere LKW durch, solange beide ineinander stehen.
func fade_near(o: TruckSim) -> void:
	var near := 99.0
	var mine := [sim.p1, sim.p2 + Vector2.from_angle(sim.a2) * 2.0, sim.p2 - Vector2.from_angle(sim.a2) * 2.0]
	for q: Vector2 in [o.p1, o.p2 + Vector2.from_angle(o.a2) * 2.0, o.p2 - Vector2.from_angle(o.a2) * 2.0]:
		for m: Vector2 in mine:
			near = minf(near, m.distance_to(q))
	var a := 1.0 if solid else clampf(remap(near, 2.4, 3.8, 0.3, 1.0), 0.3, 0.55 if ghost else 1.0)
	if warm > 0:
		warm -= 1
		a = minf(a, 0.99)
		if _glass == null:
			_glass = LowPoly.material()
			_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
			_glass.get_rid()   # erst damit legt Godot den Shader wirklich an
	_mat.albedo_color.a = a
	var tr := BaseMaterial3D.TRANSPARENCY_DISABLED if a >= 1.0 else BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	if _mat.transparency != tr:
		_mat.transparency = tr

func drive(dt: float, thr: float, brk: float, st: float) -> void:
	sim.step(dt, thr, brk, st)
	throttle_vis = thr
	settle(dt)
	if sim.hit >= HIT_MIN and _shaken <= 0.0:
		_shaken = 0.6
		lose(loss_for(sim.hit, load_max))
	if absf(sim.speed) > 1.0:
		for o: float in [2.0, 0.0]:
			if track.hit_posts(sim.p1 + Vector2.from_angle(sim.a1) * o * sim.front * 0.7, 1.7):
				sim.hit = maxf(sim.hit, 1.6)
		track.hit_posts(sim.p2 - Vector2.from_angle(sim.a2) * 2.0, 1.7)

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func state() -> PackedFloat32Array:
	# Welche Tankkammern geplatzt sind, steckt in den Nachkommastellen der Ladung: Ältere
	# Versionen runden ab und verstehen das Paket weiterhin.
	# Uhr der Simulation, nicht Echtzeit: Nach einem Ruckler rechnet Godot mehrere
	# Schritte auf einmal, die sonst alle denselben Zeitstempel hätten.
	return PackedFloat32Array([Engine.get_physics_frames() / 60.0, sim.p1.x, sim.p1.y, sim.a1, sim.a2, sim.speed, sim.steer, load_left + _holes() / 1024.0, sim.loose])

## Zustand des Mitspielers. s[0] ist dessen Uhr: So bleibt die Bewegung auch dann
## gleichmäßig, wenn Pakete unregelmäßig ankommen oder fehlen (Bluetooth!).
func has_data() -> bool:
	return not _buf.is_empty()

## Alte Positionen vergessen (neue Runde)
func forget() -> void:
	_buf.clear()
	_err = Vector2.ZERO
	_err_a = Vector2.ZERO
	_last_t = 0.0
	solid = false
	jumped = false

func push_state(s: PackedFloat32Array) -> void:
	if s.size() != 9:
		return
	for f in s:
		if not is_finite(f):
			return
	if _buf.size() > 0 and s[0] <= _buf[-1][0]:
		return
	var o := _now() - s[0]
	if _buf.is_empty() or absf(o - _clock) > 2.0:
		_clock = o
	_clock = o if o < _clock else _clock + (o - _clock) * 0.01
	_jitter = maxf(_jitter * 0.99, o - _clock)
	_buf.append(s)
	if _buf.size() > 40:
		_buf.pop_front()

func _play_remote(dt: float) -> void:
	rammed = maxf(rammed - dt, 0.0)
	if _buf.is_empty():
		return
	while solid and _buf.size() > 2:
		_buf.pop_front()
	# Puffer: 2 Pakete Reserve plus gemessene Schwankung
	_delay = lerpf(_delay, clampf(_jitter + 0.11, 0.11, 0.4), minf(dt, 1.0))
	var t := _now() - _clock - (0.0 if solid else _delay)
	while not solid and _buf.size() > 2 and _buf[1][0] <= t:
		_buf.pop_front()
	var a: PackedFloat32Array = _buf[0]
	var b: PackedFloat32Array = _buf[1] if _buf.size() > 1 else a
	var span := maxf(b[0] - a[0], 0.03)
	var k := clampf((t - a[0]) / span, 0.0, 1.0 + (0.3 if solid else 0.2) / span)
	var pa := Vector2(a[1], a[2])
	var pb := Vector2(b[1], b[2])
	var jump := pa.distance_to(pb) > 45.0 * span + 3.0
	if jump:   # zurückgesetzt: springen statt gleiten
		k = 1.0
		_err = Vector2.ZERO
		_err_a = Vector2.ZERO
		jumped = true
	var c := clampf(k, 0.0, 1.0)
	var w1 := 0.0 if jump else clampf(angle_difference(a[3], b[3]) / span, -3.0, 3.0)
	var w2 := 0.0 if jump else clampf(angle_difference(a[4], b[4]) / span, -3.0, 3.0)
	var vel := Vector2.ZERO if jump else (pb - pa) / span
	var np := pa.lerp(pb, k)
	var n1 := lerp_angle(a[3], b[3], k)
	var n2 := lerp_angle(a[4], b[4], k)
	if solid and not jump:
		# Mit Kollision wird vorausgerechnet, wo der andere JETZT ist. Korrekturen
		# aus neuen Paketen blenden weich ein, statt den LKW springen zu lassen.
		if b[0] != _last_t and _last_t > 0.0:
			_err = (_shown + sim.v1 * dt - np).limit_length(4.0)
			_err_a = Vector2(clampf(angle_difference(n1, sim.a1 + sim.w1 * dt), -0.5, 0.5), clampf(angle_difference(n2, sim.a2 + sim.w2 * dt), -0.5, 0.5))
		var keep := exp(-dt * 9.0)
		_err *= keep
		_err_a *= keep
		np += _err
		n1 += _err_a.x
		n2 += _err_a.y
	_last_t = b[0]
	_shown = np
	sim.p1 = np
	sim.a1 = n1
	sim.a2 = n2
	sim.speed = lerpf(a[5], b[5], c)
	sim.steer = lerpf(a[6], b[6], c)
	sim.v1 = vel.limit_length(45.0)
	sim.w1 = w1
	sim.w2 = w2
	sim.p2 = sim.trailer_pos()
	var d1 := Vector2.from_angle(sim.a1)
	var f := Vector2.from_angle(sim.a2)
	sim.v2 = sim.v1 - Vector2(-d1.y, d1.x) * w1 * sim.hitch - Vector2(-f.y, f.x) * w2 * sim.pin
	sim.swing = (sim.v2 - Vector2(-f.y, f.x) * w2 * sim.axle).dot(Vector2(-f.y, f.x))
	sim.loose = b[8]
	sim.slip = clampf((absf(sim.swing) - 0.8) / 4.0, 0.0, 1.0)
	var left := clampi(int(a[7]), 0, load_max)
	var holes := roundi(fposmod(a[7], 1.0) * 1024.0)
	if left > load_left:
		refill()
		load_left = left
		for i in _tanks.size():   # z. B. nach einem Abriss: schon kaputt, ohne Knall
			_tanks[i].ok = not holes >> i & 1
			_load_dirty = true
	elif left < load_left:
		sim.hit_v = sim.v2
		lose(load_left - left, holes, rammed > 0.0)

func _pose(p: Vector2, ang: float, fo: float, ro: float, y_front := INF) -> Transform3D:
	var f := Vector2.from_angle(ang)
	var r := Vector2(-f.y, f.x)
	var hf := track.height(p + f * fo) if y_front == INF else y_front
	var back := p - f * ro
	var hl := track.height(back - r)
	var hr := track.height(back + r)
	var hb := (hl + hr) * 0.5
	var fwd := Vector3(f.x, (hf - hb) / (fo + ro), f.y).normalized()
	var right := Vector3(r.x, (hr - hl) * 0.5, r.y)
	right = (right - fwd * right.dot(fwd)).normalized()
	var y := hb + (hf - hb) * ro / (fo + ro)
	return Transform3D(Basis(right, right.cross(fwd), -fwd), Vector3(p.x, y, p.y))

func _process(dt: float) -> void:
	if track == null:
		return
	if remote:
		_play_remote(dt)
	tractor.transform = _pose(sim.p1, sim.a1, sim.front, sim.rear)
	var pin := tractor.transform * Vector3(0, 0, sim.hitch)
	trailer.transform = _pose(sim.p2, sim.a2, sim.pin, sim.axle, pin.y)
	# Federung: Aufbau neigt sich mit Verzögerung nach
	dt = minf(dt, 0.05)
	var rough := sin(Time.get_ticks_msec() * 0.031) * clampf(absf(sim.speed) / 25.0, 0, 1) * (0.05 if sim.offroad else 0.012)
	_roll_v += ((sim.acc_lat * 0.017 - _roll) * 70.0 - _roll_v * 7.0) * dt
	_roll += _roll_v * dt
	_pitch_v += ((sim.acc_long * 0.012 + rough - _pitch) * 90.0 - _pitch_v * 8.0) * dt
	_pitch += _pitch_v * dt
	_body1.rotation = Vector3(_pitch, 0, _roll)
	_body2.rotation = Vector3(0, 0, _roll * 0.8)
	_spin = fposmod(_spin - sim.speed / 0.54 * dt, TAU)
	_turn_wheels()
	if _load_dirty:
		_pack()
	var wet := absf(sim.speed) > 3.0 and visible and track.in_puddle(sim.p1 + Vector2.from_angle(sim.a1) * sim.front)
	_splash.emitting = wet
	if wet:
		_splash.initial_velocity_min = 1.5 + absf(sim.speed) * 0.1
		_splash.initial_velocity_max = 2.5 + absf(sim.speed) * 0.28
	_lamp.emission_energy_multiplier = 2.5 if sim.braking else 0.0
	var v := absf(sim.speed)
	for d in _dust:
		if d.emitting != (v > 5.0):
			d.emitting = v > 5.0
		d.initial_velocity_min = v * 0.35
		d.initial_velocity_max = v * 0.75
		d.color = Color(1, 1, 1, clampf(v / 30.0 + sim.slip * 0.8, 0.0, 1.0))
	if remote:
		return
	# Gang und Drehzahl für Klang und Anzeige
	if sim.gear != gear:
		if sim.gear > gear:
			_air.play()
		gear = sim.gear
	var rpm := clampf(sim.rpm, 0.0, 1.15)
	if sim.manual and rpm > 1.0:
		rpm += sin(Time.get_ticks_msec() * 0.06) * 0.05
	_engine.pitch_scale = lerpf(_engine.pitch_scale, 0.7 + rpm * 1.3 + throttle_vis * 0.12, minf(dt * 8.0, 1.0))
	_engine.volume_db = lerpf(_engine.volume_db, -60.0 if quiet else -15.0 + throttle_vis * 5.0, minf(dt * 6.0, 1.0))
	_gravel.volume_db = linear_to_db(clampf(v / 26.0 * 0.12 + sim.slip * 0.3, 0.0001, 0.4))
	_gravel.pitch_scale = 0.8 + v / 60.0
	if _was_brk and not sim.braking and v < 12.0:
		_air.play()
	_was_brk = sim.braking
	if sim.hit > 1.2 and not _crash.playing:
		_crash.pitch_scale = 1.0
		_crash.volume_db = clampf(-16.0 + sim.hit * 1.4, -16.0, 0.0)
		_crash.play()
	sim.hit = 0.0
