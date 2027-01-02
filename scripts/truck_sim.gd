class_name TruckSim
extends RefCounted
## Fahrphysik: zwei starre Körper (Zugmaschine, Auflieger) in der Ebene, Reifen
## mit Schräglauf und Reibgrenze, verbunden über den Königszapfen.
## Schieben, Ausschwenken und Einknicken entstehen daraus von selbst.
## Winkel: Vorwärts = (cos, sin) in (x, z), positiv = rechts herum.

# Zugmaschine
const M1 := 8000.0
const I1 := 24000.0
var front := 1.5     # Vorderachse vor Schwerpunkt
var rear := 2.3      # Hinterachse hinter Schwerpunkt
var hitch := 1.9
# Auflieger
var m2 := 11000.0
var i2 := 95000.0
var pin := 4.0       # Königszapfen vor Schwerpunkt
var axle := 2.2      # Achsen hinter Schwerpunkt
# Abstimmung
var power := 800000.0
var pull := 98000.0     # größte Zugkraft, bestimmt den Antritt aus dem Stand
const BRAKE := 135000.0
var grip := 1.0
var steer_scale := 1.0
const MU_GRASS := 0.62
const GRIP_C := 7.0
var drag := 14.0
const STEER_LOW := 0.62
const STEER_HIGH := 0.115
const MAX_FOLD := 1.35
# Driften: Halt der Hinterachsen und des Aufliegers sowie größter Driftwinkel
const DRIFT_REAR := 0.5
const DRIFT_TRAILER := 0.5
const DRIFT_ANGLE := 0.5
# Quer stehend verliert der LKW Tempo. Diese Hilfe ersetzt einen Teil davon, aber nur bis
# zum Tempo, mit dem der Drift begann: Der Knopf macht nie schneller als Gas.
const DRIFT_KEEP := 1.6       # m/s²
const DRIFT_TURN := 0.5       # zieht die Fahrtrichtung zur Nase: enge Kurven gelingen quer besser
const SWING_ANGLE := 0.95   # Auflieger schwenkt weiter aus als die Zugmaschine
const TOPS: Array[float] = [4.5, 8.5, 13.0, 18.0, 23.5, 34.0]   # Höchsttempo je Gang in m/s
const SUB := 4
# Die Automatik schont den Motor: Sie schaltet früh hoch und gibt weniger Kraft. Quält sich der
# LKW bei Vollgas, etwa am Berg, schaltet sie zurück und holt eine Weile alles heraus (Kickdown).
const AUTO_UP := 0.62
const AUTO_FORCE := 0.89
const KICK_BELOW := 15.0     # m/s, schneller ist er nicht in Not
const KICK_UP := 0.92
const KICK_LAG := 0.5        # s ohne nennenswerte Beschleunigung
const KICK_HOLD := 3.0       # s
# Leerer Auflieger: Was vom vollen Wert übrig bleibt (Masse, Achslasten, Halt, Luftwiderstand)
const EMPTY_MASS := 0.5
const EMPTY_REAR := 0.8      # die Hinterachse trägt weniger Auflieger mit
const EMPTY_AXLE := 0.58
const EMPTY_SIDE := 0.6       # hüpfende Räder halten die Spur schlechter
const EMPTY_DRAG := 0.72
const EMPTY_SWING := 1.4      # schwenkt beim Driften weiter aus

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
var hit_z := 0.0       # wo es den Auflieger traf (Modell-z, vorne negativ)
var hit_v := Vector2.ZERO  # Tempo des Aufliegers direkt vor dem Aufprall
var hit := 0.0         # Stärke des letzten Aufpralls (wird vom Truck gelesen)
var bump := 0.0        # Stärke des letzten Stoßes gegen einen LKW in m/s (wertet Truck.feel_bump aus)
var braking := false
var offroad := false
var drift := false    # Drift-Knopf gehalten
var loose := 0.0      # 0 = voller Halt, 1 = Heck und Auflieger rutschen
var steer_want := 0.0 # Lenkwunsch -1..1
var drift_v := 0.0     # Tempo beim Beginn des Drifts
var guard := 0.0      # Fahrhilfe, klingt nach dem Drift langsam ab
var swing := 0.0      # Quertempo des Aufliegerhecks in m/s
var manual := false    # Handschaltung
var _lag := 0.0
var _kick := 0.0
var _v_old := 0.0
var gear := 1
var rpm := 0.0         # 0..1, ab 1 im Begrenzer
var points := 0.0      # Driftpunkte
var cargo := 1.0       # 1 = voll beladen, 0 = leer
var _m2_full := 11000.0
var parked := false   # Feststellbremse nach dem Ziel
var acc_long := 0.0
var acc_lat := 0.0

