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
	if DisplayServer.get_name() == "headless": root.size = Vector2i(1280, 720)  # ohne Bildschirm (CI)
	await wait(0.3)
	var h = g.hud
	var sm = g.me.sim
	print("Viewport ", root.get_visible_rect().size)
	await tap(find_btn(h.root, "Ton: an"))
	check("Ton aus", AudioServer.is_bus_mute(0))
	await tap(find_btn(h.root, "Ton: aus"))
	# Spielername: freiwillig, wird bereinigt, Tasten für den Browser
	var vorher: String = g.net.names.mine
	check("Name bereinigt", Rufname.clean("  Förster\n  Fritz🚚 [b]lang lang") == "Förster Frit", Rufname.clean("  Förster\n  Fritz🚚 [b]lang lang"))
	check("Name ohne lesbare Zeichen ist keiner", Rufname.clean(" \u202e🚚 ") == "")
	h.set_process_input(true)   # wie am Handy
	h.web = true; h.keys = false; h.show_name(""); h.show_online(""); await wait(0.1)
	await tap(find_btn(h.root, "Name eingeben")); await wait(0.05)
	for z in ["J", "O", "-", "Ä"]: await tap(h.name_pad.find_child("Taste" + z, true, false))
	check("Name getippt", h.name_edit.text == "Jo-Ä", h.name_edit.text)
	for p in [h.name_pad, h.panels["name"]]: check("Namenskarte im Bild", root.get_visible_rect().encloses(p.get_global_rect()), str(p.get_global_rect()))
	check("Namenskarten überlappen nicht", not h.name_pad.get_global_rect().intersects(h.panels["name"].get_global_rect()))
	# Echte Tastatur am Tablet: schreibt ohne Antippen des Felds hinten weiter, die Tasten im Bild weichen
	var ev := InputEventKey.new(); ev.keycode = KEY_X; ev.unicode = 120; ev.pressed = true
	Input.parse_input_event(ev); await wait(0.1)
	check("Echte Tastatur schreibt weiter, Bildschirmtasten weg", h.name_edit.text == "Jo-Äx" and not h.name_pad.visible, h.name_edit.text)
	ev = ev.duplicate(); ev.pressed = false; Input.parse_input_event(ev)
	h.name_edit.text = "Jo-Ä"
	await tap(find_btn(h.root, "Fertig"))
	check("Nach Berührung wieder Bildschirmtasten", h.code_pad.visible)
	check("Name übernommen, zurück bei Online", g.net.names.mine == "Jo-Ä" and h.panels["online"].visible and find_btn(h.root, "Name: Jo-Ä") != null)
	h.rename.emit(vorher); h.web = false; g._menu(); await wait(0.05)
	h.keys = false   # Touch-Bedienung testen
	g.truck_i = 0; g.map_i = 0; g.manual = false; h.show_gearbox(false); g._load_map(0); g._show_choice()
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
	g._reset_truck(); sm.v1 = Vector2.from_angle(sm.a1) * 20.0; sm.v2 = sm.v1; sm.speed = 20.0
	touch(2, Vector2(200, 560), true); await wait(0.05); drag(2, Vector2(290, 560))
	touch(1, h._drift_c(), true); await wait(0.1)
	check("Drift-Knopf gibt Gas und driftet", h.drift and h.gas and sm.loose > 0.0)
	var sw := 0.0
	for i in 110:
		await physics_frame
		sw = maxf(sw, absf(sm.swing))
	check("Anhänger schwenkt aus", sw > 5.0, "%.1f m/s quer" % sw)
	check("Driften allein kostet keine Ladung", g.me.load_left == g.me.load_max, "%d %%" % g.me.load_percent())
	touch(1, h._drift_c(), false); touch(2, Vector2(290, 560), false); g._reset_truck(); await wait(0.1)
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
	g.resets = 0; g.penalty = 0.0; h.show_penalty(3)
	await tap(find_btn(h.root, "Auf die Strecke +3 s"))
	check("Erste Strafe 3 s", g.penalty == 3.0 and g.resets == 1)
	g._reset_truck(); g._reset_truck()
	check("Strafe steigt: 3 + 5 + 7", g.penalty == 15.0 and h.reset_b.text.ends_with("+9 s"), h.reset_b.text)
	check("Zurücksetzen zur letzten gültigen Stelle", g.track.locate(sm.p1).y < 1.0 and absf(g.track.locate(sm.p1).x - fposmod(pr, g.track.length)) < 12.5)
	# Unfälle: Jeder LKW verliert Ladung nur bei hartem Aufprall
	for k in Catalog.TRUCKS.size():
		g.me.set_model(k, Color.RED); g.me.refill()
		var full: int = g.me.load_max
		for v: float in [2.0, 9.0, 22.0]:
			g.me.refill(); g.cargo.clear()
			var o := Vector3.ZERO
			for l in g.track.solids.values():
				for q: Vector3 in l:
					if q.z > 0.4 and g.track.inside(Vector2(q.x, q.y)): o = q
			var f := Vector2.from_angle(0.7)
			sm.place(Vector2(o.x, o.y) - f * (sm.front + 2.5), 0.7); sm.v1 = f * v; sm.v2 = sm.v1; sm.speed = v
			for i in 50: await physics_frame
			var gone: int = full - g.me.load_left
			check("%s mit %d km/h gegen Baum" % [Catalog.TRUCKS[k].name, v * 3.6], gone == 0 if v < 3.0 else (gone > 0 and g.cargo.items.size() > 0), "%d von %d weg" % [gone, full])
	g.me.set_model(g.truck_i, Catalog.PAINTS[g.paint_i])
	g._reset_truck(); await wait(0.1)
	# Vibration: Rasten am Lenkregler
	var hk = g.haptik
	var got: Array = []
	var pull := func(xs: Array) -> Array:
		got.clear()
		for x: float in xs:
			drag(5, Vector2(200 + x * 125, 600)); await physics_frame; await physics_frame
		return got.duplicate()
	h.notch.connect(func(k: int) -> void: got.append(k))
	touch(5, Vector2(200, 600), true); await wait(0.05)
	check("Rasten beim Lenken", await pull.call([0.1, 0.2, 0.26, 0.3, 0.45, 0.52, 0.7, 0.8, 0.95, 1.0]) == [1, 2, 3, 4], str(got))
	check("Zurück über die Mitte", await pull.call([0.9, 0.7, 0.45, 0.2, -0.1, -0.3, -1.0]) == [3, 2, 1, 0, -1, -4], str(got))
	await pull.call([-0.6])
	check("Zittern an der Raste klickt nur einmal", (await pull.call([-0.49, -0.52, -0.48, -0.51, -0.49, -0.5])).size() == 1, str(got))
	check("Lenkung bleibt stufenlos", await pull.call([-0.37]) != null and absf(h.steer + 0.37) < 0.01, str(h.steer))
	touch(5, Vector2(200, 600), false); await wait(0.1)
	check("Loslassen klickt nicht", h.steer == 0.0)
	# Safari auf dem iPhone vergibt große und negative Fingernummern
	touch(-1184567200, h._steer_c(), true); drag(-1184567200, h._steer_c() + Vector2(80, 0)); await wait(0.05)
	check("Lenken mit negativer Fingernummer", h.steer > 0.4, "%.2f" % h.steer)
	touch(-1184567200, h._steer_c(), false); await wait(0.05)
	check("Auch sie lässt wieder los", h.steer == 0.0)
	hk.stop(); hk.log.clear(); hk.impact(10.0); hk.notch(2)
	check("Aufprall geht vor Raste", hk.log.size() == 1 and hk.log[0][0] == Haptik.SCHLAG, str(hk.log))
	hk.stop(); hk._hit_at = -9.0; hk.impact(3.0); hk.impact(14.0)
	check("Harter Aufprall stärker als leichter", hk.log[-1][2] > hk.log[-2][2] and hk.log[-1][1] > hk.log[-2][1], str(hk.log))
	await wait(0.6); hk.log.clear(); hk.cargo_lost(false); await wait(0.6)
	check("Ladungsverlust rumpelt doppelt", hk.log.filter(func(e: Array) -> bool: return e[0] == Haptik.SCHLAG).size() == 2, str(hk.log))
	h.vib_b.pressed.emit(); hk.log.clear(); hk.impact(14.0); hk.notch(1)
	check("Vibration aus", not hk.on and hk.log.is_empty() and h.vib_b.text == "Vibration: aus")
	h.vib_b.pressed.emit(); check("Vibration wieder an", hk.on and h.vib_b.text == "Vibration: an")
	# Verlorene Ladung: leichterer Anhänger, dafür Zeitaufschlag
	g.me.refill(); await wait(0.05)
	var m_full: float = sm.m2
	check("Volle Ladung ohne Aufschlag", g._cargo_fine() == 0.0 and sm.cargo == 1.0)
	g.me.lose(g.me.load_max / 2); await wait(0.05)
	check("Halbe Ladung: Anhänger leichter", sm.m2 < m_full * 0.8, "%d statt %d kg" % [sm.m2, m_full])
	check("Halbe Ladung: 5 s Aufschlag", absf(g._cargo_fine() - 5.0) < 0.01 and "+5 s" in h.load_l.text and "+5 s" in h.note_l.text, h.load_l.text + " | " + h.note_l.text)
	g._reset_truck()
	check("Zurücksetzen füllt nicht nach", sm.m2 < m_full * 0.8)
	g.me.refill()
	check("Neue Ladung macht wieder schwer", sm.m2 == m_full)
	await wait(0.1)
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
	await tap(find_btn(h.root, "Zu zweit"))
	g.bump_pref = true; h.show_bump(true)
	await tap(find_btn(h.root, "Kollision: an"))
	check("Kollision abschaltbar", not g.bump_pref and h.bump_b.text == "Kollision: aus")
	await tap(h.bump_b)
	await tap(find_btn(h.root, "Spiel beitreten"))
	h.ip_edit.text = "abc"; await tap(find_btn(h.root, "Verbinden"))
	check("Ungültige IP gemeldet", "gültige" in h.lobby_l.text, h.lobby_l.text)
	await tap(find_btn(h.root, "Zurück"))
	await tap(find_btn(h.root, "Zu zweit")); await tap(find_btn(h.root, "Spiel eröffnen")); await tap(find_btn(h.root, "Zurück"))
	await tap(find_btn(h.root, "Zu zweit")); await tap(find_btn(h.root, "Spiel eröffnen"))
	check("Erneut eröffnen klappt", "Warte" in h.lobby_l.text, h.lobby_l.text.replace("\n", " "))
	await tap(find_btn(h.root, "Zurück"))
	# Handschaltung über Tastatur
	await tap(find_btn(h.root, "Automatik"))
	check("Handschaltung an", g.manual and find_btn(h.root, "Handschaltung") != null)
	var key := func(k: int, down: bool) -> void:
		var e := InputEventKey.new(); e.physical_keycode = k; e.keycode = k; e.pressed = down
		Input.parse_input_event(e)
	await tap(find_btn(h.root, "Solo fahren")); await wait(3.2)
	key.call(KEY_W, true); await wait(5.0)
	check("Bleibt im 1. Gang am Begrenzer", sm.gear == 1 and sm.speed < 5.5, "%.1f m/s" % sm.speed)
	key.call(KEY_E, true); key.call(KEY_E, false); await wait(2.5)
	key.call(KEY_E, true); key.call(KEY_E, false); await wait(2.5)
	check("E schaltet hoch, LKW beschleunigt", sm.gear == 3 and sm.speed > 8.0, "Gang %d, %.1f m/s" % [sm.gear, sm.speed])
	key.call(KEY_Q, true); key.call(KEY_Q, false); await wait(0.1)
	check("Q schaltet runter", sm.gear == 2)
	key.call(KEY_W, false); await wait(0.1)
	key.call(KEY_ESCAPE, true); key.call(KEY_ESCAPE, false); await wait(0.1)
	check("Esc pausiert", g.paused)
	# Controller: Start setzt fort, Stick und Trigger wirken stufenlos
	var joy := func(b: int) -> void:
		for down: bool in [true, false]:
			var e := InputEventJoypadButton.new(); e.button_index = b; e.pressed = down
			Input.parse_input_event(e)
	var axis := func(a: int, v: float) -> void:
		var e := InputEventJoypadMotion.new(); e.axis = a; e.axis_value = v
		Input.parse_input_event(e)
	joy.call(JOY_BUTTON_START); await wait(0.1)
	check("Controller: Start setzt fort", not g.paused)
	h.use_keys(false)
	var laut := InputEventKey.new(); laut.keycode = KEY_VOLUMEUP; laut.pressed = true
	Input.parse_input_event(laut); await wait(0.05)
	check("Lautstärketaste lässt Touch-Knöpfe stehen", h.pad.visible)
	axis.call(JOY_AXIS_LEFT_X, 0.5); axis.call(JOY_AXIS_TRIGGER_RIGHT, 0.6); await wait(0.1)
	check("Controller blendet Touch-Knöpfe aus", not h.pad.visible)
	check("Controller: Stick und Gas stufenlos", sm.steer_want > 0.3 and sm.steer_want < 0.6 and g.me.throttle_vis > 0.4 and g.me.throttle_vis < 0.7, "%.2f / %.2f" % [sm.steer_want, g.me.throttle_vis])
	axis.call(JOY_AXIS_LEFT_X, 0.0); axis.call(JOY_AXIS_TRIGGER_RIGHT, 0.0); axis.call(JOY_AXIS_TRIGGER_LEFT, 1.0); await wait(0.1)
	check("Controller: Bremse", sm.braking and sm.steer_want == 0.0)
	axis.call(JOY_AXIS_TRIGGER_LEFT, 0.0)
	var gear: int = sm.gear
	joy.call(JOY_BUTTON_RIGHT_SHOULDER); await wait(0.1)
	check("Controller: RB schaltet hoch", sm.gear == gear + 1, "Gang %d" % sm.gear)
	joy.call(JOY_BUTTON_START); await wait(0.1)
	check("Controller: Start pausiert", g.paused)
	await tap(find_btn(h.root, "Zum Menü")); await tap(find_btn(h.root, "Handschaltung"))
	# Kampagne
	g.stars.fill(0)
	await tap(find_btn(h.root, "Kampagne"))
	check("Kampagne zeigt Kapitel 1", h.panels["campaign"].visible and h.chap == 0 and not h.stage_btns[0].disabled, h.chap_name.text)
	await tap(h.root.find_child("KapitelWeiter", true, false))
	check("Kapitel 2 verschlossen", h.chap == 1 and h.stage_btns[0].disabled)
	await tap(h.root.find_child("KapitelZurueck", true, false))
	await tap(h.stage_btns[1])
	check("Einsatzbesprechung", h.panels["brief"].visible, h.brief_goal.text.replace("\n", " | "))
	await tap(find_btn(h.root, "Los geht’s")); await wait(3.3)
	check("Etappe läuft rückwärts mit richtigem LKW", g.state == 3 and g.stage == 1 and g.track.reverse and g.me.kind == 0)
	g.progress = g.track.length + 1.0; g.t_race = 150.0; g.resets = 2; g.penalty = 8.0; await wait(0.2)
	check("Strafe zählt zur Endzeit", absf(g.my_time - 158.0) < 0.1 and "Strafe: 8 s" in h.res_l.text, "%.2f" % g.my_time)
	check("3 Sterne für heile Ladung", g.stars[1] == 3 and h.res_star_n == 3, h.res_t.text)
	await tap(find_btn(h.root, "Weiter")); await tap(h.stage_btns[0]); await tap(find_btn(h.root, "Los geht’s")); await wait(3.3)
	g.progress = g.track.length + 1.0; g.t_race = 300.0; await wait(0.2)
	check("Ankommen gibt 1 Stern", g.stars[0] == 1)
	await tap(find_btn(h.root, "Weiter")); await tap(h.stage_btns[0]); await tap(find_btn(h.root, "Los geht’s")); await wait(3.3)
	g.me.lose(7); g.progress = g.track.length + 1.0; g.t_race = 100.0; await wait(0.2)
	check("Aufschlag zählt zur Endzeit", absf(g.my_time - 105.0) < 0.1 and "+5 s" in h.res_l.text, "%.2f" % g.my_time)
	var fixed: String = h.res_l.text
	g.me.lose(3); g._show_result()
	check("Verlust nach dem Ziel zählt nicht", h.res_l.text == fixed)
	g._begin(1); await wait(3.3); g.me.lose(7)
	check("Ladungsetappe ohne Aufschlag", g._cargo_fine() == 0.0)
	g.progress = g.track.length + 1.0; await wait(0.2)
	await tap(find_btn(h.root, "Weiter"))
	check("Kapitel 2 mit 4 Sternen offen", h.unlocked(1) and not h.unlocked(2))
	# Zusatzetappe: eigene Nummer hinter den 15, steht aber im Kapitel Kalter Fisch
	check("Zusatzetappe in Kapitel 4", Campaign.of(3) == [9, 10, 11, 15] and Campaign.stage(15).goal == "leer" and Campaign.stage(14).title == "Doppelt oder nichts")
	g.stars.fill(3); h.show_campaign(3, g.stars); await wait(0.1)
	check("Vier Etappen passen ins Bild", h.stage_btns[3].visible and root.get_visible_rect().encloses(h.panels["campaign"].get_global_rect()), str(h.panels["campaign"].get_global_rect()))
	await tap(h.stage_btns[3]); check("Auftrag zeigt das Ziel", "loswerden" in h.brief_goal.text)
	g.stars[15] = 0
	await tap(find_btn(h.root, "Los geht’s")); await wait(3.3); g.me.lose(g.me.load_left)
	check("Loswerden ohne Aufschlag", g._cargo_fine() == 0.0)
	g.progress = g.track.length + 1.0; await wait(0.2)
	check("3 Sterne für leeren Laster", g.stars[15] == 3, h.res_t.text)
	h.show_campaign(0, g.stars); check("Andere Kapitel haben drei Etappen", not h.stage_btns[3].visible)
	g.stars.fill(3)
	for i in Campaign.count():   # jede Etappe startet fehlerfrei
		g._begin(i); await wait(3.2); await wait(0.3)
		var c: Dictionary = Campaign.stage(i)
		if g.state != 3 or g.me.kind != c.truck or (c.goal == "duell" or i == Campaign.SELBST and Campaign.record_ok()) != (g.foe != null): check("Etappe %d startet" % i, false)
	g._menu(); g.stars.fill(0); await wait(0.1)
	check("Menü zeigt wieder eigenen LKW", g.me.kind == g.truck_i and h.side.visible)
	var cf := ConfigFile.new(); cf.load("user://bestzeit.cfg")
	check("Auswahl gespeichert", cf.get_value("wahl", "lkw") == g.truck_i and cf.get_value("wahl", "farbe") == 3)
	print("ERGEBNIS %d ok, %d Fehler" % [ok, bad])
	quit(bad)
