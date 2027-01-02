extends Node3D
## Ablauf: Menü -> (Lobby) -> Countdown -> Rennen -> Ergebnis.

enum S { MENU, LOBBY, COUNT, RACE, DONE }

const START_S := -14.0
const BEST_KEY := "zeit_v2"   # bei neuem Balancing hochzählen, alte Zeiten wären unschlagbar

var state := S.MENU
var track: Track
var tracks := {}          # schon gebaute Strecken
var env := Environment.new()
var cargo := Cargo.new()
var end_load := 100       # Ladung in % und Aufschlag beim Überfahren der Ziellinie
var end_fine := 0.0
var _load_seen := 0
var snow := CPUParticles3D.new()
var truck_i := 0
var paint_i := 0
var map_i := 0
var bests := {}
var rival_paint := Color.WHITE
var orbit := 0.6
var stage := -1            # laufende Kampagnenetappe, -1 = freie Fahrt
var next_stage := 0
var stars: Array = []
var manual := false
var bump_pref := true      # eigene Einstellung
var bump := false          # gilt in diesem Spiel (vom Gastgeber)
var resets := 0           # „Auf die Strecke“ in dieser Runde
var penalty := 0.0        # Strafsekunden dafür
var rival_truck := 0
var rival_name := ""       # leer, wenn der andere keinen Namen hat
var rival_state := 0       # wo der andere gerade ist (S)
var host_map := 0
var _sent_state := -1
var _clear := false        # beide LKWs waren seit Start/Zurücksetzen getrennt
var lane_bias := 0.0      # Fahrspur des Autopiloten (Aufnahme von Brenner)
var foe: Truck             # Brenner im Duell, fährt eine Aufzeichnung ab
var foe_data := PackedFloat32Array()
var my_run := PackedFloat32Array()   # eigene Fahrt in Campaign.REKORD, aufgezeichnet wie bei Brenner
var best_run := PackedFloat32Array()
var foe_t := 0.0          # seine Uhr: bleibt zurück, wenn ihn etwas aufhält
var foe_rate := 1.0
var foe_free := false     # fährt selbst statt nach Aufzeichnung
var foe_line := 0.0       # Spur neben seiner Linie, in m
var _foe_pass := 0.0      # Seite, auf der er überholt
var foe_give := 0.0       # s, so lange gibt er nach einem Rempler nach
var foe_off := Vector2.ZERO
var foe_turn := Vector2.ZERO
var _mirror := TruckSim.new()
const FOE_NEAR := 60.0
var foe_jam := 0.0
var foe_late := 0.0      # Rückstand auf seine Aufzeichnung bei meiner Zieldurchfahrt
var _foe_clear := false
var _camp_page := -1      # zuletzt geöffnete Kampagnenseite
var lamp := SpotLight3D.new()
var scanner := Scanner.new()
var rain := CPUParticles3D.new()
var rival_cargo := 0.0
var rival_drift := 0.0
var _want_map := -1
var _want_t := 0.0
var me := Truck.new()
var rival: Truck
var net := Net.new()
var hud := Hud.new()
var cam := Camera3D.new()
var sun := DirectionalLight3D.new()
var paused := false
var t_race := 0.0
var t_count := 0.0
var progress := 0.0        # gefahrene Strecke seit der Startlinie
var last_s := 0.0
var best := 0.0
var my_time := 0.0
var rival_time := 0.0
var cam_yaw := 0.0
var cam_pos := Vector3.ZERO
var stuck := 0.0
var _tick := 0
var _beep := AudioStreamPlayer.new()
var _last_count := 9
var _args := {}
var _shake := 0.0
var haptik := Haptik.new()
var _web_hidden: JavaScriptObject   # Referenz halten, sonst verfällt der Rückruf

