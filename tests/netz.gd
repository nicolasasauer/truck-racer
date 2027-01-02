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
	if "--funk" in OS.get_cmdline_user_args():   # kein WLAN, nur nachgebildetes Bluetooth
		g.net.bt = load("res://tests/funk.gd").new()
		g.net.no_lan = true
	run.call_deferred()
func to_end(d: float) -> void:
	var s: float = g.track.length - d
	g.me.sim.place(g.track.point_at(s), g.track.dir_at(s).angle())
	g.last_s = s; g.progress = s
func run() -> void:
	g._args["--bot"] = ""
	g.bump_pref = role == "host" and not "--geist" in OS.get_cmdline_user_args()
	g.truck_i = 1 if role == "host" else 2
	g.paint_i = 1
	g.map_i = 1 if role == "host" else 2   # Strecke des Gastgebers muss gewinnen
	g._load_map(g.map_i)
	g._show_choice()
	await wait(0.5)
	if role == "host": g._host()
	elif "--qr" in OS.get_cmdline_user_args():   # Bild eines Codes mit einer toten und einer richtigen Adresse
		g.hud.scan.emit()
		var m := QR.encode(QR.pack(5, PackedStringArray(["192.0.2.1", "127.0.0.1"])))
		var im := Image.create(560, 420, false, Image.FORMAT_L8); im.fill(Color(0.8, 0.8, 0.8))
		for y in 210: for x in 210: if m[(y / 10) * 21 + x / 10]: im.set_pixel(x + 150, y + 90, Color.BLACK)
		g.scanner._feed = CameraFeed.new(); g.scanner._wait = 99.0
		g.scanner.scan(im)
	elif "--alt" in OS.get_cmdline_user_args():
		g._search(); g.net._udp.close(); g.net._udp = PacketPeerUDP.new(); g.net._udp.bind(0)
		g.net._udp.set_dest_address("127.0.0.1", 47111)
		var fake := PacketPeerUDP.new(); fake.bind(0); fake.set_dest_address("127.0.0.1", g.net._udp.get_local_port())
		fake.put_packet("HOLZLASTER!3".to_utf8_buffer())
		check("Andere Version wird gemeldet", await until(func(): return "anderer Version" in g.hud.lobby_l.text, 3), g.hud.lobby_l.text)
		quit(bad); return
	else: g._search()
	check("Gefunden und verbunden", await until(func(): return g.net.active, 16))
	check("Gegner-LKW und Strecke übernommen", await until(func(): return g.rival != null, 5) and g.rival.kind == (2 if role == "host" else 1) and g.track.map.id == "canyon")
	check("Gleiche Farbe wird unterscheidbar", g.rival_paint != Catalog.PAINTS[1])
	if "--rempeln" in OS.get_cmdline_user_args() or "--geist" in OS.get_cmdline_user_args():
		var an := "--rempeln" in OS.get_cmdline_user_args()
		check("Einstellung des Gastgebers gilt", g.bump == an)
		g._args["--mitte"] = ""; g._args["--grip"] = "6.0" if role == "gast" else "1.3"
		if role == "host": await wait(1.0); g.net.send_start()
		await until(func(): return g.state == 3, 9)
		var s0: float = 250.0 if role == "host" else 215.0   # Gast fährt schneller von hinten auf
		var d: Vector2 = g.track.dir_at(s0)
		g.me.sim.place(g.track.point_at(s0), d.angle()); g.last_s = s0; g.progress = s0
		if role == "gast": g.me.sim.v1 = d * 20.0; g.me.sim.v2 = d * 20.0
		await wait(0.3)
		var low := 99.0; var hits := 0; var inn := 0; var n := 0; var top := 0.0; var fold := 0.0
		var end := Time.get_ticks_msec() + 30000
		while Time.get_ticks_msec() < end:
			await physics_frame
			if g.rival == null: break   # der andere ist schon fertig
			var gp: float = g.me.sim.gap_to(g.rival.sim)
			low = minf(low, gp); n += 1
			if gp < 0.0: hits += 1
			if gp < -0.7: inn += 1
			top = maxf(top, g.me.sim.v1.length()); fold = maxf(fold, absf(g.me.sim.fold()))
		var info := "%d von %d Schritten Kontakt, tiefste Überlappung %.2f m, %d tief, max %.0f km/h, Strecke %.0f m" % [hits, n, -low, inn, top * 3.6, g.progress]
		if an: check("LKWs prallen aufeinander und bleiben getrennt", hits > 0 and inn < n * 0.02 and top < 40.0 and g.progress > 200.0, info)
		else: check("Ohne Kollision fährt man hindurch", inn > 20, info)
		if an: check("Rammen kostet Ladung, beide sehen es", g.me.load_left < g.me.load_max and (g.rival == null or g.rival.load_left < g.rival.load_max), "ich %d von %d" % [g.me.load_left, g.me.load_max])
		quit(bad); return
	var kamp := "--kampagne" in OS.get_cmdline_user_args()
	if kamp:
		g.stars.fill(0)
		if role == "host":
			await wait(0.5); g._campaign(); await wait(0.5); g._brief(5); await wait(1.5); g.hud.go_stage.emit()
		else:
			check("Gast sieht Besprechung", await until(func(): return g.hud.panels["brief"].visible, 6) and not g.hud.brief_go.visible, g.hud.brief_t.text)
		check("Etappe startet bei beiden", await until(func(): return g.state == 3 and g.stage == 5, 9) and g.foe != null and g.rival.kind == 1 and g.me.kind == 1)
		await wait(3.0); to_end(50.0 if role == "host" else 120.0)
		g.t_race = 140.0 if role == "host" else 150.0
		check("Teamergebnis", await until(func(): return g.hud.res_star_n > 0, 40), "%d Sterne | %s" % [g.hud.res_star_n, g.hud.res_l.text.replace("\n", " | ")])
		check("Sterne bei beiden gespeichert", g.stars[5] == g.hud.res_star_n and g.stars[5] >= 1)
		await wait(2.0); quit(bad); return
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
	# Ladungsverlust muss beim anderen ankommen
	if role == "host": g.me.lose(4)
	else: check("Verlorene Ladung beim Gegner sichtbar", await until(func(): return g.rival.load_left <= 6 and g.cargo.items.size() >= 12, 6), "%d Teile" % g.cargo.items.size())
	await wait(1.5)
	to_end(60.0 if role == "host" else 160.0)
	check("Ziel erreicht", await until(func(): return g.state == 4, 40), g.hud.fmt(g.my_time))
	check("Gegnerzeit da", await until(func(): return g.rival_time > 0.0, 40))
	await wait(0.5)
	check("Ergebnis", g.hud.res_t.text == ("Gewonnen!" if role == "host" else "Verloren"), g.hud.res_t.text + " | " + g.hud.res_l.text.replace("\n", " | "))
	check("Beide dürfen Revanche starten", g.hud.res_again.visible)
	if role == "host": g.hud.again.emit()
	check("Revanche startet", await until(func(): return g.state == 3, 9) and g.rival_time == 0.0)
	if role == "gast":
		await wait(1.5); g._menu(); await wait(0.5)
	else:
		check("Abbruch erkannt", await until(func(): return not g.net.active, 12) and g.net.hosting(), g.hud.note_l.text)
	quit(bad)
