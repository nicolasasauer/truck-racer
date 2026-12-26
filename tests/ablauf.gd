extends SceneTree
## Bedient das Spiel über echte Touch-Ereignisse und prüft den Ablauf.
## godot --fixed-fps 60 --resolution 1280x720 -s tests/ablauf.gd
var g
var ok := 0
var bad := 0

func check(n: String, c: bool, info := "") -> void:
	if c: ok += 1
	else: bad += 1
	print("OK     " if c else "FEHLER ", n, "  ", info)

func wait(sec: float) -> void:
	for i in int(sec * 60): await physics_frame

func touch(i: int, p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i; e.position = p; e.pressed = down
	Input.parse_input_event(e)

func drag(i: int, p: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i; e.position = p
	Input.parse_input_event(e)

func tap(b: Control) -> void:
	var p := b.get_global_rect().get_center()
	touch(0, p, true); await wait(0.1)
	touch(0, p, false); await wait(0.15)

func find_btn(n: Node, t: String) -> Button:
	for c in n.find_children("*", "Button", true, false):
		if c.text == t and c.is_visible_in_tree(): return c
	return null

func _initialize() -> void:
	g = load("res://main.tscn").instantiate()
	root.add_child(g)
	run.call_deferred()

func run() -> void:
	RenderingServer.render_loop_enabled = false
	await wait(0.3)
	var h = g.hud
	var sm = g.me.sim
	print("Viewport ", root.get_visible_rect().size)
	await tap(find_btn(h.root, "Ton: an"))
	check("Ton aus", AudioServer.is_bus_mute(0))
	await tap(find_btn(h.root, "Ton: aus"))
	# Auswahl im Hauptmenü
	var btn := func(n: String) -> Button: return h.side.find_child(n, true, false)
	for i in Catalog.TRUCKS.size():
		await tap(btn.call("LKWWeiter"))
		check("LKW gewählt", g.me.kind == g.truck_i and h.truck_name.text == Catalog.TRUCKS[g.truck_i].name, h.truck_name.text)
	await tap(btn.call("Farbe3")); check("Farbe gewählt", g.paint_i == 3)
	for i in Catalog.MAPS.size():
		await tap(btn.call("StreckeWeiter")); await wait(0.6)
		check("Strecke geladen", g.track.map.name == h.map_name.text, h.map_name.text)
	await tap(btn.call("StreckeZurueck")); await tap(btn.call("StreckeWeiter")); await tap(btn.call("StreckeWeiter"))
	await tap(find_btn(h.root, "Solo fahren"))
	check("Sofort starten nimmt neue Strecke", g.track.map.name == Catalog.MAPS[1].name, g.track.map.name)
	g._menu(); await tap(btn.call("StreckeZurueck")); await wait(0.6)
	var vis := root.get_visible_rect()
	for b in h.root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not vis.encloses(b.get_global_rect()): check("Knopf im Bild: " + b.name, false, str(b.get_global_rect()))
	await tap(find_btn(h.root, "Solo fahren"))
	check("Solo startet Countdown", g.state == 2, str(g.state))
	touch(1, h._gas_c(), true)
	await wait(1.0)
	check("Kein Frühstart", absf(sm.speed) < 0.01)
	await wait(2.6)
	check("Gas vor Start gehalten wirkt danach", h.gas and sm.speed > 0.5, "%.1f m/s" % sm.speed)
	await wait(3.0)
	var a0: float = sm.a1
	touch(2, Vector2(200, 560), true); drag(2, Vector2(260, 560)); await wait(0.8)
	check("Zweiter Finger lenkt rechts, Gas bleibt", h.gas and h.steer > 0.4 and angle_difference(a0, sm.a1) > 0.05, "%.2f" % angle_difference(a0, sm.a1))
	drag(2, Vector2(420, 560)); await wait(0.1); drag(2, Vector2(380, 560)); await wait(0.05)
	check("Gegenlenken greift sofort", h.steer < 0.75, "%.2f" % h.steer)
	touch(2, Vector2(380, 560), false); await wait(0.05)
	check("Loslassen zentriert", h.steer == 0.0)
	drag(1, h._brake_c()); await wait(0.05)
	check("Daumen rutscht von Gas auf Bremse", h.brake and not h.gas)
	await wait(6.0)
	check("Bremse halten = rückwärts", sm.speed < -1.0, "%.1f" % sm.speed)
	touch(1, h._brake_c(), false); await wait(0.1)
	await tap(find_btn(h.root, "Pause"))
	var t0: float = g.t_race
	var p0: Vector2 = sm.p1
	await wait(1.0)
	check("Pause hält Zeit und LKW an", g.t_race == t0 and sm.p1 == p0)
	await tap(find_btn(h.root, "Weiter"))
	await wait(0.5)
	check("Weiter läuft", g.t_race > t0 and not h.gas and not h.brake)
	# Abseits: Abkürzung quer übers Feld
	var pr: float = g.progress
	sm.place(g.track.point_at(1500), g.track.dir_at(1500).angle()); await wait(0.5)
	check("Abkürzung zählt nicht", absf(g.progress - pr) < 5.0 and h.hint_l.text.begins_with("Abk"), h.hint_l.text)
	await tap(find_btn(h.root, "Auf die Strecke"))
	check("Zurücksetzen zur letzten gültigen Stelle", g.track.locate(sm.p1).y < 1.0 and absf(g.track.locate(sm.p1).x - fposmod(pr, g.track.length)) < 12.0)
	# Falsche Richtung
	sm.place(sm.p1, sm.a1 + PI); touch(1, h._gas_c(), true); await wait(3.0)
	check("Falsche Richtung erkannt", h.hint_l.text == "Falsche Richtung", h.hint_l.text)
	touch(1, h._gas_c(), false)
	# Unfälle: 60-mal schnell in Wald fahren
	var rng := RandomNumberGenerator.new(); rng.seed = 1
	var keys: Array = g.track.solids.keys()
	var worst := 0.0; var fin := true; var gap := 0.0
	for i in 60:
		var o: Vector3 = g.track.solids[keys[rng.randi() % keys.size()]][0]
		var dir := rng.randf() * TAU
		var f := Vector2.from_angle(dir)
		sm.place(Vector2(o.x, o.y) - f * 14.0, dir)
		sm.v1 = f * 25.0; sm.v2 = f * 25.0
		for k in 90:
			sm.step(1.0 / 60.0, 1.0, 0.0, rng.randf_range(-1, 1))
			worst = maxf(worst, maxf(sm.v1.length(), sm.v2.length()))
			gap = maxf(gap, sm.p2.distance_to(sm.trailer_pos()))
			fin = fin and sm.p1.is_finite() and sm.p2.is_finite()
	check("60 Unfälle stabil", fin and worst < 40.0 and gap < 0.8, "max %.0f m/s, Kupplung max %.2f m auseinander" % [worst, gap])
	g._reset_truck(); await wait(0.2)
	# Rand der Welt
	sm.place(Vector2(-430, -340), PI); await wait(0.2)
	check("Weltrand setzt zurück", g.track.inside(sm.p1))
	# Strecke frei von Hindernissen?
	var block := 0
	for list in g.track.solids.values():
		for o: Vector3 in list:
			if g.track.locate(Vector2(o.x, o.y)).y - o.z < 6.0: block += 1
	check("Kein Hindernis auf der Fahrbahn", block == 0, str(block))
	# Zurück-Taste
	g._begin(); await wait(4.0)
	g._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST); check("Zurück-Taste pausiert", g.paused)
	await tap(find_btn(h.root, "Zum Menü")); check("Menü", g.state == 0)
	# Netzwerkfehler
	await tap(find_btn(h.root, "Zu zweit")); await tap(find_btn(h.root, "Spiel beitreten"))
	h.ip_edit.text = "abc"; await tap(find_btn(h.root, "Verbinden"))
	check("Ungültige IP gemeldet", "gültige" in h.lobby_l.text, h.lobby_l.text)
	await tap(find_btn(h.root, "Zurück"))
	await tap(find_btn(h.root, "Zu zweit")); await tap(find_btn(h.root, "Spiel eröffnen")); await tap(find_btn(h.root, "Zurück"))
	await tap(find_btn(h.root, "Zu zweit")); await tap(find_btn(h.root, "Spiel eröffnen"))
	check("Erneut eröffnen klappt", "Warte" in h.lobby_l.text, h.lobby_l.text.replace("\n", " "))
	var cf := ConfigFile.new(); cf.load("user://bestzeit.cfg")
	check("Auswahl gespeichert", cf.get_value("wahl", "lkw") == g.truck_i and cf.get_value("wahl", "farbe") == 3)
	print("ERGEBNIS %d ok, %d Fehler" % [ok, bad])
	quit(bad)