func _ready() -> void:
	_setup_pad()
	for a in OS.get_cmdline_user_args():
		_args[a.get_slice("=", 0)] = a.get_slice("=", 1)
	_environment()
	add_child(cam)
	add_child(_beep)
	add_child(net)
	add_child(scanner)
	add_child(hud)
	var cf := ConfigFile.new()
	if cf.load("user://bestzeit.cfg") == OK:
		for m in Catalog.MAPS:
			bests[m.id] = float(cf.get_value(m.id, BEST_KEY, 0.0))
		truck_i = clampi(int(cf.get_value("wahl", "lkw", 0)), 0, Catalog.TRUCKS.size() - 1)
		paint_i = clampi(int(cf.get_value("wahl", "farbe", 0)), 0, Catalog.PAINTS.size() - 1)
		map_i = clampi(int(cf.get_value("wahl", "strecke", 0)), 0, Catalog.MAPS.size() - 1)
	Campaign.load_targets()
	stars.resize(Campaign.count())
	stars.fill(0)
	var saved: Array = cf.get_value("kampagne", "sterne", [])
	for i in mini(saved.size(), stars.size()):
		stars[i] = clampi(int(saved[i]), 0, 3)
	manual = bool(cf.get_value("wahl", "handschaltung", false))
	hud.show_gearbox(manual)
	net.names.mine = Rufname.clean(str(cf.get_value("wahl", "name", "")))
	hud.show_name(net.names.mine)
	hud.rename.connect(func(t: String) -> void:
		net.names.mine = Rufname.clean(t)
		hud.show_name(net.names.mine)
		_save("wahl", {"name": net.names.mine}))
	net.names.arrived.connect(func(t: String) -> void:
		rival_name = t
		if state == S.LOBBY:
			_lobby_text()
		elif state == S.DONE:
			_show_result())
	bump_pref = bool(cf.get_value("wahl", "kollision", true))
	hud.show_bump(bump_pref)
	hud.bump.connect(func(on: bool) -> void:
		bump_pref = on
		hud.show_bump(on)
		_save("wahl", {"kollision": on})
		_tell())
	_load_run()
	haptik.on = bool(cf.get_value("wahl", "vibration", true))
	hud.show_vibration(haptik.on)
	hud.vibrate.connect(func(on: bool) -> void:
		haptik.on = on
		hud.show_vibration(on)
		haptik.impact(6.0)   # beim Einschalten gleich spüren
		_save("wahl", {"vibration": on}))
	hud.notch.connect(func(k: int) -> void:
		if state in [S.COUNT, S.RACE] and not paused:
			haptik.notch(k))
	truck_i = int(_args.get("--truck", truck_i))
	paint_i = int(_args.get("--farbe", paint_i))
	map_i = int(_args.get("--map", map_i))
	add_child(cargo)
	me.cargo = cargo
	add_child(me)
	_load_map(map_i)
	me.setup(track, truck_i, Catalog.PAINTS[paint_i])
	hud.pick_truck.connect(func(i: int) -> void:
		truck_i = i
		_show_choice()
		_tell())
	hud.pick_paint.connect(func(i: int) -> void:
		paint_i = i
		_show_choice()
		_tell())
	hud.pick_map.connect(func(i: int) -> void:
		map_i = i
		best = bests.get(Catalog.MAPS[i].id, 0.0)
		_want_map = i
		_want_t = 0.35
		_show_choice(false))
	hud.campaign.connect(_campaign)
	hud.pick_stage.connect(_brief)
	hud.go_stage.connect(func() -> void:
		if net.active:
			net.send_start(next_stage)
		else:
			_begin(next_stage))
	hud.brief_back.connect(func() -> void:
		if net.session():
			_to_lobby()
			if net.is_host():
				net.send_brief(-1)
		else:
			_menu())
	hud.gearbox.connect(func(m: bool) -> void:
		manual = m
		hud.show_gearbox(m)
		_save("wahl", {"handschaltung": m}))
	hud.shift.connect(_shift)
	net.brief_in.connect(func(i: int) -> void:
		if i < 0:
			if state in [S.LOBBY, S.DONE]:
				_to_lobby()
		elif state in [S.LOBBY, S.DONE]:
			_brief(i))
	hud.scan_pic.texture = scanner.view.get_texture()
	hud.scan.connect(func() -> void:
		net.close()
		hud.scan_l.text = "Halte die Kamera auf den QR-Code des anderen Handys."
		hud.show_panel("scan")
		scanner.start())
	hud.scan_stop.connect(func() -> void:
		scanner.stop()
		_search())
	scanner.found.connect(func(id: int, ips: PackedStringArray) -> void:
		_search()
		hud.lobby_l.text = "Code erkannt, verbinde …"
		net.join_code(id, ips))
	scanner.trouble.connect(func(m: String) -> void:
		_search()
		hud.lobby_l.text = m)
	hud.duo.connect(func() -> void:
		if hud.web:   # ohne WLAN-Suche und Bluetooth bleibt nur online
			hud.show_online(Hud.ONLINE_TEXT)
		else:
			hud.show_panel("duo"))
	net.profile_in.connect(_rival_profile)
	hud.solo.connect(_begin)
	hud.host.connect(_host)
	hud.search.connect(_search)
	hud.host_online.connect(_host_online)
	hud.join_online.connect(_join_online)
	net.room_in.connect(func(_c: String) -> void:
		if state == S.LOBBY:
			_wait_for_guest("Warte auf den zweiten Spieler …"))
	hud.join.connect(func(ip: String) -> void:
		hud.lobby_l.text = "Verbinde mit %s …" % ip
		net.join(ip))
	hud.cancel.connect(_menu)
	hud.to_menu.connect(_menu)
	hud.start_race.connect(func() -> void: net.send_start())
	hud.reset.connect(_reset_truck)
	hud.pause.connect(_pause)
	hud.resume.connect(func() -> void:
		paused = false
		hud.show_panel(""))
	hud.again.connect(func() -> void:
		if net.active:
			net.send_start(stage)
		else:
			_begin(stage))
	hud.mute.connect(func(off: bool) -> void: AudioServer.set_bus_mute(0, off))
	net.connected.connect(_connected)
	net.lost.connect(_lost)
	net.hint.connect(func(m: String) -> void:
		hud.lobby_l.text = m)
	net.failed.connect(func(m: String) -> void:
		if state != S.LOBBY:
			hud.note(m)
			hud.show_session(false)
			return
		if net.online:
			hud.room = ""
			hud.show_online(m)
			return
		_search()   # nicht hängen bleiben, sondern gleich weitersuchen
		hud.lobby_l.text = m + "\nIch suche weiter …")
	net.where_in.connect(func(w: int) -> void:
		rival_state = w
		if state == S.LOBBY:
			_lobby_text()
		elif state == S.DONE:
			_show_result())
	net.ask_in.connect(func(st: int) -> void:
		if state in [S.COUNT, S.RACE]:
			hud.note(_foe("Dein Mitfahrer") + " möchte eine neue Runde starten.")
		else:
			net.send_start(st))
	hud.lobby.connect(_to_lobby)
	net.start_in.connect(_begin)
	net.state_in.connect(func(s: PackedFloat32Array) -> void:
		if rival and state != S.LOBBY:
			rival.push_state(s))
	net.finish_in.connect(func(t: float, c: float, d: float) -> void:
		rival_time = t
		rival_cargo = c
		rival_drift = d
		if state == S.DONE:
			_show_result()
		else:
			hud.note(_foe("Dein Gegner") + " ist im Ziel: " + Hud.fmt(t), 6.0))
	if hud.web:   # Tab gewechselt oder Handy gesperrt: Der Browser hält das Bild an
		_web_hidden = JavaScriptBridge.create_callback(func(_a: Array) -> void:
			if state in [S.COUNT, S.RACE] and not paused and not net.active:
				_pause())
		JavaScriptBridge.get_interface("document").addEventListener("visibilitychange", _web_hidden)
	_menu()
	if _args.has("--solo"):
		_begin()
	if _args.has("--host"):
		_host()
	if _args.has("--join"):
		_search()

func _environment() -> void:
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 95.0
	sun.shadow_bias = 0.06
	add_child(sun)
	var e := env
	e.background_mode = Environment.BG_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_depth_begin = 60.0
	e.fog_depth_end = 260.0
	e.fog_density = 1.0
	e.fog_sun_scatter = 0.0
	var we := WorldEnvironment.new()
	we.environment = e
	add_child(we)
	cam.fov = 42.0
	cam.near = 1.0
	cam.far = 300.0
	# Schneefall rund um die Kamera
	var fl := BoxMesh.new()
	fl.size = Vector3.ONE * 0.13
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color.WHITE
	fl.material = fm
	snow.mesh = fl
	snow.amount = 220
	snow.lifetime = 3.0
	snow.preprocess = 3.0
	snow.local_coords = false
	snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	snow.emission_box_extents = Vector3(28, 6, 28)
	snow.direction = Vector3(0.4, -1, 0)
	snow.initial_velocity_min = 3.0
	snow.initial_velocity_max = 5.0
	snow.gravity = Vector3.ZERO
	snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	snow.emitting = false
	add_child(snow)
	rain = snow.duplicate()
	var dm := BoxMesh.new()
	dm.size = Vector3(0.04, 1.3, 0.04)
	var dmat := StandardMaterial3D.new()
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.albedo_color = Color(0.85, 0.9, 1.0, 0.45)
	dm.material = dmat
	rain.mesh = dm
	rain.lifetime = 0.8
	rain.preprocess = 0.8
	rain.direction = Vector3.DOWN
	rain.spread = 2.0
	rain.initial_velocity_min = 22.0
	rain.initial_velocity_max = 28.0
	add_child(rain)
	# Scheinwerfer für Nachtetappen
	lamp.light_color = Color("ffe8b8")
	lamp.light_energy = 9.0
	lamp.spot_range = 60.0
	lamp.spot_angle = 34.0
	lamp.spot_attenuation = 0.6
	lamp.visible = false
	add_child(lamp)

func _sky(kind: String) -> void:
	var m: Dictionary = track.map
	track.grip = m.grip
	sun.rotation_degrees = m.sun
	sun.light_color = Color(m.sun_col)
	sun.light_energy = m.sun_e
	var sky := Color(m.sky)
	env.ambient_light_color = Color(m.amb)
	env.ambient_light_energy = m.amb_e
	env.fog_depth_begin = 60.0
	env.fog_depth_end = 260.0
	rain.emitting = false
	lamp.visible = false
	match kind:
		"nebel":
			sky = Color("c9ccc8")
			sun.light_energy *= 0.45
			env.fog_depth_begin = 24.0
			env.fog_depth_end = 78.0
		"regen":
			sky = Color("8f9aa3") if m.theme != "winter" else Color("a9b4c4")
			sun.light_energy *= 0.3
			env.ambient_light_color = Color("8d9cab")
			env.fog_depth_begin = 40.0
			env.fog_depth_end = 170.0
			track.grip *= 0.88
			rain.emitting = m.theme != "winter"
		"nacht":
			sky = Color("141d2e")
			sun.light_energy = 0.28
			sun.light_color = Color("9db8ff")
			env.ambient_light_color = Color("5470a8")
			env.ambient_light_energy = 0.5
			env.fog_depth_begin = 45.0
			env.fog_depth_end = 190.0
			lamp.visible = true
		"abend":
			sky = Color("eab98f")
			sun.rotation_degrees.x = -16.0
			sun.light_color = Color("ff9d5c")
			env.ambient_light_color = Color("9a90b8")
	rain.visible = rain.emitting
	track.show_puddles(kind == "regen", sky)
	track.dust = Color(m.dust).darkened(0.72 if kind == "nacht" else (0.25 if kind in ["regen", "abend"] else 0.0))
	for t: Truck in [me, rival]:
		if t:
			t.refresh_dust()
	env.background_color = sky
	env.fog_light_color = sky

