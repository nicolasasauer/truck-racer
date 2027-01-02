extends SceneTree
## Langer Abend zu zweit: mehrere Runden, Lobby, Wechsel, Aufgeben, Verbindungsabriss,
## bewusstes Trennen und Wiederkommen. --rolle=host / --rolle=gast parallel starten.
## Bei "PAUSE JETZT" hält tests/sitzung.sh den Gast 14 s an (App im Hintergrund).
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
func btn(t: String) -> Button:
	for b in g.hud.root.find_children("*", "Button", true, false):
		if b.text == t and b.is_visible_in_tree() and not b.disabled: return b
	return null
func press(t: String) -> void:
	var b := btn(t)
	check("Knopf „%s“ da" % t, b != null)
	if b: b.pressed.emit()
func finish(d: float) -> void:
	var s: float = g.track.length - d
	g.me.sim.place(g.track.point_at(s), g.track.dir_at(s).angle()); g.last_s = fposmod(s, g.track.length); g.progress = s
func online() -> bool: return "--online" in OS.get_cmdline_user_args()
func code_file() -> String: return OS.get_environment("SITZUNG_CODE")
func racing() -> bool: return g.state == 3
func _initialize() -> void:
	role = OS.get_cmdline_user_args()[0].get_slice("=", 1)
	Engine.max_fps = 60
	g = load("res://main.tscn").instantiate(); root.add_child(g)
	if "--funk" in OS.get_cmdline_user_args():   # kein WLAN, nur nachgebildetes Bluetooth
		g.net.bt = load("res://tests/funk.gd").new()
		g.net.no_lan = true
	if online():   # über den Vermittlungsserver, den tests/sitzung.sh startet
		Net.server = "localhost"; Net.server_port = 47119; Net.web_url = "ws://127.0.0.1:47118"
		# --browser=host|gast|beide: dieser Spieler hat wie im Browser nur WebSocket
		var wer := ""
		for a in OS.get_cmdline_user_args(): if a.begins_with("--browser="): wer = a.get_slice("=", 1)
		g.net.web_only = wer == role or wer == "beide"
	run.call_deferred()
