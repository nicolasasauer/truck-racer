extends SceneTree
## Fährt alle Etappen mit dem Autopiloten, legt Sterngrenzen fest und nimmt Brenner auf.
## godot --headless --fixed-fps 60 -s tests/aufnahme.gd [-- 14 …]      (Nummern = nur diese Etappen)
var g
func _initialize() -> void:
	g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred()
## hand = schaltet von Hand und holt damit alles heraus
func drive(i: int, grip: float, drift: bool, rec := PackedFloat32Array(), hand := false) -> Array:
	g._args = {"--bot": "", "--grip": str(grip)}
	if drift: g._args["--drift"] = ""
	g.stage = -1
	g._begin(i); g._drop_foe(); g.me.sim.manual = hand
	var n := 0; var resets := 0
	while g.state != 4 and g.t_race < 400.0:
		await physics_frame
		if hand:
			var m: TruckSim = g.me.sim
			if m.speed > TruckSim.TOPS[m.gear - 1] * 0.97: m.shift(1)
			elif m.gear > 1 and m.speed < TruckSim.TOPS[m.gear - 2] * 0.9: m.shift(-1)
		if g.state == 3:
			if n % 6 == 0:
				var s = g.me.sim
				rec.append_array([s.p1.x, s.p1.y, s.a1, s.a2, s.speed, s.steer])
			n += 1
			if g.stuck > 1.5 or g.track.locate(g.me.sim.p1).y > 14.0: g._reset_truck(); resets += 1
	return [g.my_time if g.state == 4 else 999.0, g.me.load_percent(), g.me.sim.points, resets, rec]
func run() -> void:
	await physics_frame
	g.manual = false
	var out: Dictionary = Campaign.targets.duplicate()
	var only := OS.get_cmdline_user_args()
	for i in Campaign.count():
		if i == Campaign.SELBST: continue   # Gegner ist die eigene Fahrt
		if only.size() and not str(i) in only: continue
		var st: Dictionary = Campaign.stage(i)
		var a: Array = await drive(i, 5.0, false)
		var t: Array
		match st.goal:
			"zeit": t = [snappedf(a[0] * 0.98, 1), snappedf(a[0] * 1.1, 1), 0]
			"ladung": t = [97, 85, snappedf(a[0] * 1.12, 1)]
			"leer": t = [5, 35, snappedf(a[0] * 1.4, 1)]   # Zeit zum Rammen, siehe tests/loswerden.gd
			"duell":
				g.lane_bias = -2.4
				# Im Finale schaltet Brenner junior von Hand und fährt viel näher an der Grenze
				var last := i == Campaign.FINALE
				var d: Array = await drive(i, 6.2 if last else 4.3, false, PackedFloat32Array(), last)
				g.lane_bias = 0.0
				t = [snappedf(d[0] - (2.0 if last else 6.0), 1), roundf(d[0] * 100.0) / 100.0, 0]
				var f := FileAccess.open("res://ghosts/%d.bin" % i, FileAccess.WRITE)
				f.store_buffer(d[4].to_byte_array()); f.close()
			"drift":
				var d: Array = await drive(i, 5.5, true)
				t = [snappedf(d[2] * 0.8, 50), snappedf(d[2] * 0.4, 50), 0]
				a = d
		out[str(i)] = t
		print("%2d %-22s %-6s Zeit %.1f, Ladung %d %%, Drift %d, Resets %d -> %s" % [i, st.title, st.goal, a[0], a[1], a[2], a[3], str(t)])
	var f := FileAccess.open("res://ghosts/ziele.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out)); f.close()
	quit()
