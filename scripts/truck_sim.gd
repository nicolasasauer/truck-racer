class_name TruckSim
extends RefCounted
## Fahrphysik: zwei starre Körper (Zugmaschine, Auflieger) in der Ebene, Reifen
## mit Schräglauf und Reibgrenze, verbunden über den Königszapfen.
## Schieben, Ausschwenken und Einknicken entstehen daraus von selbst.
## Winkel: Vorwärts = (cos, sin) in (x, z), positiv = rechts herum.

# Zugmaschine
const M1 := 8000.0
const I1 := 24000.0
const FRONT := 1.5     # Vorderachse vor Schwerpunkt
const REAR := 2.3      # Hinterachse hinter Schwerpunkt
const HITCH := 1.9
# Auflieger
const M2 := 11000.0
const I2 := 95000.0
const PIN := 4.0       # Königszapfen vor Schwerpunkt
const AXLE := 2.2      # Achsen hinter Schwerpunkt
# Abstimmung
const POWER := 800000.0
const DRIVE_MAX := 98000.0
const BRAKE := 135000.0
const MU_ROAD := 0.95
const MU_GRASS := 0.62
const GRIP_C := 7.0
const DRAG := 14.0
const STEER_LOW := 0.62
const STEER_HIGH := 0.115
const MAX_FOLD := 1.35
const SUB := 4

var track: Track
var p1 := Vector2.ZERO
var a1 := 0.0
var v1 := Vector2.ZERO
var w1 := 0.0
var p2 := Vector2.ZERO
var a2 := 0.0
var v2 := Vector2.ZERO
var w2 := 0.0
var steer := 0.0       # aktueller Lenkwinkel
var speed := 0.0       # m/s längs
var slip := 0.0        # 0..1 Rutschen der Hinterachsen
var hit := 0.0         # Stärke des letzten Aufpralls (wird vom Truck gelesen)
var braking := false
var offroad := false
var parked := false   # Feststellbremse nach dem Ziel
var acc_long := 0.0
var acc_lat := 0.0

func place(p: Vector2, ang: float) -> void:
	p1 = p
	a1 = ang
	a2 = ang
	v1 = Vector2.ZERO
	v2 = Vector2.ZERO
	w1 = 0.0
	w2 = 0.0
	steer = 0.0
	speed = 0.0
	slip = 0.0
	acc_long = 0.0
	acc_lat = 0.0
	braking = false
	p2 = trailer_pos()

func trailer_pos() -> Vector2:
	return p1 - Vector2.from_angle(a1) * HITCH - Vector2.from_angle(a2) * PIN

func fold() -> float:
	return angle_difference(a1, a2)

func _axle(vel: Vector2, ang: float, load_n: float, drive: float, brake: float, mu: float) -> Vector2:
	var d := Vector2.from_angle(ang)
	var s := Vector2(-d.y, d.x)
	var vl := vel.dot(d)
	var vs := vel.dot(s)
	var lim := mu * load_n
	var fx := clampf(drive - brake * clampf(vl * 2.0, -1.0, 1.0), -lim * 0.93, lim * 0.93)
	var fy_max := maxf(sqrt(lim * lim - fx * fx), lim * 0.55)
	return d * fx - s * fy_max * tanh(GRIP_C * vs / (absf(vl) + 2.0))

