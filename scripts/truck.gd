class_name Truck
extends Node3D
## Sichtbarer LKW. Fährt entweder über TruckSim (eigener) oder zeigt
## empfangene Zustände (Mitspieler).

var sim := TruckSim.new()
var track: Track
var remote := false
var tractor := Node3D.new()
var trailer := Node3D.new()
var _body1 := Node3D.new()
var _body2 := Node3D.new()
var _front: Array[Node3D] = []
var _wheels: Array[Node3D] = []
var _mat: StandardMaterial3D
var _lamp: StandardMaterial3D
var _dust: Array[CPUParticles3D] = []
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

func setup(t: Track, paint: Color, is_remote := false) -> void:
	track = t
	sim.track = t
	remote = is_remote
	_build(paint)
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

func _wheel(parent: Node3D, pos: Vector3, w: float, mat: Material, front := false) -> void:
	var lp := LowPoly.new()
	lp.cyl(Vector3(-w / 2, 0, 0), Vector3(w / 2, 0, 0), 0.54, 0.54, 12, Color("26282a"))
	lp.cyl(Vector3(-w / 2 - 0.03, 0, 0), Vector3(w / 2 + 0.03, 0, 0), 0.3, 0.3, 6, Color("d8d2c4"))
	var piv := Node3D.new()
	piv.position = pos
	parent.add_child(piv)
	_wheels.append(_mesh(piv, lp.done(), mat))
	if front:
		_front.append(piv)

func _build(paint: Color) -> void:
	add_child(tractor)
	add_child(trailer)
	tractor.add_child(_body1)
	trailer.add_child(_body2)
	var mat := LowPoly.material()
	_mat = mat
	var cream := Color("f0e6d2")
	var steel := Color("4a4d50")
	var glass := Color("27414d")
	# Zugmaschine, vorne = -Z
	var lp := LowPoly.new()
	lp.box(Vector3(0, 0.82, 0.35), Vector3(1.0, 0.32, 5.7), steel)
	lp.box(Vector3(0, 0.78, -2.72), Vector3(2.4, 0.62, 0.5), Color("35383b"))
	lp.box(Vector3(0, 1.5, -1.65), Vector3(2.4, 1.1, 2.2), paint)
	lp.box(Vector3(0, 1.62, -1.65), Vector3(2.44, 0.24, 2.24), cream)
	lp.box(Vector3(0, 2.6, -1.6), Vector3(2.36, 1.12, 2.1), glass, Vector2(0.92, 0.88), 0.08)
	lp.box(Vector3(0, 2.6, -0.78), Vector3(2.38, 1.14, 0.62), paint, Vector2(0.92, 0.96))
	lp.box(Vector3(0, 3.24, -1.45), Vector3(2.22, 0.2, 1.95), paint, Vector2(0.94, 0.9))
	lp.box(Vector3(0, 3.42, -2.1), Vector3(1.9, 0.14, 0.14), steel)
	for i in 4:
		lp.box(Vector3(-0.72 + i * 0.48, 3.52, -2.14), Vector3(0.28, 0.24, 0.16), Color("ffe9a8"))
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(0.88 * s, 1.08, -2.8), Vector3(0.44, 0.28, 0.4), Color("fff0b8"))
		lp.box(Vector3(1.38 * s, 2.5, -2.45), Vector3(0.22, 0.7, 0.14), Color("35383b"))
		lp.box(Vector3(1.0 * s, 0.8, 0.45), Vector3(0.6, 0.6, 1.3), Color("9aa0a2"))
		lp.box(Vector3(1.0 * s, 1.24, 2.3), Vector3(0.66, 0.08, 1.4), steel)
	lp.cyl(Vector3(0.95, 1.0, -0.35), Vector3(0.95, 3.75, -0.35), 0.1, 0.1, 6, Color("c9c6bd"))
	lp.box(Vector3(0, 1.06, 1.9), Vector3(1.1, 0.16, 1.1), Color("35383b"))
	_mesh(_body1, lp.done(), mat)
	for s: float in [-1.0, 1.0]:
		_wheel(tractor, Vector3(1.05 * s, 0.54, -1.5), 0.36, mat, true)
		_wheel(tractor, Vector3(0.98 * s, 0.54, 2.3), 0.58, mat)
	# Auflieger mit Stämmen
	lp = LowPoly.new()
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(0.45 * s, 1.24, -0.4), Vector3(0.18, 0.26, 8.8), paint.darkened(0.25))
	for z: float in [-4.2, -1.3, 1.2, 3.4]:
		lp.box(Vector3(0, 1.42, z), Vector3(2.4, 0.16, 0.2), steel)
		for s: float in [-1.0, 1.0]:
			lp.box(Vector3(1.18 * s, 2.35, z), Vector3(0.1, 1.9, 0.16), cream)
	lp.box(Vector3(0, 2.2, -4.72), Vector3(2.4, 2.0, 0.12), steel)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for row in 3:
		for q in (5 if row % 2 == 0 else 4):
			var x := (q - (2.0 if row % 2 == 0 else 1.5)) * 0.45
			var y := 1.74 + row * 0.42
			var e := rng.randf_range(-0.3, 0.35)
			lp.cyl(Vector3(x, y, -4.55), Vector3(x, y, 4.1 + e), 0.225, 0.2, 7,
				Color("8a5f42").lerp(Color("6c4a37"), rng.randf()), Color("e2b87f"))
	lp.box(Vector3(0, 0.95, 3.95), Vector3(2.3, 0.3, 0.12), Color("35383b"))
	_mesh(_body2, lp.done(), mat)
	for z: float in [1.6, 2.85]:
		for s: float in [-1.0, 1.0]:
			_wheel(trailer, Vector3(0.98 * s, 0.54, z), 0.5, mat)
	lp = LowPoly.new()
	for s: float in [-1.0, 1.0]:
		lp.box(Vector3(0.9 * s, 0.95, 4.02), Vector3(0.4, 0.2, 0.08), Color.WHITE)
	_lamp = StandardMaterial3D.new()
	_lamp.albedo_color = Color("8c1f1a")
	_lamp.emission = Color("ff3b26")
	_lamp.emission_enabled = true
	_mesh(_body2, lp.done(), _lamp)
	# Staub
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
		d.position = Vector3(0, 0.3, 2.6 if k == 0 else 3.2)
		(tractor if k == 0 else trailer).add_child(d)
		_dust.append(d)

