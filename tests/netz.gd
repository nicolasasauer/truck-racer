extends SceneTree
## Zwei Instanzen starten: ... -s tests/netz.gd -- --rolle=host   und   -- --rolle=gast
var g
var role := ""
var bad := 0
func check(n: String, c: bool, info := "") -> void:
	if not c: bad += 1
	print("[%s] %s %s  %s" % [role, "OK    " if c else "FEHLER", n, info])
func wait(sec: float) -> void:
	var t := Time.get_ticks_msec() + int(sec * 1000)
	while Time.get_ticks_msec() < t: await process_frame
func until(c: Callable, sec: float) -> bool:
	var t := Time.get_ticks_msec() + int(sec * 1000)
	while Time.get_ticks_msec() < t:
		if c.call(): return true
		await process_frame
	return false
func _initialize() -> void:
	role = OS.get_cmdline_user_args()[0].get_slice("=", 1)
	Engine.max_fps = 60
	g = load("res://main.tscn").instantiate()
	root.add_child(g)
	run.call_deferred()
func to_end(d: float) -> void:
	var s: float = g.track.length - d
	g.me.sim.place(g.track.point_at(s), g.track.dir_at(s).angle())
	g.last_s = s; g.progress = s
func run() -> void:
	g._args["--bot"] = ""
	g.truck_i = 1 if role == "host" else 2
	g.paint_i = 1
	g.map_i = 1 if role == "host" else 2   # Strecke des Gastgebers muss gewinnen
	g._load_map(g.map_i)
	g._show_choice()
	await wait(0.5)
	if role == "host": g._host()
	else: g._search()
	check("Gefunden und verbunden", await until(func(): return g.net.active, 12))
	check("Gegner-LKW und Strecke übernommen", await until(func(): return g.rival != null, 5) and g.rival.kind == (2 if role == "host" else 1) and g.track.map.id == "canyon")
	check("Gleiche Farbe wird unterscheidbar", g.rival_paint != Catalog.PAINTS[1])
	if role == "host":
		await wait(1.0); g.net.send_start()
	if "--schlecht" in OS.get_cmdline_user_args():   # 80±40 ms, 8 % Verlust
		for c in g.net.state_in.get_connections(): g.net.state_in.disconnect(c.callable)
		var seq := [0, 0]
		g.net.state_in.connect(func(st):
			seq[0] += 1
			var me: int = seq[0]
			if randf() < 0.08: return
			await create_timer(randf_range(0.04, 0.12)).timeout
			if me > seq[1]:
				seq[1] = me
				if g.rival: g.rival.push_state(st))
	check("Rennen startet", await until(func(): return g.state == 3, 9))
	# Laufruhe des Gegners: Beschleunigung der angezeigten Position
	await wait(4.0)
	var last: Vector2 = g.rival.sim.p1; var lv := 0.0; var jerks := 0; var n := 0; var mx := 0.0; var back := 0
	var tl := Time.get_ticks_usec()
	var far := 0.0
	var hick := "--ruckler" in OS.get_cmdline_user_args()
	while n < 500:
		await process_frame
		if hick and n % 40 == 20: OS.delay_msec(200)   # Bildaussetzer
		var b = g.rival._buf[-1]
		far = maxf(far, Vector2(b[1], b[2]).distance_to(g.rival.sim.p1))
		var now := Time.get_ticks_usec(); var dt := (now - tl) / 1e6; tl = now
		var p: Vector2 = g.rival.sim.p1
		var dv: float = (p - last).dot(Vector2.from_angle(g.rival.sim.a1)) / maxf(dt, 0.004)
		if n > 5:
			if absf(dv - g.rival.sim.speed) > 6.0: jerks += 1
			if dv < -1.0: back += 1
			mx = maxf(mx, absf(dv - g.rival.sim.speed))
		last = p; n += 1
	check("Gegner nie weit weg von echter Position", far < 16.0, "max. %.1f m" % far)
	if not hick: check("Gegner fährt flüssig", jerks < 25 and back < 5, "%d/500 unruhige Bilder, %d rückwärts, max. Abweichung %.1f m/s" % [jerks, back, mx])
	to_end(60.0 if role == "host" else 160.0)
	check("Ziel erreicht", await until(func(): return g.state == 4, 40), g.hud.fmt(g.my_time))
	check("Gegnerzeit da", await until(func(): return g.rival_time > 0.0, 40))
	await wait(0.5)
	check("Ergebnis", g.hud.res_t.text == ("Gewonnen!" if role == "host" else "Verloren"), g.hud.res_t.text + " | " + g.hud.res_l.text.replace("\n", " | "))
	check("Nur Gastgeber startet Revanche", g.hud.res_again.visible == (role == "host"))
	if role == "host": g.hud.again.emit()
	check("Revanche startet", await until(func(): return g.state == 3, 9) and g.rival_time == 0.0)
	if role == "gast":
		await wait(1.5); g._menu(); await wait(0.5)
	else:
		check("Abbruch erkannt", await until(func(): return g.state == 0, 12) and "nicht mehr" in g.hud.note_l.text, g.hud.note_l.text)
	quit(bad)