## Fahrwerte aus Catalog.TRUCKS übernehmen
func configure(t: Dictionary) -> void:
	front = t.front
	rear = t.rear
	hitch = t.hitch
	pin = t.pin
	axle = t.axle
	_m2_full = t.m2
	set_cargo(1.0)
	power = t.power
	pull = t.pull
	drag = t.drag
	grip = t.grip
	steer_scale = t.steer

## Weniger Ladung = leichterer Auflieger: zieht und bremst besser, das Heck wird unruhiger.
func set_cargo(k: float) -> void:
	cargo = clampf(k, 0.0, 1.0)
	m2 = _m2_full * lerpf(EMPTY_MASS, 1.0, cargo)
	i2 = m2 * (pin + axle) ** 2 * 0.225

func shift(d: int) -> bool:
	var g := clampi(gear + d, 1, 6)
	var ok := g != gear
	gear = g
	return ok

func _gearbox(dt: float, throttle: float) -> float:
	var v := absf(speed)
	if not manual:
		var slow := throttle > 0.9 and v < KICK_BELOW and v - _v_old < 0.3 * dt
		_lag = minf(_lag + dt, KICK_LAG + 0.1) if slow else maxf(_lag - dt * 2.0, 0.0)
		_kick = KICK_HOLD if _lag > KICK_LAG else maxf(_kick - dt, 0.0)
		var up := KICK_UP if _kick > 0.0 and throttle > 0.5 else AUTO_UP
		while gear < 6 and v > TOPS[gear - 1] * up:
			gear += 1
		while gear > 1 and v < TOPS[gear - 2] * up * 0.8:
			gear -= 1
	_v_old = v
	rpm = v / TOPS[gear - 1]
	if not manual:
		return 1.0 if _kick > 0.0 else AUTO_FORCE
	# Bestes Drehzahlband 0,6 bis 0,95: dort mehr Kraft als die Automatik
	if rpm > 1.0:   # Begrenzer; Motorbremse übernimmt der Rollwiderstand
		return 0.0
	if gear == 1:
		return 1.05
	return lerpf(0.12, 1.12, smoothstep(0.2, 0.6, rpm))

func max_steer() -> float:
	return steer_scale * lerpf(lerpf(STEER_LOW, STEER_HIGH, clampf(absf(speed) / 26.0, 0.0, 1.0) ** 0.5), 0.5, loose * 0.75)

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
	gear = 1
	rpm = 0.0
	_lag = 0.0
	_kick = 0.0
	_v_old = 0.0
	slip = 0.0
	loose = 0.0
	guard = 0.0
	drift_v = 0.0
	swing = 0.0
	acc_long = 0.0
	acc_lat = 0.0
	braking = false
	p2 = trailer_pos()

func trailer_pos() -> Vector2:
	return p1 - Vector2.from_angle(a1) * hitch - Vector2.from_angle(a2) * pin

func fold() -> float:
	return angle_difference(a1, a2)

func _axle(vel: Vector2, ang: float, load_n: float, drive: float, brake: float, mu: float, side := 1.0) -> Vector2:
	var d := Vector2.from_angle(ang)
	var s := Vector2(-d.y, d.x)
	var vl := vel.dot(d)
	var vs := vel.dot(s)
	var lim := mu * load_n
	var fx := clampf(drive - brake * clampf(vl * 2.0, -1.0, 1.0), -lim * 0.93, lim * 0.93)
	var fy_max := maxf(sqrt(lim * lim - fx * fx), lim * 0.55) * side
	return d * fx - s * fy_max * tanh(GRIP_C * vs / (absf(vl) + 2.0))

func _limit(beta: float, w: float, top: float) -> float:
	# Stärker einlenken = weiter quer, Gegenlenken holt das Heck zurück
	var lim := lerpf(0.08, top * clampf(0.35 + 0.65 * steer_want * signf(beta), 0.12, 1.0), loose)
	var over := beta - clampf(beta, -lim, lim)
	var brake := w * 3.5 if beta * w > 0.0 and absf(beta) > lim * 0.6 else w * (1.0 - loose) * 2.0
	return (over * 16.0 + brake) * guard