## Mitspieler durchscheinen lassen, solange beide LKWs ineinander stehen
## (im MVP gibt es noch keine Kollision zwischen den Spielern).
func fade_near(o: TruckSim) -> void:
	var near := 99.0
	var mine := [sim.p1, sim.p2 + Vector2.from_angle(sim.a2) * 2.0, sim.p2 - Vector2.from_angle(sim.a2) * 2.0]
	for q: Vector2 in [o.p1, o.p2 + Vector2.from_angle(o.a2) * 2.0, o.p2 - Vector2.from_angle(o.a2) * 2.0]:
		for m: Vector2 in mine:
			near = minf(near, m.distance_to(q))
	var a := clampf(remap(near, 2.4, 3.8, 0.3, 1.0), 0.3, 1.0)
	_mat.albedo_color.a = a
	var tr := BaseMaterial3D.TRANSPARENCY_DISABLED if a >= 1.0 else BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	if _mat.transparency != tr:
		_mat.transparency = tr

func drive(dt: float, thr: float, brk: float, st: float) -> void:
	sim.step(dt, thr, brk, st)
	throttle_vis = thr
	if absf(sim.speed) > 1.0:
		for o: float in [2.0, 0.0]:
			if track.hit_posts(sim.p1 + Vector2.from_angle(sim.a1) * o, 1.7):
				sim.hit = maxf(sim.hit, 1.6)
		track.hit_posts(sim.p2 - Vector2.from_angle(sim.a2) * 2.0, 1.7)

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func state() -> PackedFloat32Array:
	return PackedFloat32Array([_now(), sim.p1.x, sim.p1.y, sim.a1, sim.a2, sim.speed, sim.steer])