func run() -> void:
	var host := role == "host"
	g._args["--bot"] = ""
	g.map_i = 0; g.truck_i = 0; g.paint_i = 0 if host else 1; g._load_map(0); g._show_choice()
	g.hud.rename.emit("Förster F." if host else "")
	await wait(0.3)
	if g.net.no_lan and host: g.net.bt_id = 7
	if online():
		g.hud.duo.emit(); press("Online fahren")
		if host:
			press("Raum eröffnen")
			check("Raumcode", await until(func(): return g.net.code != "" and btn("Code kopieren") != null, 6), g.hud.lobby_t.text)
			var f := FileAccess.open(code_file(), FileAccess.WRITE); f.store_string(g.net.code); f.close()
		else:
			g._join_online("AAAAA")
			check("Falscher Code wird erklärt", await until(func(): return "gibt es nicht" in g.hud.online_l.text, 6), g.hud.online_l.text)
			await until(func(): return FileAccess.get_file_as_string(code_file()).length() == 5, 8)
			g.hud.code_edit.text = " " + FileAccess.get_file_as_string(code_file()).to_lower(); press("Beitreten")
	elif host: g._host()
	else: g._search()
	check("Verbunden", await until(func(): return g.net.active and g.rival != null, 16))
	if online():
		var soll := "--browser" in " ".join(OS.get_cmdline_user_args())
		check("Richtiger Weg (%s)" % ("WebSocket" if soll else "UDP"), (g.net.multiplayer.multiplayer_peer is BtPeer) == soll)
	# Nur der Gastgeber hat einen Namen
	var anrede := "Mitfahrer: " if host else "Förster F.: "
	check("Name in der Lobby", await until(func(): return g.hud.lobby_l.text.begins_with(anrede), 4), g.hud.lobby_l.text.get_slice("\n", 0))
	check("Etappenzahl kommt an", await until(func(): return g.net.stages.theirs == Campaign.count(), 4), str(g.net.stages.theirs))
	if host:   # ältere Version: kennt die Zusatzetappe nicht
		g.net.stages.theirs = Etappenzahl.OLD; g._brief(15)
		check("Neue Etappe nicht mit alter Version", "neueste Version" in g.hud.camp_info.text and g.next_stage != 15)
	# 1. drei Runden hintereinander, mal startet der eine, mal der andere
	for r in 3:
		await wait(0.8)
		if (r % 2 == 0) == host: press("Rennen starten" if r == 0 else "Nochmal")
		check("Runde %d startet" % (r + 1), await until(racing, 9))
		await wait(1.0); finish(30.0 if host else 60.0)
		check("Runde %d Ergebnis" % (r + 1), await until(func(): return g.state == 4 and g.rival_time > 0.0, 25), g.hud.res_t.text)
	# 2. zusammen in die Lobby, Auswahl ändern
	await wait(0.6); press("Zur Lobby")
	check("Lobby hält Verbindung", await until(func(): return g.state == 1 and g.net.active and g.rival_state == 1, 5), g.hud.lobby_l.text.replace("\n", " | "))
	check("LKW-Auswahl in der Lobby", g.hud.side.visible and g.hud.map_card.visible == host)
	await wait(0.5)
	if host: g.hud.pick_map.emit(2)
	else: g.hud.pick_truck.emit(3)
	check("Wechsel kommt beim anderen an", await until(func(): return (g.rival_truck == 3 if host else g.host_map == 2) and g.track.map.id == "winterpass", 6))
	await wait(1.0)
	if not host: press("Rennen starten")   # Gast startet
	check("Gast kann starten, neue Strecke", await until(racing, 9) and g.track.map.id == "winterpass")
	# 3. Gast gibt auf
	await wait(1.0)
	if host:
		check("Host merkt Aufgabe", await until(func(): return g.rival_state == 1, 6))
		finish(30.0)
		check("Ergebnis trotz Aufgabe, neu starten möglich", await until(func(): return g.state == 4, 20) and btn("Nochmal") != null, g.hud.res_l.text.replace("\n", " | "))
		await wait(0.5); press("Nochmal")
	else:
		g._pause(); await wait(0.2); press("Zur Lobby")
		check("Gast in Lobby, Host fährt noch", await until(func(): return "fährt noch" in g.hud.lobby_l.text, 4))
	check("Neue Runde nach Aufgabe", await until(func(): return racing() and g.t_race < 3.0, 30))
	# 4. Abriss: Gast wird 14 s eingefroren
	await wait(0.5)
	if not host: print("PAUSE JETZT")
	else: check("Host merkt Abriss und fährt weiter", await until(func(): return not g.net.active, 16) and g.state == 3 and g.net.hosting())
	if not host: await until(func(): return not g.net.active, 25)
	check("Automatisch wieder verbunden", await until(func(): return g.net.active and g.rival != null, 40))
	await wait(1.0)
	if g.state != 1: g._pause(); await wait(0.1); press("Zur Lobby")
	check("Beide wieder in der Lobby", await until(func(): return g.state == 1 and g.rival_state == 1, 10))
	await wait(0.8)
	if host: press("Rennen starten")
	check("Rennen nach Abriss", await until(racing, 9))
	await wait(1.0)
	# 5. Gast trennt bewusst und kommt per Code wieder
	if not host:
		g._pause(); await wait(0.1); press("Verbindung trennen")
		check("Gast im Menü", g.state == 0 and not g.net.session())
		await wait(3.0); g._search()
		if online(): g._join_online(FileAccess.get_file_as_string(code_file()))
		elif g.net.no_lan: g.net.join_code(7, PackedStringArray())
		else: g.net.join_any(PackedStringArray(["127.0.0.1"]))
	else:
		check("Host merkt Trennung", await until(func(): return not g.net.active, 8))
		g._pause(); await wait(0.1); press("Zur Lobby")
		check("Code steht wieder da", (online() and g.hud.lobby_copy.visible and g.net.code in g.hud.lobby_t.text) or g.hud.qr_card.visible or g.net.active or Net.local_ips().is_empty(), g.hud.lobby_t.text)
	check("Zweites Verbinden klappt", await until(func(): return g.net.active and g.rival != null and g.state == 1, 14))
	await wait(1.0)
	if host: press("Rennen starten")
	check("Rennen nach Wiederkommen", await until(racing, 9))
	await wait(1.0)
	# 6. Host beendet
	if host:
		await wait(0.5); g._menu(); await wait(1.0)
	else:
		check("Gast erfährt vom Ende", await until(func(): return not g.net.active, 8) and not g.net.session(), g.hud.note_l.text)
		check("Gast darf zu Ende fahren", g.state == 3)
	print("[%s] ERGEBNIS %d Fehler" % [role, bad]); quit(bad)