## Strecke anzeigen; einmal gebaute Strecken bleiben im Speicher.
func _load_map(i: int, rev := false, sky := "klar") -> void:
	i = clampi(i, 0, Catalog.MAPS.size() - 1)
	_want_map = -1
	var m: Dictionary = Catalog.MAPS[i]
	var key := "%d%s" % [i, "r" if rev else ""]
	best = bests.get(m.id, 0.0)
	if tracks.has(key) and track == tracks[key]:
		_sky(sky)
		return
	if track:
		remove_child(track)
	if not tracks.has(key):
		tracks[key] = Track.new()
		tracks[key].reverse = rev
		tracks[key].build(m)
	track = tracks[key]
	add_child(track)
	cargo.clear()
	cargo.track = track
	_sky(sky)
	snow.emitting = m.theme == "winter"
	snow.visible = snow.emitting
	if me.tractor.get_parent():
		me.set_track(track)
	if rival:
		rival.set_track(track)
	hud.set_track(track)

func _show_choice(rebuild := true) -> void:
	if rebuild:
		me.set_model(truck_i, Catalog.PAINTS[paint_i])
	hud.show_choice(truck_i, paint_i, map_i, best)
	if not _args.has("--bot"):
		_save("wahl", {"lkw": truck_i, "farbe": paint_i, "strecke": map_i})

func _save(sec: String, vals: Dictionary) -> void:
	var cf := ConfigFile.new()
	cf.load("user://bestzeit.cfg")
	for k: String in vals:
		cf.set_value(sec, k, vals[k])
	cf.save("user://bestzeit.cfg")

func _campaign() -> void:
	if net.active and not net.is_host():
		return
	state = S.LOBBY if net.active else S.MENU
	paused = false
	stage = -1
	_drop_foe()
	var c := 0
	for i in Campaign.CHAPTERS.size():
		hud.stars = stars
		if hud.unlocked(i) and Campaign.of(i).any(func(k: int) -> bool: return stars[k] == 0):
			c = i
			break
		if hud.unlocked(i):
			c = i
	hud.show_campaign(_camp_page if _camp_page >= 0 else c, stars)

func _brief(i: int) -> void:
	i = clampi(i, 0, Campaign.count() - 1)
	if net.is_host() and i >= net.stages.theirs:
		hud.camp_info.text = "%s braucht dafür die neueste Version." % _foe("Dein Mitfahrer")
		return
	next_stage = i
	_camp_page = hud.chap
	state = S.LOBBY if net.active else S.MENU
	if net.is_host():
		net.send_brief(i)
	hud.show_brief(i, not net.active or net.is_host())

## Name des anderen, ohne Namen die übliche Anrede
func _foe(else_say: String) -> String:
	return rival_name if rival_name != "" else else_say

## Eigene Auswahl an den anderen schicken (LKW, Farbe, Strecke, Kollision)
func _tell() -> void:
	if net.active:
		if net.is_host():
			bump = bump_pref
		net.send_profile(truck_i, paint_i, map_i, bump_pref)
		if state == S.LOBBY:
			_lobby_text()

## Zurück in die Lobby, ohne die Verbindung zu verlieren
func _to_lobby() -> void:
	if not net.session():
		_menu()
		return
	state = S.LOBBY
	stage = -1
	paused = false
	_drop_foe()
	cargo.clear()
	me.set_model(truck_i, Catalog.PAINTS[paint_i])
	_load_map(map_i if not net.active or net.is_host() else host_map)
	_line_up(0.0, -22.0)
	_show_choice(false)
	if net.active:
		_place_rival()
		hud.show_lobby(true, net.is_host(), false)
		_lobby_text()
	elif net.hosting():
		_wait_for_guest("Der andere ist gerade nicht verbunden. Er kann den Code neu scannen oder verbindet sich von selbst.")
	else:
		_lobby_reconnect()

func _lobby_reconnect() -> void:
	hud.room = net.code
	hud.lobby_t.text = "Verbindung weg"
	hud.lobby_l.text = "Ich verbinde automatisch neu …"
	hud.show_lobby(false, false, Scanner.possible())

func _lobby_text() -> void:
	if rival == null:
		return
	hud.lobby_t.text = "Verbunden über Bluetooth" if net.over_bt else ("Online verbunden" if net.online else "Verbunden")
	var t := "%s: %s" % [_foe("Mitfahrer"), Catalog.TRUCKS[rival_truck].name]
	t += {S.COUNT: ", fährt noch", S.RACE: ", fährt noch", S.DONE: ", im Ziel"}.get(rival_state, ", bereit")
	t += "\nStrecke: %s\nKollision: %s" % [Catalog.MAPS[map_i if net.is_host() else host_map].name, "an" if bump else "aus"]
	if not net.is_host():
		t += "\nDie Strecke wählt der Gastgeber."
	hud.lobby_l.text = t

func _lost(for_good: bool) -> void:
	_drop_rival()
	var racing := state in [S.COUNT, S.RACE]
	hud.show_session(net.session())
	if racing:
		hud.note(_foe("Dein Mitfahrer") + " ist weg. Du kannst zu Ende fahren." if for_good or net.hosting() else "Verbindung weg, ich verbinde neu …", 5.0)
	elif state == S.DONE:
		_show_result()
	elif net.hosting():
		_to_lobby()
	elif for_good:
		_menu()
		hud.note("Der Gastgeber hat das Spiel beendet.")
	else:
		_to_lobby()

func _drop_foe() -> void:
	if foe:
		foe.queue_free()
		foe = null

func _make_foe() -> void:
	_drop_foe()
	var mine := stage == Campaign.SELBST
	if mine:
		if not Campaign.record_ok():
			return
		foe_data = best_run
	else:
		var f := FileAccess.open("res://ghosts/%d.bin" % stage, FileAccess.READ)
		if f == null:
			return
		foe_data = f.get_buffer(f.get_length()).to_float32_array()
	foe = Truck.new()
	add_child(foe)
	foe.setup(track, Campaign.stage(stage).truck, Catalog.PAINTS[paint_i] if mine else Color("2c2f36"), true)
	foe.ghost = mine
	foe.cargo = cargo
	foe_t = 0.0
	foe_rate = 1.0
	foe_free = false
	_foe_pass = 0.0
	foe_off = Vector2.ZERO
	foe_turn = Vector2.ZERO
	foe_jam = 0.0
	_foe_clear = false
	foe.sim.manual = true
	_mirror.configure(Catalog.TRUCKS[me.kind])
	_replay_foe(0.0)

## Meine beste Fahrt: Datei mit Zeit, dann Aufzeichnung
const RUN_FILE := "user://rekord.bin"

func _load_run() -> void:
	Campaign.record = 0.0
	best_run.clear()
	var f := FileAccess.open(RUN_FILE, FileAccess.READ)
	if f == null or f.get_length() < 4 + 48 or (f.get_length() - 4) % 24 != 0:
		return
	var d := f.get_buffer(f.get_length()).to_float32_array()
	for v in d:
		if not is_finite(v):
			return
	Campaign.record = d[0]
	best_run = d.slice(1)