func step(dt: float, throttle: float, brake_in: float, steer_in: float) -> void:
	var before := v1
	var before2 := v2
	steer_want = steer_in
	var h := dt / SUB
	offroad = track.locate(p1).y > Track.HALF_WIDTH + 1.0
	var off2 := track.locate(p2 - Vector2.from_angle(a2) * axle).y > Track.HALF_WIDTH + 1.0
	var mu1 := grip * (minf(MU_GRASS, track.grip * 0.9) if offroad else track.grip)
	var mu2 := grip * (minf(MU_GRASS, track.grip * 0.9) if off2 else track.grip)
	var f1 := Vector2.from_angle(a1)
	speed = v1.dot(f1)
	var top := max_steer()
	steer = move_toward(steer, steer_in * top, dt * 1.5)
	# Drift lässt das Heck schnell los und fängt es sanft wieder
	var want := 1.0 if drift and speed > 5.0 and not parked else 0.0
	if loose == 0.0:
		drift_v = v1.length()
	loose = move_toward(loose, want, dt * (5.0 if want > loose else 1.6))
	guard = maxf(loose, move_toward(guard, 0.0, dt * 0.5))
	var side1 := lerpf(1.0, DRIFT_REAR, loose)
	var side2 := lerpf(1.0, DRIFT_TRAILER, loose) * lerpf(EMPTY_SIDE, 1.0, cargo)
	var load1 := 74000.0 * lerpf(EMPTY_REAR, 1.0, cargo)
	var load2 := 66000.0 * lerpf(EMPTY_AXLE, 1.0, cargo)
	var air := drag * lerpf(EMPTY_DRAG, 1.0, cargo)
	var swing_max := SWING_ANGLE * lerpf(EMPTY_SWING, 1.0, cargo)
	# Gas/Bremse, unter Schritttempo wird Bremse zu Rückwärtsgang
	var torque := _gearbox(dt, throttle)
	var drive := 0.0
	var brk := 0.0
	if throttle > 0.0:
		if speed > -0.8:
			drive = throttle * torque * minf(pull, power / maxf(absf(speed), 1.0))
		else:
			brk = throttle
	if brake_in > 0.0:
		if speed > 0.8:
			brk = brake_in
			drive = 0.0
		elif speed > -5.0:
			drive = -brake_in * pull * 0.45
	if parked:
		brk = 0.7
		drive = 0.0
	braking = brk > 0.0
	# Hangabtrieb
	var g := 9.81 * 0.7
	var s1 := (track.height(p1 + f1 * 2.0) - track.height(p1 - f1 * 2.0)) / 4.0
	var f2 := Vector2.from_angle(a2)
	var s2 := (track.height(p2 + f2 * 2.0) - track.height(p2 - f2 * 2.0)) / 4.0
	var roll1 := 2400.0 if offroad else 450.0
	var roll2 := 3000.0 if off2 else 500.0
	for _i in SUB:
		f1 = Vector2.from_angle(a1)
		f2 = Vector2.from_angle(a2)
		var n1 := Vector2(-f1.y, f1.x)
		var n2 := Vector2(-f2.y, f2.x)
		# Reifenkräfte
		var ff := _axle(v1 + n1 * w1 * front, a1 + steer, 52000.0, 0.0, brk * BRAKE * 0.33, mu1)
		var fr := _axle(v1 - n1 * w1 * rear, a1, load1, drive, brk * BRAKE * 0.33, mu1, side1)
		var ft := _axle(v2 - n2 * w2 * axle, a2, load2, 0.0, brk * BRAKE * 0.34, mu2, side2)
		var r1 := -v1 * (air * v1.length() + roll1) - f1 * s1 * g * M1
		var r2 := -v2 * (air * 0.6 * v2.length() + roll2 * 0.6) - f2 * s2 * g * m2
		v1 += (ff + fr + r1) / M1 * h
		w1 += ((f1 * front).cross(ff) + (f1 * -rear).cross(fr)) / I1 * h
		v2 += (ft + r2) / m2 * h
		w2 += (f2 * -axle).cross(ft) / i2 * h
		w1 *= 1.0 - 1.4 * h
		w2 *= 1.0 - 0.25 * h
		# Fahrhilfe: Der Driftwinkel wird gehalten, statt sich zu überdrehen.
		# Nach dem Loslassen zieht sie beide Teile wieder gerade.
		if guard > 0.0 and v1.length() > 3.0:
			w1 -= _limit(angle_difference(v1.angle(), a1), w1, DRIFT_ANGLE) * h
			w2 -= _limit(angle_difference(v2.angle(), a2), w2, swing_max) * h
			var beta := angle_difference(v1.angle(), a1)
			var quer := loose * smoothstep(0.1, 0.35, absf(beta))
			var help := quer * track.grip / 0.95
			var bend := quer * DRIFT_TURN * clampf(beta, -0.45, 0.45) * h
			v1 = v1.rotated(bend)
			v2 = v2.rotated(bend)
			if v1.length() < drift_v:
				v1 += v1.normalized() * help * DRIFT_KEEP * h
				v2 += v2.normalized() * help * DRIFT_KEEP * h
		# Königszapfen: Punkt auf beiden Körpern zusammenhalten
		var ra := -f1 * hitch
		var rb := f2 * pin
		var err := (p2 + rb) - (p1 + ra)
		var dv := (v2 + Vector2(-rb.y, rb.x) * w2) - (v1 + Vector2(-ra.y, ra.x) * w1) + err * (0.25 / h)
		var im := 1.0 / M1 + 1.0 / m2
		var kxx := im + ra.y * ra.y / I1 + rb.y * rb.y / i2
		var kyy := im + ra.x * ra.x / I1 + rb.x * rb.x / i2
		var kxy := -ra.x * ra.y / I1 - rb.x * rb.y / i2
		var det := kxx * kyy - kxy * kxy
		var j := Vector2(kyy * dv.x - kxy * dv.y, kxx * dv.y - kxy * dv.x) / det
		v1 += j / M1
		w1 += ra.cross(j) / I1
		v2 -= j / m2
		w2 -= rb.cross(j) / i2
		# Anschlag: Fahrerhaus gegen Ladung
		var fo := angle_difference(a1, a2)
		if absf(fo) > MAX_FOLD:
			var rel := w2 - w1 + (fo - signf(fo) * MAX_FOLD) * 6.0
			if rel * fo > 0.0:
				var l := rel / (1.0 / I1 + 1.0 / i2)
				w1 += l / I1
				w2 -= l / i2
		p1 += v1 * h
		a1 += w1 * h
		p2 += v2 * h
		a2 += w2 * h
	var hit0 := hit
	_collide()
	if hit > hit0:
		hit_v = before2
	# Nach Unfällen Zugmaschine und Auflieger sofort wieder zusammenführen
	var pull := trailer_pos() - p2
	if pull.length() > 0.04:
		p1 -= pull * 0.35
		p2 += pull * 0.5
	f1 = Vector2.from_angle(a1)
	speed = v1.dot(f1)
	var out1 := absf((v1 - Vector2(-f1.y, f1.x) * w1 * rear).dot(Vector2(-f1.y, f1.x)))
	f2 = Vector2.from_angle(a2)
	swing = (v2 - Vector2(-f2.y, f2.x) * w2 * axle).dot(Vector2(-f2.y, f2.x))
	var angle := absf(angle_difference(v1.angle(), a1)) if speed > 5.0 else 0.0
	if angle > 0.14 and not offroad and not parked:
		points += minf(angle, 0.9) * speed * dt * 20.0
	slip = clampf((maxf(out1, absf(swing)) - 0.8) / 4.0, 0.0, 1.0)
	var acc := (v1 - before) / dt
	acc_long = lerpf(acc_long, clampf(acc.dot(f1), -9, 9), 0.15)
	acc_lat = lerpf(acc_lat, clampf(acc.dot(Vector2(-f1.y, f1.x)), -9, 9), 0.15)

