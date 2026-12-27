extends SceneTree
## Vergleicht alle LKWs auf allen Strecken. Der Autopilot tastet sich bei jedem LKW an
## die Haftgrenze heran, gezählt wird die beste Runde, die auf der Straße bleibt.
## godot --headless -s tests/balance.gd [-- --ladung=0.5]
var cargo := 1.0
func lap(tr: Track, t: Dictionary, lim: float, manual := false) -> Array:
	var s := TruckSim.new(); s.track = tr; s.configure(t); s.set_cargo(cargo)
	s.place(tr.point_at(-14.0), tr.dir_at(-14.0).angle())
	var last := fposmod(-14.0, tr.length); var prog := -14.0; var top := 0.0; var full := 0; var n := 0; var out := 0
	while n < 60 * 300:
		n += 1
		var loc := tr.locate(s.p1)
		if loc.x < 0.0 or loc.y > 9.0: return []
		if loc.y > 6.0: out += 1
		if out > 45 or absf(s.fold()) > 1.2: return []
		var ds := fposmod(loc.x - last + tr.length * 0.5, tr.length) - tr.length * 0.5
		if absf(ds) < 25.0: prog += ds; last = loc.x
		if prog >= tr.length: return [n / 60.0, top * 3.6, 100.0 * full / n]
		var look := 7.0 + maxf(s.speed, 0.0) * 0.75
		var to := tr.point_at(loc.x + look) - s.p1
		var ang := angle_difference(s.a1, to.angle())
		var want := atan(2.0 * 3.8 * sin(ang) / to.length()) * 1.5 * (s.front + s.rear) / 3.8
		var vmax := 60.0
		for k in range(1, 13):
			var a := loc.x + k * 8.0
			var c := absf(angle_difference(tr.dir_at(a - 6.0).angle(), tr.dir_at(a + 6.0).angle())) / 12.0
			vmax = minf(vmax, sqrt(lim * tr.grip / 0.95 / maxf(c, 0.002) + 2.0 * 3.4 * tr.grip / 0.95 * maxf(k * 8.0 - 8.0, 0.0)))
		var over := s.speed - vmax
		if over < -1.0: full += 1
		top = maxf(top, s.speed)
		s.step(1 / 60.0, clampf(-over, 0, 1), clampf(over * 0.4, 0, 1), clampf(want / s.max_steer(), -1, 1))
	return []
func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ladung="): cargo = float(a.get_slice("=", 1))
	var sums := {}
	for m in Catalog.MAPS:
		var tr := Track.new(); root.add_child(tr); tr.build(m); tr.solids.clear()
		var line := []
		for t in Catalog.TRUCKS:
			var best := []; var at := 0.0
			for i in 24:
				var lim := 1.6 + i * 0.35
				var r := lap(tr, t, lim)
				if r.size() and (best.is_empty() or r[0] < best[0]): best = r; at = lim
			line.append([t.name, best, at])
		var quick := 1e9
		for l in line: if l[1].size(): quick = minf(quick, l[1][0])
		print("== ", m.name)
		for l in line:
			if l[1].is_empty(): print("  %-11s schafft es nicht" % l[0]); continue
			print("  %-11s %6.1f s  (+%.1f)  Spitze %3.0f km/h  Vollgasanteil %2.0f %%  Kurvengrenze %.1f" % [l[0], l[1][0], l[1][0] - quick, l[1][1], l[1][2], l[2]])
			sums[l[0]] = sums.get(l[0], 0.0) + l[1][0]
	print("Summe: ", sums)
	quit()