func _keep_run() -> void:
	if my_run.size() < 12 or (Campaign.record > 0.0 and my_time >= Campaign.record):
		return
	Campaign.record = my_time
	best_run = my_run.duplicate()
	if not _args.has("--bot"):
		var f := FileAccess.open(RUN_FILE, FileAccess.WRITE)
		if f:
			f.store_buffer((PackedFloat32Array([my_time]) + best_run).to_byte_array())

## Aufzeichnung: 10 Werte pro Sekunde mal [x, z, a1, a2, Tempo, Lenkung]
func _foe_at(t: float) -> PackedFloat32Array:
	var k := clampf(t * 10.0, 0.0, foe_data.size() / 6 - 1.001)
	var i := int(k)
	var w := k - i
	var a := foe_data.slice(i * 6, i * 6 + 12)
	if Vector2(a[0], a[1]).distance_to(Vector2(a[6], a[7])) > 8.0:   # zurückgesetzt: springen statt gleiten
		w = 0.0
	return PackedFloat32Array([lerpf(a[0], a[6], w), lerpf(a[1], a[7], w), lerp_angle(a[2], a[8], w), lerp_angle(a[3], a[9], w), lerpf(a[4], a[10], w), lerpf(a[5], a[11], w),
		angle_difference(a[2], a[8]) * 10.0, angle_difference(a[3], a[9]) * 10.0])

## Ist Brenner weit weg, im Ziel oder nur ein Geist, läuft die Aufzeichnung. Kommt er in meine Nähe,
## fährt er selbst: dieselbe Physik wie bei mir, er lenkt, bremst, überholt und lässt sich wegdrücken.
## Zu zweit bleibt er ein Geist, sonst stünde er auf jedem Gerät woanders.
func _step_foe(dt: float) -> void:
	var sm := foe.sim
	var may := state == S.RACE and not foe.ghost and not net.active and foe_t * 10.0 < foe_data.size() / 6 - 2.0
	var away := sm.p1.distance_to(me.sim.p1)
	if not _clear:   # nach „Auf die Strecke“ erst wieder fest, wenn beide frei stehen
		_foe_clear = false
		_clear = true
	if may and not _foe_clear and foe_jam <= 0.0 and (away > 30.0 or sm.gap_to(me.sim) > 0.3):
		_foe_clear = true
	foe.solid = may and _foe_clear
	if not foe.solid:
		foe_free = false
	elif away < FOE_NEAR:
		foe_free = true
	elif foe_free and away > FOE_NEAR + 15.0:
		var q := _foe_at(foe_t)   # erst zurück auf die Schiene, wenn er wieder auf seiner Linie fährt
		foe_free = sm.p1.distance_to(Vector2(q[0], q[1])) > 0.8 or absf(angle_difference(q[2], sm.a1)) > 0.08
	if foe_free:
		_drive_foe(dt)
	else:
		_replay_foe(dt)
	# Steht jemand quer vor ihm, fährt er nach 3 s durchscheinend weiter
	foe_jam = minf(foe_jam + dt, 3.5) if foe_free and absf(sm.speed) < 1.5 and foe_t > 1.5 else maxf(foe_jam - dt, 0.0)
	if foe_jam > 3.0:
		_foe_clear = false
		foe_rate = 0.3

func _replay_foe(dt: float) -> void:
	var sm := foe.sim
	foe_rate = move_toward(foe_rate, 1.0, dt * 0.5)
	foe_t += dt * foe_rate
	# Was vom eigenen Fahren übrig ist, klingt ab
	foe_off *= exp(-dt * 1.5)
	foe_turn *= exp(-dt * 1.5)
	var q := _foe_at(foe_t)
	sm.p1 = Vector2(q[0], q[1]) + foe_off
	sm.a1 = q[2] + foe_turn.x
	sm.a2 = q[3] + foe_turn.y
	sm.p2 = sm.trailer_pos()
	sm.speed = q[4] * foe_rate if foe_t * 10.0 < foe_data.size() / 6 - 1.0 else 0.0
	sm.steer = q[5]
	sm.w1 = q[6] * foe_rate
	sm.w2 = q[7] * foe_rate
	var f1 := Vector2.from_angle(sm.a1)
	var f2 := Vector2.from_angle(sm.a2)
	sm.v1 = f1 * sm.speed
	sm.v2 = sm.v1 - Vector2(-f1.y, f1.x) * sm.w1 * sm.hitch - Vector2(-f2.y, f2.x) * sm.w2 * sm.pin
	foe_line = 0.0
	foe_give = 0.0

func _drive_foe(dt: float) -> void:
	var sm := foe.sim
	var q := _foe_at(foe_t)
	# Seine Uhr läuft mit der Strecke, die er wirklich geschafft hat
	var f := Vector2.from_angle(q[2])
	var off := sm.p1 - Vector2(q[0], q[1])
	foe_t += clampf(off.dot(f) / maxf(q[4], 4.0), -0.1, 0.1)
	var side := off.dot(Vector2(-f.y, f.x))
	# Lenken: Punkt voraus auf seiner Linie
	var look := 7.0 + maxf(sm.speed, 0.0) * 0.75
	var i := int(foe_t * 10.0) + 2
	var last := foe_data.size() / 6 - 1
	while i < last and Vector2(foe_data[i * 6], foe_data[i * 6 + 1]).distance_squared_to(sm.p1) < look * look:
		i += 1
	i = mini(i, last)
	var aim := Vector2(foe_data[i * 6], foe_data[i * 6 + 1])
	var g := Vector2.from_angle(foe_data[i * 6 + 2])
	var n := Vector2(-g.y, g.x)
	var lane := (aim - track.point_at(track.locate(aim).x)).dot(n)
	var want_v := _foe_at(foe_t + 0.3)[4]
	if t_race - foe_t > 0.5:
		want_v = want_v * 1.03 + 0.3   # holt Verlorenes langsam auf
	elif t_race - foe_t < -0.3:
		want_v *= 0.97
	# Ich fahre langsamer vor ihm: auf der freien Seite vorbei, sonst Abstand halten
	var to_me := me.sim.p1 - sm.p1
	var h := Vector2.from_angle(sm.a1)
	var ahead := to_me.dot(h)
	var beside := absf(to_me.dot(Vector2(-h.y, h.x)))
	var goal := 0.0
	if ahead < -14.0 or ahead > FOE_NEAR + 15.0:
		_foe_pass = 0.0
	elif ahead > -14.0 and ahead <= 2.0 and _foe_pass != 0.0:
		goal = foe_line   # noch nicht vorbei: Spur halten
	if ahead > 2.0 and me.sim.speed < want_v - 1.0:
		var loc := track.locate(me.sim.p1)
		if loc.x >= 0.0:
			var d := track.dir_at(loc.x)
			var mine := (me.sim.p1 - track.point_at(loc.x)).dot(Vector2(-d.y, d.x))
			if absf(mine) > 1.0 or _foe_pass == 0.0:   # einmal entschieden, bleibt er bei der Seite
				_foe_pass = -signf(mine) if absf(mine) > 0.1 else 1.0
			goal = clampf(mine + _foe_pass * 3.7, -3.9, 3.9) - lane
		var tail := me.sim.hitch + me.sim.pin + me.sim.axle   # mein Heck hinter meiner Zugmaschine
		if beside < 3.1 and ahead > tail:
			var free := maxf(ahead - tail - sm.front - 5.0, 0.0)
			var v := maxf(me.sim.speed, 0.0)
			want_v = minf(want_v, sqrt(v * v + 2.0 * 4.0 * track.grip * free) + 0.3)
	# Nach einem Rempler gibt er erst nach, dann sucht er seine Linie wieder
	foe_give = maxf(foe_give - dt, 0.0)
	if foe_give <= 0.0:
		foe_line = move_toward(foe_line, goal, dt * 2.2)
	foe_line = clampf(foe_line, -3.9 - lane, 3.9 - lane)
	var to := aim + n * foe_line - sm.p1
	var turn := atan(2.0 * 3.8 * sin(angle_difference(sm.a1, to.angle())) / to.length()) * 1.5 * (sm.front + sm.rear) / 3.8
	var over := sm.speed - want_v
	if sm.speed > TruckSim.TOPS[sm.gear - 1] * 0.97:
		sm.shift(1)
	elif sm.gear > 1 and sm.speed < TruckSim.TOPS[sm.gear - 2] * 0.9:
		sm.shift(-1)
	_mirror.copy_body(me.sim)
	sm.hit = 0.0
	sm.step(dt, clampf(0.5 - over * 2.0, 0.0, 1.0), clampf(over * 0.5 - 0.3, 0.0, 1.0), clampf(turn / sm.max_steer(), -1.0, 1.0))
	foe.settle(dt)
	track.hit_posts(sm.p1 + h * sm.front, 1.7)
	# Beide Seiten desselben Stoßes: erst mein LKW, dann Brenner gegen mein altes Ich
	me.sim.collide_truck(sm)
	var was := sm.v1 + sm.v2
	sm.collide_truck(_mirror)
	me.feel_bump()
	foe.feel_bump()
	var push := sm.v1 + sm.v2 - was
	var shove := push.dot(Vector2(-f.y, f.x))
	if absf(shove) > 0.01 and absf(shove) > absf(push.dot(f)) * 0.5:
		foe_give = 0.9
		foe_line = side + signf(shove) * 0.8
	foe_off = sm.p1 - Vector2(q[0], q[1])
	foe_off -= f * foe_off.dot(f)
	foe_turn = Vector2(angle_difference(q[2], sm.a1), angle_difference(q[3], sm.a2))