func _collide() -> void:
	for o: float in [front + 0.1, (front - rear) * 0.25, 0.3 - rear]:
		_circle(true, o, 1.25)
	for o: float in [pin - 1.4, lerpf(pin - 1.4, -axle - 0.8, 0.35), lerpf(pin - 1.4, -axle - 0.8, 0.7), -axle - 0.8]:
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
				var m := M1 if first else m2
				var i := I1 if first else i2
				var vn := (v + Vector2(-r.y, r.x) * w).dot(n)
				if vn < 0.0:
					var rn := r.cross(n)
					var j := -1.25 * vn / (1.0 / m + rn * rn / i)
					if -vn > hit:
						hit = -vn
						hit_z = -off if not first else -pin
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

# --- Kollision zwischen zwei LKWs -------------------------------------------

const WIDE := 1.25   # halbe Breite

## Lage und Bewegung übernehmen, für einen Stoß, den beide LKWs hier auf dem Gerät spüren
func copy_body(o: TruckSim) -> void:
	p1 = o.p1
	a1 = o.a1
	v1 = o.v1
	w1 = o.w1
	p2 = o.p2
	a2 = o.a2
	v2 = o.v2
	w2 = o.w2
	m2 = o.m2
	i2 = o.i2

## Zugmaschine und Auflieger als Strecken mit Rundung: [Ende A, Ende B]
func _bars() -> Array:
	var f1 := Vector2.from_angle(a1)
	var f2 := Vector2.from_angle(a2)
	return [[p1 + f1 * (front + 0.1), p1 + f1 * (0.3 - rear)], [p2 + f2 * (pin - 0.4), p2 - f2 * (axle + 0.6)]]