## Zustand des Mitspielers. s[0] ist dessen Uhr: So bleibt die Bewegung auch dann
## gleichmäßig, wenn Pakete unregelmäßig ankommen oder fehlen (Bluetooth!).
func push_state(s: PackedFloat32Array) -> void:
	if s.size() != 7:
		return
	for f in s:
		if not is_finite(f):
			return
	if _buf.size() > 0 and s[0] <= _buf[-1][0]:
		return
	var o := _now() - s[0]
	if _buf.is_empty() or absf(o - _clock) > 2.0:
		_clock = o
	_clock = o if o < _clock else _clock + (o - _clock) * 0.002
	_jitter = maxf(_jitter * 0.99, o - _clock)
	_buf.append(s)
	if _buf.size() > 40:
		_buf.pop_front()

func _play_remote(dt: float) -> void:
	if _buf.is_empty():
		return
	# Puffer: 2 Pakete Reserve plus gemessene Schwankung
	_delay = lerpf(_delay, clampf(_jitter + 0.11, 0.11, 0.4), minf(dt, 1.0))
	var t := _now() - _clock - _delay
	while _buf.size() > 2 and _buf[1][0] <= t:
		_buf.pop_front()
	var a: PackedFloat32Array = _buf[0]
	var b: PackedFloat32Array = _buf[1] if _buf.size() > 1 else a
	var span := maxf(b[0] - a[0], 0.001)
	var k := clampf((t - a[0]) / span, 0.0, 1.0 + 0.2 / span)
	var pa := Vector2(a[1], a[2])
	var pb := Vector2(b[1], b[2])
	if pa.distance_to(pb) > 45.0 * span + 3.0:   # zurückgesetzt: springen statt gleiten
		k = 1.0
	var c := clampf(k, 0.0, 1.0)
	sim.p1 = pa.lerp(pb, k)
	sim.a1 = lerp_angle(a[3], b[3], k)
	sim.a2 = lerp_angle(a[4], b[4], k)
	sim.speed = lerpf(a[5], b[5], c)
	sim.steer = lerpf(a[6], b[6], c)
	sim.p2 = sim.trailer_pos()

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
	tractor.transform = _pose(sim.p1, sim.a1, TruckSim.FRONT, TruckSim.REAR)
	var pin := tractor.transform * Vector3(0, 0, TruckSim.HITCH)
	trailer.transform = _pose(sim.p2, sim.a2, TruckSim.PIN, TruckSim.AXLE, pin.y)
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
	for w in _wheels:
		w.rotation.x = _spin
	for f in _front:
		f.rotation.y = -sim.steer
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
	# Automatikgetriebe nur für Klang und Anzeige
	var tops: Array[float] = [4.0, 7.5, 11.5, 16.0, 21.0, 40.0]
	while gear < 6 and v > tops[gear - 1]:
		gear += 1
		_air.play()
	while gear > 1 and v < tops[gear - 2] * 0.82:
		gear -= 1
	var lo := 0.0 if gear == 1 else tops[gear - 2] * 0.6
	var rpm := clampf((v - lo) / (minf(tops[gear - 1], 27.0) - lo), 0.0, 1.1)
	_engine.pitch_scale = lerpf(_engine.pitch_scale, 0.75 + rpm * 1.25 + throttle_vis * 0.12, minf(dt * 8.0, 1.0))
	_engine.volume_db = lerpf(_engine.volume_db, -15.0 + throttle_vis * 5.0, minf(dt * 6.0, 1.0))
	_gravel.volume_db = linear_to_db(clampf(v / 26.0 * 0.12 + sim.slip * 0.3, 0.0001, 0.4))
	_gravel.pitch_scale = 0.8 + v / 60.0
	if _was_brk and not sim.braking and v < 12.0:
		_air.play()
	_was_brk = sim.braking
	if sim.hit > 1.2 and not _crash.playing:
		_crash.volume_db = clampf(-16.0 + sim.hit * 1.4, -16.0, 0.0)
		_crash.play()
	sim.hit = 0.0
