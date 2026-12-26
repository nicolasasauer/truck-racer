extends SceneTree
## Fährt Drifts mit allen LKWs auf allen Belägen und prüft, dass sie beherrschbar bleiben.
class Flat extends Track:
	func locate(_p): return Vector2(0, 0)
	func height(_p): return 0.0
func _initialize() -> void:
	var bad := 0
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