func _shift(d: int) -> void:
	if manual and state == S.RACE and not paused:
		me.sim.shift(d)

## Controller: Stick und Trigger stufenlos, gilt für jedes verbundene Gerät.
func _setup_pad() -> void:
	var axes := {"pad_left": [JOY_AXIS_LEFT_X, -1.0], "pad_right": [JOY_AXIS_LEFT_X, 1.0],
		"pad_gas": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "pad_brake": [JOY_AXIS_TRIGGER_LEFT, 1.0]}
	var buttons := {"pad_left": JOY_BUTTON_DPAD_LEFT, "pad_right": JOY_BUTTON_DPAD_RIGHT,
		"pad_gas": JOY_BUTTON_A, "pad_brake": JOY_BUTTON_B, "pad_drift": JOY_BUTTON_X}
	for a: String in buttons:
		if InputMap.has_action(a):
			continue
		InputMap.add_action(a, 0.12)
		var b := InputEventJoypadButton.new()
		b.device = -1
		b.button_index = buttons[a]
		InputMap.action_add_event(a, b)
		if axes.has(a):
			var m := InputEventJoypadMotion.new()
			m.device = -1
			m.axis = axes[a][0]
			m.axis_value = axes[a][1]
			InputMap.action_add_event(a, m)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventJoypadButton and e.pressed:
		match e.button_index:
			JOY_BUTTON_RIGHT_SHOULDER: _shift(1)
			JOY_BUTTON_LEFT_SHOULDER: _shift(-1)
			JOY_BUTTON_Y: _reset_truck()
			JOY_BUTTON_START:
				if state in [S.COUNT, S.RACE]:   # im Menü hieße Zurück: App beenden
					_toggle_pause()

func _toggle_pause() -> void:
	if paused:
		hud.resume.emit()
	else:
		_notification(NOTIFICATION_WM_GO_BACK_REQUEST)

func _unhandled_key_input(e: InputEvent) -> void:
	if not e.pressed or e.echo:
		return
	match e.physical_keycode:
		KEY_E: _shift(1)
		KEY_Q: _shift(-1)
		KEY_R: _reset_truck()
		KEY_F11:
			var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
		KEY_ESCAPE: _toggle_pause()

func _menu() -> void:
	scanner.stop()
	stage = -1
	_drop_foe()
	cargo.clear()
	net.leave()
	_drop_rival()
	hud.show_session(false)
	state = S.MENU
	paused = false
	_load_map(map_i)
	me.set_model(truck_i, Catalog.PAINTS[paint_i])
	_show_choice(false)
	hud.show_panel("menu")
	_line_up(0.0, -22.0)

func _drop_rival() -> void:
	if rival:
		rival.queue_free()
		rival = null

func _host() -> void:
	if _want_map >= 0:
		_load_map(_want_map)
	state = S.LOBBY
	net.host()
	if net.hosting():
		_wait_for_guest("Warte auf den zweiten Spieler …")
		hud.show_session(true)

func _host_online() -> void:
	if _want_map >= 0:
		_load_map(_want_map)
	state = S.LOBBY
	hud.show_online("Raum wird eröffnet …")
	net.host_online()
	hud.show_session(true)

func _join_online(code: String) -> void:
	state = S.LOBBY
	hud.show_online("Verbinde …")
	net.join_online(code)

func _wait_for_guest(msg: String) -> void:
	hud.room = net.code
	if net.online:
		hud.lobby_t.text = "Raum " + net.code
		hud.lobby_l.text = "Der andere tippt auf „Online fahren“ und gibt diesen Code ein.\n" + msg.replace("den Code neu scannen", "den Code neu eingeben")
		hud.show_lobby(false, true, false)
		return
	hud.lobby_t.text = "Spiel eröffnet"
	var ips := Net.local_ips()
	hud.lobby_l.text = "Verbindung über WLAN, Hotspot oder Bluetooth.\n" + msg
	hud.lobby_l.text += "\nDeine IP: " + ", ".join(ips) if ips.size() else ("\nKein WLAN gefunden. Schalte WLAN oder Hotspot ein." if net.bt.ready() == BtLink.NO else "\nKein WLAN, Bluetooth reicht aber.")
	hud.show_lobby(false, true, false)
	hud.show_qr(QR.pack(net.bt_id, ips))

func _search() -> void:
	hud.room = ""
	state = S.LOBBY
	hud.lobby_t.text = "Spiel suchen"
	hud.lobby_l.text = "Suche im WLAN und über Bluetooth …\nSchneller geht es mit dem QR-Code oder der IP vom anderen Gerät."
	hud.show_lobby(false, false, Scanner.possible())
	net.search()

func _connected() -> void:
	rival_name = ""
	scanner.stop()
	_drop_rival()
	rival_state = S.LOBBY
	_sent_state = -1
	hud.show_session(true)
	if state == S.LOBBY:
		hud.lobby_t.text = "Verbunden"
		hud.lobby_l.text = "Tausche Auswahl aus …\nHängt es hier, haben beide verschiedene Versionen."
		hud.show_lobby(true, net.is_host(), false)
	net.names.send()
	net.stages.send()
	net.send_profile(truck_i, paint_i, map_i, bump_pref)