func step(dt: float, throttle: float, brake_in: float, steer_in: float) -> void:
	var before := v1
	var h := dt / SUB
	offroad = track.locate(p1).y > Track.HALF_WIDTH + 1.0
	var off2 := track.locate(p2 - Vector2.from_angle(a2) * AXLE).y > Track.HALF_WIDTH + 1.0
	var mu1 := MU_GRASS if offroad else MU_ROAD
	var mu2 := MU_GRASS if off2 else MU_ROAD
	var f1 := Vector2.from_angle(a1)
	speed = v1.dot(f1)
	var top := lerpf(STEER_LOW, STEER_HIGH, clampf(absf(speed) / 26.0, 0.0, 1.0) ** 0.5)
	steer = move_toward(steer, steer_in * top, dt * 1.5)
	# Gas/Bremse, unter Schritttempo wird Bremse zu Rückwärtsgang
	var drive := 0.0
	var brk := 0.0
	if throttle > 0.0:
		if speed > -0.8:
			drive = throttle * minf(DRIVE_MAX, POWER / maxf(absf(speed), 1.0))
		else:
			brk = throttle
	if brake_in > 0.0:
		if speed > 0.8:
			brk = brake_in
			drive = 0.0
		elif speed > -5.0:
			drive = -brake_in * DRIVE_MAX * 0.45
	if parked:
		brk = 0.7
		drive = 0.0
	braking = brk > 0.0
	# Hangabtrieb
	var g := 9.81 * 0.7
	var s1 := (track.height(p1 + f1 * 2.0) - track.height(p1 - f1 * 2.0)) / 4.0
	var f2 := Vector2.from_angle(a2)
	var s2 := (track.height(p2 + f2 * 2.0) - track.height(p2 - f2 * 2.0)) / 4.0
	var roll1 := 2400.0 if offroad else 900.0
	var roll2 := 3000.0 if off2 else 1000.0
	for _i in SUB:
		f1 = Vector2.from_angle(a1)
		f2 = Vector2.from_angle(a2)
		var n1 := Vector2(-f1.y, f1.x)
		var n2 := Vector2(-f2.y, f2.x)
		# Reifenkräfte
		var ff := _axle(v1 + n1 * w1 * FRONT, a1 + steer, 52000.0, 0.0, brk * BRAKE * 0.33, mu1)
		var fr := _axle(v1 - n1 * w1 * REAR, a1, 74000.0, drive, brk * BRAKE * 0.33, mu1)
		var ft := _axle(v2 - n2 * w2 * AXLE, a2, 66000.0, 0.0, brk * BRAKE * 0.34, mu2)
		var r1 := -v1 * (DRAG * v1.length() + roll1) - f1 * s1 * g * M1
		var r2 := -v2 * (DRAG * 0.6 * v2.length() + roll2 * 0.6) - f2 * s2 * g * M2
		v1 += (ff + fr + r1) / M1 * h
		w1 += ((f1 * FRONT).cross(ff) + (f1 * -REAR).cross(fr)) / I1 * h
		v2 += (ft + r2) / M2 * h
		w2 += (f2 * -AXLE).cross(ft) / I2 * h
		w1 *= 1.0 - 1.4 * h
		w2 *= 1.0 - 0.25 * h
		# Königszapfen: Punkt auf beiden Körpern zusammenhalten
		var ra := -f1 * HITCH
		var rb := f2 * PIN
		var err := (p2 + rb) - (p1 + ra)
		var dv := (v2 + Vector2(-rb.y, rb.x) * w2) - (v1 + Vector2(-ra.y, ra.x) * w1) + err * (0.25 / h)
		var im := 1.0 / M1 + 1.0 / M2
		var kxx := im + ra.y * ra.y / I1 + rb.y * rb.y / I2
		var kyy := im + ra.x * ra.x / I1 + rb.x * rb.x / I2
		var kxy := -ra.x * ra.y / I1 - rb.x * rb.y / I2
		var det := kxx * kyy - kxy * kxy
		var j := Vector2(kyy * dv.x - kxy * dv.y, kxx * dv.y - kxy * dv.x) / det
		v1 += j / M1
		w1 += ra.cross(j) / I1
		v2 -= j / M2
		w2 -= rb.cross(j) / I2
		# Anschlag: Fahrerhaus gegen Ladung
		var fo := angle_difference(a1, a2)
		if absf(fo) > MAX_FOLD:
			var rel := w2 - w1 + (fo - signf(fo) * MAX_FOLD) * 6.0
			if rel * fo > 0.0:
				var l := rel / (1.0 / I1 + 1.0 / I2)
				w1 += l / I1
				w2 -= l / I2
		p1 += v1 * h
		a1 += w1 * h
		p2 += v2 * h
		a2 += w2 * h
	_collide()
	# Nach Unfällen Zugmaschine und Auflieger sofort wieder zusammenführen
	var pull := trailer_pos() - p2
	if pull.length() > 0.04:
		p1 -= pull * 0.35
		p2 += pull * 0.5
	f1 = Vector2.from_angle(a1)
	speed = v1.dot(f1)
	var side1 := absf((v1 - Vector2(-f1.y, f1.x) * w1 * REAR).dot(Vector2(-f1.y, f1.x)))
	f2 = Vector2.from_angle(a2)
	var side2 := absf((v2 - Vector2(-f2.y, f2.x) * w2 * AXLE).dot(Vector2(-f2.y, f2.x)))
	slip = clampf((maxf(side1, side2) - 0.8) / 4.0, 0.0, 1.0)
	var acc := (v1 - before) / dt
	acc_long = lerpf(acc_long, clampf(acc.dot(f1), -9, 9), 0.15)
	acc_lat = lerpf(acc_lat, clampf(acc.dot(Vector2(-f1.y, f1.x)), -9, 9), 0.15)

func _collide() -> void:
	for o: float in [1.6, -0.2, -2.0]:
		_circle(true, o, 1.25)
	for o: float in [2.6, 0.6, -1.4, -3.0]:
		_circle(false, o, 1.25)

func _circle(first: bool, off: float, rad: float) -> void:
	var r := Vector2.from_angle(a1 if first else a2) * off
	var c := (p1 if first else p2) + r
	var cell := Vector2i((c / 8.0).floor())
	for x in range(cell.x - 1, cell.x + 2):
		for y in range(cell.y - 1, cell.y + 2):
			var list: Variant = track.solids.get(Vector2i(x, y))
			if list == null:
				continue
			for o: Vector3 in list:
				var d := c - Vector2(o.x, o.y)
				var pen := rad + o.z - d.length()
				if pen <= 0.0:
					continue
				var n := d.normalized()
				var v := v1 if first else v2
				var w := w1 if first else w2
				var m := M1 if first else M2
				var i := I1 if first else I2
				var vn := (v + Vector2(-r.y, r.x) * w).dot(n)
				if vn < 0.0:
					var rn := r.cross(n)
					var j := -1.25 * vn / (1.0 / m + rn * rn / i)
					hit = maxf(hit, -vn)
					if first:
						v1 += n * j / m
						w1 += rn * j / i
					else:
						v2 += n * j / m
						w2 += rn * j / i
				if first:
					p1 += n * pen * 0.5
				else:
					p2 += n * pen * 0.5