## Kleinster Abstand der Außenhaut zum anderen LKW, negativ = überlappt
func gap_to(o: TruckSim) -> float:
	var g := 999.0
	for a: Array in _bars():
		for b: Array in o._bars():
			var q := Geometry2D.get_closest_points_between_segments(a[0], a[1], b[0], b[1])
			g = minf(g, q[0].distance_to(q[1]) - 2.0 * WIDE)
	return g

## Stoß gegen den anderen LKW. Jedes Gerät bewegt nur den eigenen; das andere
## rechnet dieselbe Berührung spiegelbildlich, zusammen ergibt das den ganzen Stoß.
func collide_truck(o: TruckSim) -> void:
	if p1.distance_squared_to(o.p1) > 900.0:
		return
	var mine := _bars()
	var theirs := o._bars()
	for i in 2:
		for k in 2:
			var q := Geometry2D.get_closest_points_between_segments(mine[i][0], mine[i][1], theirs[k][0], theirs[k][1])
			var d := q[0] - q[1]
			var pen := 2.0 * WIDE - d.length()
			if pen <= 0.0:
				continue
			var mid := (p1 if i == 0 else p2) - (o.p1 if k == 0 else o.p2)
			var n := d.normalized() if d.length() > 0.05 else mid.normalized()
			var c := (q[0] + q[1]) * 0.5
			var ra := c - (p1 if i == 0 else p2)
			var rb := c - (o.p1 if k == 0 else o.p2)
			var ma := M1 if i == 0 else m2
			var ia := I1 if i == 0 else i2
			var mb := M1 if k == 0 else o.m2
			var ib := I1 if k == 0 else o.i2
			var wa := w1 if i == 0 else w2
			var wb := o.w1 if k == 0 else o.w2
			var va := (v1 if i == 0 else v2) + Vector2(-ra.y, ra.x) * wa
			var vb := (o.v1 if k == 0 else o.v2) + Vector2(-rb.y, rb.x) * wb
			var rel := va - vb
			var vn := rel.dot(n)
			var push := n * minf(pen, 0.6) * 0.35
			if i == 0:
				p1 += push
			else:
				p2 += push
			if vn >= 0.0:
				continue
			var na := ra.cross(n)
			var nb := rb.cross(n)
			var j := -1.15 * vn / (1.0 / ma + 1.0 / mb + na * na / ia + nb * nb / ib)
			var t := rel - n * vn
			var imp := n * j - t.limit_length(1.0) * j * 0.15   # etwas Reibung beim Entlangschrammen
			if -vn > bump:
				bump = -vn
				hit_v = v2
				hit_z = -ra.dot(Vector2.from_angle(a2)) if i == 1 else -pin
			if -vn * 0.7 > hit:
				hit = -vn * 0.7
				hit_v = v2
				hit_z = -ra.dot(Vector2.from_angle(a2)) if i == 1 else -pin
			if i == 0:
				v1 += imp / ma
				w1 += ra.cross(imp) / ia
			else:
				v2 += imp / ma
				w2 += ra.cross(imp) / ia