## Der Gastgeber bestimmt die Strecke, jeder seinen eigenen LKW.
## Kommt beim Verbinden und bei jeder Änderung in der Lobby.
func _rival_profile(k: int, col: int, m: int, b: bool) -> void:
	bump = bump_pref if net.is_host() else b
	host_map = clampi(m, 0, Catalog.MAPS.size() - 1)
	rival_truck = clampi(k, 0, Catalog.TRUCKS.size() - 1)
	col = clampi(col, 0, Catalog.PAINTS.size() - 1)
	if col == paint_i:   # gleiche Farbe: Gegner bei mir anders anzeigen
		col = (col + 1) % Catalog.PAINTS.size()
	rival_paint = Catalog.PAINTS[col]
	var fresh := rival == null
	if fresh:
		rival = Truck.new()
		add_child(rival)
		rival.setup(track, rival_truck, rival_paint, true)
		rival.cargo = cargo
	if state == S.LOBBY:
		if not net.is_host():
			_load_map(host_map)
			_line_up(0.0, -22.0)
		_place_rival()
		_lobby_text()
	if fresh and _args.has("--host"):
		get_tree().create_timer(1.0).timeout.connect(net.send_start)

func _place_rival() -> void:
	if rival == null:
		return
	rival.set_model(rival_truck, rival_paint)
	rival.set_track(track)
	rival.forget()
	var d := track.dir_at(-22.0)
	rival.sim.place(track.point_at(-22.0) + Vector2(-d.y, d.x) * 4.0, d.angle())

func _line_up(side: float, s := START_S) -> void:
	var d := track.dir_at(s)
	me.sim.place(track.point_at(s) + Vector2(-d.y, d.x) * side, d.angle())
	last_s = fposmod(s, track.length)
	progress = s
	cam_yaw = d.angle()
	_camera(1.0)

func _begin(st := -1) -> void:
	stage = st if st >= 0 and st < Campaign.count() else -1
	_drop_foe()
	if stage >= 0:
		var c := Campaign.stage(stage)
		_load_map(c.map, c.rev, c.sky)
		me.set_model(c.truck, Catalog.PAINTS[paint_i])
		if rival:
			rival.set_model(c.truck, rival_paint)
	else:
		_load_map(map_i if not net.active or net.is_host() else host_map)
		me.set_model(truck_i, Catalog.PAINTS[paint_i])
		if rival:
			rival.set_model(rival_truck, rival_paint)
	if rival:
		rival.set_track(track)
		rival.forget()
		rival_state = S.COUNT
	scanner.stop()
	me.sim.manual = manual
	me.sim.points = 0.0
	_clear = false
	paused = false
	state = S.COUNT
	t_count = 3.99
	_last_count = 9
	t_race = 0.0
	resets = 0
	penalty = 0.0
	hud.show_penalty(_next_penalty())
	my_time = 0.0
	my_run.clear()
	rival_time = 0.0
	track.reset_posts()
	cargo.clear()
	me.refill()
	_load_seen = me.load_left
	var duel: bool = stage >= 0 and Campaign.stage(stage).goal == "duell"
	_line_up((2.4 if duel and lane_bias == 0.0 else lane_bias) if not net.active else (-2.4 if net.is_host() else 2.4))
	hud.best_l.text = Campaign.goal_name(stage) if stage >= 0 else ("Bestzeit " + Hud.fmt(best) if best > 0.0 else "")
	if stage >= 0 and Campaign.stage(stage).goal in ["duell", "selbst"]:
		_make_foe()
	for t: Truck in [foe, rival]:
		if t:
			t.warm = 8
	var front := me.sim.p1 + track.dir_at(START_S) * 8.0
	cargo.warm_up(Vector3(front.x, track.height(front) - 6.0, front.y))
	hud.show_panel("")

func _pause() -> void:
	paused = true
	haptik.stop()
	hud.show_session(net.session())
	hud.panels["pause"].find_child("Neu", true, false).visible = not net.active or net.is_host()
	hud.show_panel("pause")

## Fehlende Ladung kostet 1 Sekunde je 10 %. Der leichtere Auflieger holt über eine Strecke
## weniger heraus (tests/balance.gd), Abwerfen lohnt sich also nicht. In Ladungsetappen
## zählt die Ladung schon selbst, bei Driftetappen ist die Zeit egal.
func _cargo_fine() -> float:
	if stage >= 0 and Campaign.stage(stage).goal in ["ladung", "leer", "drift"]:
		return 0.0
	return (100 - me.load_percent()) * 0.1

static func _sec(t: float) -> String:
	return ("%.1f" % t).replace(".", ",").trim_suffix(",0") + " s"

## 3, 5, 7 … Sekunden, höchstens 15
func _next_penalty() -> int:
	return mini(3 + resets * 2, 15)

func _reset_truck() -> void:
	if state != S.RACE or paused:
		return
	var p := _next_penalty()
	resets += 1
	penalty += p
	hud.note("Zurück auf der Strecke: +%d Sekunden" % p, 2.5)
	hud.show_penalty(_next_penalty())
	var s := maxf(progress - 4.0, START_S)
	var d := track.dir_at(s)
	me.sim.place(track.point_at(s), d.angle())
	last_s = fposmod(s, track.length)
	progress = s
	stuck = 0.0
	_clear = false   # nicht im anderen LKW auftauchen und ihn wegschleudern

## Fährt der Ideallinie nach: Menü-Hintergrund und automatische Tests.
func _bot() -> Vector3:
	var sm := me.sim
	var loc := track.locate(sm.p1)
	if loc.x < 0.0:
		return Vector3(0.4, 0, 0)
	var look := 7.0 + maxf(sm.speed, 0.0) * 0.75
	var aim := track.dir_at(loc.x + look)
	var lane := lane_bias if not net.active or _args.has("--mitte") else (-2.3 if net.is_host() else 2.3)
	var to := track.point_at(loc.x + look) + Vector2(-aim.y, aim.x) * lane - sm.p1
	var ang := angle_difference(sm.a1, to.angle())
	var want := atan(2.0 * 3.8 * sin(ang) / to.length()) * 1.5 * (sm.front + sm.rear) / 3.8
	var top := sm.max_steer()
	var vmax := 30.0
	for k in range(1, 9):
		var a := loc.x + k * 8.0
		var c := absf(angle_difference(track.dir_at(a - 6.0).angle(), track.dir_at(a + 6.0).angle())) / 12.0
		var corner := sqrt(float(_args.get("--grip", "4.6")) * track.grip / 0.95 / maxf(c, 0.002))
		vmax = minf(vmax, sqrt(corner * corner + 2.0 * 2.6 * track.grip / 0.95 * maxf(k * 8.0 - 8.0, 0.0)))
	var over := sm.speed - vmax
	if _args.has("--drift"):
		var bend := angle_difference(track.dir_at(loc.x + 2.0).angle(), track.dir_at(loc.x + 24.0).angle())
		sm.drift = absf(bend) > 0.38 and sm.speed > 9.0 and loc.y < 3.6
		if sm.guard > 0.05:
			var a := angle_difference(sm.v1.angle(), to.angle())
			return Vector3(clampf(-over + 0.6, 0, 1), clampf(over * 0.3 - 0.5, 0, 1), clampf(a * 3.0 + signf(bend) * sm.loose * 0.7, -1, 1))
	return Vector3(clampf(-over, 0, 1), clampf(over * 0.4, 0, 1), clampf(want / top, -1, 1))

