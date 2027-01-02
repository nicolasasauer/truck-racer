extends SceneTree
## Zusatzetappe „leer“: Ein einfacher Rüpel rammt Bäume, bis wenig Ladung übrig ist, und fährt dann
## ins Ziel. Zeigt, ob 3 Sterne im Zeitlimit zu schaffen sind.
## godot --headless --fixed-fps 60 -s tests/loswerden.gd      (Exitcode = Zahl der Fehler)
const I := 15
var g
var bad := 0
func check(n: String, c: bool, info := "") -> void:
	if not c: bad += 1
	print("%s %s  %s" % ["OK    " if c else "FEHLER", n, info])
func _initialize() -> void:
	g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred()
## Lenkung zum nächsten Hindernis vor dem LKW, NAN wenn keins da ist
func aim(sm: TruckSim) -> float:
	var f := Vector2.from_angle(sm.a1); var best := 1e9; var st := NAN
	for c in g.track.solids.values():
		for o: Vector3 in c:
			var d := Vector2(o.x, o.y) - sm.p1
			var w := f.angle_to(d)
			if d.length() > 9.0 and d.length() < 70.0 and absf(w) < 0.5 and d.length() * (1.0 + absf(w) * 3.0) < best:
				best = d.length() * (1.0 + absf(w) * 3.0); st = clampf(w * 3.0, -1, 1)
	return st
## ram = bei wie viel Prozent Ladung Schluss ist mit Rammen
func drive(ram: float) -> Array:
	g._args = {"--bot": "", "--grip": "5.0"}
	g.stage = -1; g._begin(I)
	var back := 0; var t_ram := 0.0; var resets := 0
	while g.state != 4 and g.t_race < 400.0:
		await physics_frame
		if g.state != 3: continue
		var sm: TruckSim = g.me.sim
		if g.me.load_percent() > ram:
			t_ram = g.t_race
			g._args.erase("--bot"); g.hud.drift = false
			# nach jedem Aufprall 2 s zurück, dann mindestens 2 s Anlauf
			if back > -120: back -= 1
			elif absf(sm.speed) < 1.0 and g.t_race > 2.0: back = 120
			var st := aim(sm)
			g.hud.gas = back <= 0; g.hud.brake = back > 0
			g.hud.steer = 0.0 if back > 0 else (st if not is_nan(st) else g._bot().z)
		else:
			g.hud.gas = false; g.hud.brake = false; g.hud.steer = 0.0; g._args["--bot"] = ""
			if g.stuck > 1.5 or g.track.locate(sm.p1).y > 14.0: g._reset_truck(); resets += 1
	g._args["--bot"] = ""
	return [g.my_time, g.end_load, t_ram, resets, Campaign.stars(I, g.my_time, g.end_load, 0.0)]
func run() -> void:
	await physics_frame
	g.manual = false
	var t: Array = Campaign.targets[str(I)]
	check("Volle Ladung gibt nur 1 Stern", Campaign.stars(I, 150.0, 100.0, 0.0) == 1)
	check("Wenig Ladung gibt 2, fast keine 3 Sterne", Campaign.stars(I, 150.0, t[1], 0.0) == 2 and Campaign.stars(I, 150.0, t[0], 0.0) == 3)
	check("Über dem Zeitlimit nur 1 Stern", Campaign.stars(I, t[2] + 1.0, 0.0, 0.0) == 1)
	RenderingServer.render_loop_enabled = false
	var a: Array = await drive(float(t[0]))
	check("Mit Rammen sind 3 Sterne zu schaffen", a[4] == 3, "Zeit %.1f s von %.0f, Ladung %d %%, leer nach %.1f s, zurückgesetzt %d×" % [a[0], t[2], a[1], a[2], a[3]])
	quit(bad)
