extends SceneTree
## Misst alle LKWs und prüft alle Strecken (Kurvenradius, Abstand, Steigung).
class Flat extends Track:
	func locate(_p): return Vector2(0, 0)
	func height(_p): return 0.0
func _initialize() -> void:
	var fl := Flat.new(); fl.grip = 0.95
	for t in Catalog.TRUCKS:
		var s := TruckSim.new(); s.track = fl; s.configure(t); s.place(Vector2.ZERO, 0)
		var t60 := 0.0
		var t80 := 0.0
		for i in 60 * 90:
			s.step(1 / 60.0, 1, 0, 0)
			if t80 == 0.0 and s.speed > 80 / 3.6: t80 = i / 60.0
			if t60 == 0.0 and s.speed > 60 / 3.6: t60 = i / 60.0
		var top := s.speed * 3.6
		# größte Querbeschleunigung bei 54 km/h ohne Ausbrechen
		var lat := 0.0
		for st in range(10, 101, 2):
			var q := TruckSim.new(); q.track = fl; q.configure(t); q.place(Vector2.ZERO, 0); q.v1 = Vector2(15, 0); q.v2 = q.v1; q.speed = 15
			var bad := false; var w := 0.0; var n := 0
			for i in 150:
				q.step(1 / 60.0, clampf(15.5 - q.speed, 0, 1), 0, st / 100.0)
				if q.slip > 0.45 or absf(q.fold()) > 0.7: bad = true
				if i > 90: w += absf(q.w1) * q.speed; n += 1
			if bad: break
			lat = maxf(lat, w / n)
		var r := TruckSim.new(); r.track = fl; r.configure(t); r.place(Vector2.ZERO, 0)
		for i in 600: r.step(1 / 60.0, clampf(4.0 - r.speed, 0, 1), 0, 1)
		print("%-11s 0-60 %.1f s, 0-80 %.1f s, Spitze %.0f km/h, Quer %.1f m/s2, Wenderadius %.1f m" % [t.name, t60, t80, top, lat, r.speed / absf(r.w1)])
	for m in Catalog.MAPS:
		var tr := Track.new(); root.add_child(tr)
		var t0 := Time.get_ticks_msec(); tr.build(m); t0 = Time.get_ticks_msec() - t0
		var minr := 999.0; var at := Vector2.ZERO; var minsep := 999.0; var sep_at := Vector2.ZERO; var grad := 0.0; var block := 0
		var n := tr.pts.size()
		for i in n:
			var a := absf(tr.dir_at(i * tr.seg - 6).angle_to(tr.dir_at(i * tr.seg + 6)))
			if 12.0 / maxf(a, 0.01) < minr: minr = 12.0 / maxf(a, 0.01); at = tr.pts[i]
			grad = maxf(grad, absf(tr.height(tr.pts[(i + 5) % n]) - tr.height(tr.pts[i])) / 10.0)
			for j in range(i + 40, n, 3):
				if n - (j - i) > 40 and tr.pts[i].distance_to(tr.pts[j]) < minsep: minsep = tr.pts[i].distance_to(tr.pts[j]); sep_at = tr.pts[i]
		for l in tr.solids.values():
			for o: Vector3 in l:
				if tr.locate(Vector2(o.x, o.y)).y - o.z < 6.0: block += 1
		print("%-13s %.0f m, engster Radius %.0f m bei %s, engster Abstand %.0f m bei %s, max. Steigung %.0f %%, Hindernisse auf Fahrbahn %d, Aufbau %d ms" % [m.name, tr.length, minr, at.round(), minsep, sep_at.round(), grad * 100, block, t0])
	quit()