func _physics_process(dt: float) -> void:
	if paused and not net.active:
		return
	haptik.step(dt)
	var thr := 0.0
	var brk := 0.0
	var st := 0.0
	me.sim.drift = false
	match state:
		S.MENU, S.LOBBY:
			pass
		S.COUNT:
			t_count -= dt
			var n := int(t_count)
			if n != _last_count:
				_last_count = n
				_beep.stream = load("res://audio/%s.wav" % ("beep" if n > 0 else "go"))
				_beep.volume_db = -10.0
				_beep.play()
				haptik.count(n)
			hud.big_l.text = str(n) if n > 0 else "Los!"
			brk = 0.0
			if t_count < 1.0:
				state = S.RACE
		S.RACE:
			t_race += dt
			if t_race > 0.9:
				hud.big_l.text = ""
			if _args.has("--bot"):
				var b := _bot()
				thr = b.x
				brk = b.y
				st = b.z
			elif not paused:
				me.sim.drift = hud.drift or Input.is_key_pressed(KEY_SPACE) or Input.is_action_pressed("pad_drift")
				thr = 1.0 if me.sim.drift or hud.gas or Input.is_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_W) else Input.get_action_strength("pad_gas")
				brk = 1.0 if hud.brake or Input.is_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_S) else Input.get_action_strength("pad_brake")
				st = hud.steer
				var stick := Input.get_axis("pad_left", "pad_right")
				if absf(stick) > absf(st):
					st = stick
				if Input.is_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_A):
					st = -1.0
				if Input.is_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_D):
					st = 1.0
	me.quiet = state in [S.MENU, S.LOBBY]
	if state not in [S.COUNT, S.MENU, S.LOBBY]:
		me.sim.parked = state == S.DONE
		me.drive(dt, thr, brk, st)
	_bump_trucks()
	if state == S.RACE:
		haptik.impact(me.sim.hit)
		haptik.ride(me.sim, dt)
		if stage == Campaign.REKORD and t_race * 10.0 >= my_run.size() / 6:
			var sm := me.sim
			my_run.append_array([sm.p1.x, sm.p1.y, sm.a1, sm.a2, sm.speed, sm.steer])
		_track_progress(dt, thr)
	if foe and state in [S.RACE, S.DONE]:
		if state == S.DONE:
			foe_rate = 1.0   # Brenner fährt noch zu Ende
		_step_foe(dt)
	_shake = maxf(_shake * 0.88, minf(me.sim.hit * 0.09, 0.8))
	if net.active and _sent_state != state:
		_sent_state = state
		net.send_where(state)
	if rival:   # nur zeigen, wenn er wirklich mitfährt
		rival.visible = state == S.LOBBY or rival.has_data()
	_tick += 1
	if _tick % 3 == 0 and state != S.MENU and state != S.LOBBY:
		net.send_state(me.state())
	_hud_update()
	if _args.has("--log") and _tick % 120 == 0:
		print("t=%.0f s=%.0f v=%.0f km/h knick=%.0f grad slip=%.2f abstand=%.1f" % [t_race, progress, me.sim.speed * 3.6, rad_to_deg(me.sim.fold()), me.sim.slip, track.locate(me.sim.p1).y])
		if rival:
			print("   Gegner bei s=%.0f v=%.0f km/h" % [track.locate(rival.sim.p1).x, rival.sim.speed * 3.6])

## Fest ist der andere nur im Rennen und erst, wenn beide sich einmal frei
## gegenüberstanden. Wer im Ziel ist, blockiert niemanden mehr.
func _bump_trucks() -> void:
	if rival == null:
		return
	if rival.jumped:
		rival.jumped = false
		_clear = false
	var may := bump and net.active and state == S.RACE and rival_time <= 0.0 and rival.has_data() and rival_state in [S.COUNT, S.RACE]
	if may and not _clear and rival.sim.gap_to(me.sim) > 0.3:
		_clear = true
	rival.solid = may and _clear
	if rival.solid:
		me.sim.collide_truck(rival.sim)
		if me.sim.bump >= Truck.BUMP_MIN:
			rival.rammed = 1.5
		me.feel_bump()   # er merkt denselben Stoß auf seinem Gerät

func _track_progress(dt: float, thr: float) -> void:
	var loc := track.locate(me.sim.p1)
	if loc.x >= 0.0:
		var ds := loc.x - last_s
		ds = fposmod(ds + track.length * 0.5, track.length) - track.length * 0.5
		if absf(ds) < 25.0:   # größere Sprünge = Abkürzung, zählt nicht
			progress += ds
			last_s = loc.x
			hud.hint_l.text = ""
		elif state == S.RACE:
			hud.hint_l.text = "Abkürzung! Tippe auf „Auf die Strecke“."
	stuck = stuck + dt if absf(me.sim.speed) < 0.6 and thr > 0.0 else 0.0
	if stuck > 1.5:
		hud.hint_l.text = "Festgefahren? Tippe auf „Auf die Strecke“."
	if not track.inside(me.sim.p1):
		_reset_truck()
	var d := track.dir_at(last_s)
	if me.sim.speed > 3.0 and d.dot(Vector2.from_angle(me.sim.a1)) < -0.4:
		hud.hint_l.text = "Falsche Richtung"
	if progress >= track.length:
		_finish()

func _finish() -> void:
	state = S.DONE
	end_load = me.load_percent()
	end_fine = _cargo_fine()
	foe_late = maxf(t_race - foe_t, 0.0) if foe else 0.0
	my_time = t_race + penalty + end_fine
	if stage == Campaign.REKORD:
		_keep_run()
	var record := stage < 0 and (best <= 0.0 or my_time < best)
	if _args.has("--bot"):
		print("ZIEL %.2f s, Laenge %.0f m" % [my_time, track.length])
	elif record:
		best = my_time
		bests[track.map.id] = best
		_save(track.map.id, {BEST_KEY: best})
	hud.hint_l.text = ""
	net.send_finish(my_time, end_load, me.sim.points)
	hud.res_t.text = "Neue Bestzeit!" if record else "Im Ziel"
	_show_result()

