extends SceneTree
## Fährt Drifts mit allen LKWs auf allen Belägen und prüft, dass sie beherrschbar bleiben.
class Flat extends Track:
	func locate(_p): return Vector2(0, 0)
	func height(_p): return 0.0
func sim(t: Dictionary, grip: float, v: float) -> TruckSim:
	var tr := Flat.new(); tr.grip = grip
	var s := TruckSim.new(); s.track = tr; s.configure(t); s.place(Vector2.ZERO, 0)
	s.v1 = Vector2(v, 0); s.v2 = s.v1; s.speed = v
	return s
## Fährt eine Kurve um deg Grad: [Sekunden, km/h am Ende, höchstes Tempo]
func corner(t: Dictionary, grip: float, st: float, deg: float, drift: bool) -> Array:
	var s := sim(t, grip, 19.0); var a := 0.0; var sum := 0.0; var i := 0; var top := 0.0
	while sum < deg and i < 900:
		s.drift = drift; s.step(1 / 60.0, 1, 0, st); i += 1
		sum += rad_to_deg(angle_difference(a, s.v1.angle())); a = s.v1.angle(); top = maxf(top, s.v1.length())
	return [i / 60.0, s.v1.length() * 3.6, top * 3.6]
## Tempo mit Vollgas geradeaus nach sec Sekunden: schneller darf auch ein Drift nie sein
func straight(t: Dictionary, grip: float, sec: float) -> float:
	var s := sim(t, grip, 19.0)
	for i in int(sec * 60.0): s.step(1 / 60.0, 1, 0, 0)
	return s.speed * 3.6
## Der Drift-Knopf ist kein Turbo: geradeaus bringt er nichts, in engen Kurven schon.
func speed_check() -> int:
	var bad := 0
	for t in Catalog.TRUCKS:
		var top := []; var line := []
		for d in [false, true]:
			var s := sim(t, 0.95, 0.0)
			for i in 2400:
				s.drift = d; s.step(1 / 60.0, 1, 0, 0)
			top.append(s.speed * 3.6)
			var w := sim(t, 0.95, 19.0); var fast := 0.0   # Schlangenlinie mit Vollgas
			for i in 1800:
				w.drift = d; w.step(1 / 60.0, 1, 0, 0.6 * signf(sin(i * 0.05))); fast = maxf(fast, w.v1.length() * 3.6)
			line.append(fast)
		var ok: bool = top[1] < top[0] + 0.5 and line[1] < top[0] + 0.5
		for grip in [0.95, 0.68]:
			var g := corner(t, grip, 1.0, 120.0, false); var q := corner(t, grip, 1.0, 120.0, true)
			var wide := corner(t, grip, 0.25, 40.0, true); var wide_g := corner(t, grip, 0.25, 40.0, false)
			# Schneller herum als mit Gas, außer Gas endet in einem Dreher bis zum Stillstand
			ok = ok and (q[0] < g[0] or g[1] < 15.0) and q[2] < straight(t, grip, q[0]) + 0.5 and wide[2] < straight(t, grip, wide[0]) + 0.5
			print("  Halt %.2f Kehre 120°: Gas %.1f s (%.0f km/h), Drift %.1f s (%.0f km/h), weite Kurve am Ende %.0f / %.0f km/h" % [grip, g[0], g[1], q[0], q[1], wide_g[1], wide[1]])
		if not ok: bad += 1
		print("%s %-10s Spitze Gas %.0f, mit Drift-Knopf %.0f, Schlangenlinie quer %.0f km/h" % ["OK    " if ok else "FEHLER", t.name, top[0], top[1], line[1]])
	return bad
func _initialize() -> void:
	var bad := speed_check()
	for g in [0.95, 0.9, 0.68]:
		for t in Catalog.TRUCKS:
			for st in [0.5, 1.0]:
				var tr := Flat.new(); tr.grip = g
				var s := TruckSim.new(); s.track = tr; s.configure(t); s.place(Vector2.ZERO, 0)
				s.v1 = Vector2(19, 0); s.v2 = s.v1; s.speed = 19
				var beta := 0.0; var sw := 0.0; var fo := 0.0
				for i in 150:   # 2,5 s Drift mit Gas
					s.drift = true; s.step(1 / 60.0, 1, 0, st)
					beta = maxf(beta, absf(angle_difference(s.v1.angle(), s.a1))); sw = maxf(sw, absf(s.swing)); fo = maxf(fo, absf(s.fold()))
				var v := s.speed * 3.6; var turn := rad_to_deg(s.a1)
				s.drift = false
				for i in 90: s.step(1 / 60.0, 0.6, 0, clampf(-angle_difference(s.v1.angle(), s.a1) * 2.0, -1, 1))
				var rest := rad_to_deg(absf(angle_difference(s.v1.angle(), s.a1)))
				var ok := beta < 1.0 and fo < 1.2 and rest < 12.0 and v > 25.0
				if not ok: bad += 1
				print("%s Halt %.2f %-10s Lenkung %.1f: Driftwinkel %.0f°, Hänger quer %.1f m/s, Knick %.0f°, danach %.0f km/h, gedreht %.0f°, nach Fangen %.0f°" % ["OK    " if ok else "FEHLER", g, t.name, st, rad_to_deg(beta), sw, rad_to_deg(fo), v, turn, rest])
	print("Drift-Fehler: ", bad)
	quit(bad)