func _show_result() -> void:
	var t := "Deine Zeit: " + Hud.fmt(my_time)
	if penalty > 0.0:
		t += "\ndavon Strafe: %d s (%d× zurückgesetzt)" % [int(penalty), resets]
	t += "\nLadung übrig: %d %%" % end_load
	if end_fine > 0.0:
		t += " (+%s, schon eingerechnet)" % _sec(end_fine)
	if me.sim.points >= 1.0:
		t += "\nDriftpunkte: %d" % int(me.sim.points)
	var gone := net.active and rival_time <= 0.0 and rival_state == S.LOBBY   # aufgegeben
	var solo := not net.active or gone
	var both := solo or rival_time > 0.0
	hud.res_star_n = -1
	if stage >= 0:
		var tm := my_time
		var cg := float(end_load)
		var dr := me.sim.points
		if not solo:
			if both:   # Zu zweit zählt der Durchschnitt beider Fahrer
				t += "\n%s: %s, %d %%, %d Punkte" % [_foe("Mitfahrer"), Hud.fmt(rival_time), int(rival_cargo), int(rival_drift)]
				if stage == Campaign.SELBST:
					t += "\nJeder fährt gegen sich selbst."
				else:
					t += "\nEs zählt euer Durchschnitt."
					tm = (tm + rival_time) / 2.0
				cg = (cg + rival_cargo) / 2.0
				dr = (dr + rival_drift) / 2.0
			else:
				t += "\n%s ist noch unterwegs …" % _foe("Dein Mitfahrer")
		if both:
			var n := Campaign.stars(stage, tm, cg, dr, foe_late)
			hud.res_star_n = n
			hud.res_t.text = ["", "Angekommen", "Stark gefahren!", "Perfekt!"][n]
			if n > stars[stage]:
				stars[stage] = n
				if not _args.has("--bot"):
					_save("kampagne", {"sterne": stars})
			if stage == Campaign.SELBST:
				var gap := my_time - Campaign.own()
				t += "\n%s %s als damals" % [_sec(snappedf(absf(gap), 0.1)), "schneller" if gap < 0.0 else "langsamer"]
			elif stage == Campaign.REKORD and Campaign.record_ok():
				t += "\nNächste Etappe: du gegen deine %s" % Hud.fmt(Campaign.record)
			if n < 3:
				t += "\n\n" + Campaign.goal_text(stage)
			elif stage == Campaign.FINALE:
				t += "\n\nHilde nickt. Brenner zahlt. Endlich."
	elif gone:
		hud.res_t.text = "Im Ziel"
		t += "\n%s hat die Runde verlassen." % _foe("Dein Gegner")
	elif net.active:
		if both:
			hud.res_t.text = "Gewonnen!" if my_time < rival_time else ("Verloren" if my_time > rival_time else "Unentschieden")
			t += "\n%s: %s, Ladung %d %%" % [_foe("Gegner"), Hud.fmt(rival_time), int(rival_cargo)]
		else:
			t += "\n%s fährt noch …" % _foe("Dein Gegner")
	elif best > 0.0:
		t += "\nBestzeit: " + Hud.fmt(best)
	hud.res_l.text = t
	hud.res_stars.visible = hud.res_star_n >= 0
	hud.res_stars.queue_redraw()
	var lead := not net.active or net.is_host()
	hud.show_session(net.session())
	hud.res_again.visible = both or lead
	hud.res_again.text = "Nochmal" if both else "Runde für beide neu starten"
	hud.res_next.visible = lead and both and stage >= 0
	hud.show_panel("result")

func _hud_update() -> void:
	hud.time_l.text = Hud.fmt(my_time if state == S.DONE else t_race + penalty + _cargo_fine())
	hud.speed_l.text = str(int(absf(me.sim.speed) * 3.6))
	hud.gear_l.text = "km/h\n" + ("R" if me.sim.speed < -0.8 else "Gang %d" % me.gear)
	hud.rpm = me.sim.rpm
	var dp := "   Drift %d" % int(me.sim.points) if me.sim.points >= 1.0 else ""
	hud.load_l.text = "%s %d %%" % [Catalog.TRUCKS[me.kind].cargo, me.load_percent()] + ("  +" + _sec(_cargo_fine()) if _cargo_fine() > 0.0 else "") + dp
	if me.load_left < _load_seen and state == S.RACE:
		var fine := "  +%s, dafür leichter" % _sec(_cargo_fine()) if _cargo_fine() > 0.0 else ""
		hud.note(Catalog.TRUCKS[me.kind].oops + fine, 2.2)
		haptik.cargo_lost(me.kind == 1)
	_load_seen = me.load_left
	hud.dots = [[me.sim.p1, Catalog.PAINTS[paint_i]]]
	if foe:
		hud.dots.push_front([foe.sim.p1, Color("2c2f36")])
	if rival and rival.has_data():
		hud.dots.push_front([rival.sim.p1, rival_paint])

func _camera(k: float) -> void:
	var sm := me.sim
	if state in [S.MENU, S.LOBBY]:
		# Ausstellung: langsam um den LKW kreisen
		var o := sm.p1.lerp(sm.p2, 0.45)
		var h := track.height(o)
		var view := get_viewport().get_visible_rect().size
		var at := o + Vector2.from_angle(orbit) * 17.5 * clampf(2.17 / view.x * view.y, 1.0, 1.25)
		cam_pos = Vector3(at.x, maxf(h + 4.6, track.height(at) + 1.6), at.y)
		cam.position = cam_pos
		cam.look_at(Vector3(o.x, h + 1.5, o.y))
		RenderingServer.global_shader_parameter_set("truck_pos", Vector3(o.x, h + 1.5, o.y))
		return
	var v := sm.v1
	var ang := sm.a1
	if sm.speed > 4.0:
		ang = lerp_angle(sm.a1, v.angle(), 0.5)
	cam_yaw = lerp_angle(cam_yaw, ang, k)
	var f := Vector2.from_angle(cam_yaw)
	var sp := clampf(absf(sm.speed) / 28.0, 0.0, 1.0)
	var c := sm.p1.lerp(sm.p2, 0.35)
	var ground := track.height(c)
	var back := 23.0 + sp * 6.0
	var target := c + f * (3.0 + sp * 9.0)
	var want := Vector3(c.x - f.x * back, ground + 14.5 + sp * 2.5, c.y - f.y * back)
	cam_pos = want if k >= 1.0 else Vector3(want.x, lerpf(cam_pos.y, want.y, k * 1.5), want.z)
	cam.position = cam_pos + Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake
	cam.look_at(Vector3(target.x, cam_pos.y - 14.5 - sp * 2.5 + 1.0, target.y))
	RenderingServer.global_shader_parameter_set("truck_pos", Vector3(c.x, ground + 1.5, c.y))

func _process(dt: float) -> void:
	if _args.has("--shots"):
		_test_shots()
	orbit = fposmod(orbit + dt * 0.22, TAU)
	if _want_map >= 0:
		_want_t -= dt
		if _want_t <= 0.0:
			_load_map(_want_map)
			_line_up(0.0, -22.0)
			_place_rival()
			_tell()
	if lamp.visible:
		var fw := Vector2.from_angle(me.sim.a1)
		var lp := me.sim.p1 + fw * 3.0
		lamp.position = Vector3(lp.x, track.height(lp) + 3.0, lp.y)
		var lt := lp + fw * 16.0
		lamp.look_at(Vector3(lt.x, track.height(lt) - 0.5, lt.y))
	if rain.visible:
		rain.position = cam.position - cam.basis.z * 20.0 + Vector3(0, 6, 0)
	if foe:
		foe.fade_near(me.sim)
	hud.show_bt(net.bt_note if state == S.LOBBY and not net.active else "")
	if snow.visible:
		snow.position = cam.position - cam.basis.z * 22.0 + Vector3(0, 6, 0)
	if rival:
		rival.fade_near(me.sim)
	_camera(1.0 - exp(-dt * 2.6))

## Testbilder: --shots=ordner --at=2,10,30 (Sekunden seit Programmstart).
## Gerendert wird nur kurz vor jedem Bild, das spart ohne GPU viel Zeit.
var _shot_i := 0
var _shot_warm := 0

func _test_shots() -> void:
	var list: PackedStringArray = _args["--at"].split(",")
	if _shot_i >= list.size():
		RenderingServer.render_loop_enabled = false
		return
	var on := Engine.get_physics_frames() >= int(float(list[_shot_i]) * 60.0)
	RenderingServer.render_loop_enabled = on
	_shot_warm = _shot_warm + 1 if on else 0
	if _shot_warm > int(_args.get("--warm", "4")):
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_args["--shots"], list[_shot_i]])
		_shot_i += 1
		_shot_warm = 0

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if state in [S.COUNT, S.RACE] and not paused:
			_pause()
		elif state == S.DONE and net.session():
			_to_lobby()
		elif state != S.MENU:
			_menu()
		elif not hud.web:   # im Browser bliebe nur ein totes Bild zurück
			get_tree().quit()
	elif what == NOTIFICATION_APPLICATION_PAUSED and state in [S.COUNT, S.RACE] and not net.active:
		_pause()
