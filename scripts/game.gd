extends Node3D
## Ablauf: Menü -> (Lobby) -> Countdown -> Rennen -> Ergebnis.

enum S { MENU, LOBBY, COUNT, RACE, DONE }

const START_S := -14.0

var state := S.MENU
var track: Track
var tracks := {}          # schon gebaute Strecken
var env := Environment.new()
var snow := CPUParticles3D.new()
var truck_i := 0
var paint_i := 0
var map_i := 0
var bests := {}
var rival_paint := Color.WHITE
var orbit := 0.6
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

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		_args[a.get_slice("=", 0)] = a.get_slice("=", 1)
	_environment()
	add_child(cam)
	add_child(_beep)
	add_child(net)
	add_child(hud)
	var cf := ConfigFile.new()
	if cf.load("user://bestzeit.cfg") == OK:
		for m in Catalog.MAPS:
			bests[m.id] = float(cf.get_value(m.id, "zeit", 0.0))
		truck_i = clampi(int(cf.get_value("wahl", "lkw", 0)), 0, Catalog.TRUCKS.size() - 1)
		paint_i = clampi(int(cf.get_value("wahl", "farbe", 0)), 0, Catalog.PAINTS.size() - 1)
		map_i = clampi(int(cf.get_value("wahl", "strecke", 0)), 0, Catalog.MAPS.size() - 1)
	truck_i = int(_args.get("--truck", truck_i))
	paint_i = int(_args.get("--farbe", paint_i))
	map_i = int(_args.get("--map", map_i))
	add_child(me)
	_load_map(map_i)
	me.setup(track, truck_i, Catalog.PAINTS[paint_i])
	hud.pick_truck.connect(func(i: int) -> void:
		truck_i = i
		_show_choice())
	hud.pick_paint.connect(func(i: int) -> void:
		paint_i = i
		_show_choice())
	hud.pick_map.connect(func(i: int) -> void:
		map_i = i
		best = bests.get(Catalog.MAPS[i].id, 0.0)
		_want_map = i
		_want_t = 0.35
		_show_choice(false))
	hud.duo.connect(func() -> void: hud.show_panel("duo"))
	net.profile_in.connect(_rival_profile)
	hud.solo.connect(_begin)
	hud.host.connect(_host)
	hud.search.connect(_search)
	hud.join.connect(func(ip: String) -> void:
		hud.lobby_l.text = "Verbinde mit %s …" % ip
		net.join(ip))
	hud.cancel.connect(_menu)
	hud.to_menu.connect(_menu)
	hud.start_race.connect(net.send_start)
	hud.reset.connect(_reset_truck)
	hud.pause.connect(_pause)
	hud.resume.connect(func() -> void:
		paused = false
		hud.show_panel(""))
	hud.again.connect(func() -> void:
		if net.active:
			net.send_start()
		else:
			_begin())
	hud.mute.connect(func(off: bool) -> void: AudioServer.set_bus_mute(0, off))
	net.connected.connect(_connected)
	net.lost.connect(func() -> void:
		_menu()
		hud.note("Der andere Spieler ist nicht mehr verbunden."))
	net.failed.connect(func(m: String) -> void:
		hud.lobby_l.text = m)
	net.start_in.connect(_begin)
	net.state_in.connect(func(s: PackedFloat32Array) -> void:
		if rival:
			rival.push_state(s))
	net.finish_in.connect(func(t: float) -> void:
		rival_time = t
		if state == S.DONE:
			_show_result()
		else:
			hud.note("Dein Gegner ist im Ziel: " + Hud.fmt(t), 6.0))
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

## Strecke anzeigen; einmal gebaute Strecken bleiben im Speicher.
func _load_map(i: int) -> void:
	i = clampi(i, 0, Catalog.MAPS.size() - 1)
	_want_map = -1
	var m: Dictionary = Catalog.MAPS[i]
	best = bests.get(m.id, 0.0)
	if track and track.map.id == m.id:
		return
	if track:
		remove_child(track)
	if not tracks.has(i):
		tracks[i] = Track.new()
		tracks[i].build(m)
	track = tracks[i]
	add_child(track)
	sun.rotation_degrees = m.sun
	sun.light_color = Color(m.sun_col)
	sun.light_energy = m.sun_e
	env.background_color = Color(m.sky)
	env.fog_light_color = Color(m.sky)
	env.ambient_light_color = Color(m.amb)
	env.ambient_light_energy = m.amb_e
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

func _menu() -> void:
	net.close()
	_drop_rival()
	state = S.MENU
	paused = false
	_load_map(map_i)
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
	hud.lobby_t.text = "Spiel eröffnet"
	var ips := Net.local_ips()
	hud.lobby_l.text = "Beide Handys müssen im selben WLAN oder Hotspot sein.\nWarte auf den zweiten Spieler …"
	hud.lobby_l.text += "\nDeine IP: " + ", ".join(ips) if ips.size() else "\nKein WLAN gefunden. Schalte WLAN oder Hotspot ein."
	hud.ip_box.hide()
	hud.lobby_start.hide()
	hud.show_panel("lobby")
	net.host()

func _search() -> void:
	state = S.LOBBY
	hud.lobby_t.text = "Spiel suchen"
	hud.lobby_l.text = "Suche im WLAN …\nFalls nichts gefunden wird, gib die IP ein, die auf dem anderen Handy steht."
	hud.ip_box.show()
	hud.lobby_start.hide()
	hud.show_panel("lobby")
	net.search()

func _connected() -> void:
	_drop_rival()
	hud.lobby_l.text = "Verbunden, tausche Auswahl aus …"
	net.send_profile(truck_i, paint_i, map_i)
	hud.lobby_t.text = "Verbunden"
	hud.ip_box.hide()

## Der Gastgeber bestimmt die Strecke, jeder seinen eigenen LKW.
func _rival_profile(k: int, col: int, m: int) -> void:
	if not net.is_host():
		_load_map(m)
		_line_up(0.0, -22.0)
	col = clampi(col, 0, Catalog.PAINTS.size() - 1)
	if col == paint_i:   # gleiche Farbe: Gegner bei mir anders anzeigen
		col = (col + 1) % Catalog.PAINTS.size()
	rival_paint = Catalog.PAINTS[col]
	_drop_rival()
	rival = Truck.new()
	add_child(rival)
	rival.setup(track, k, rival_paint, true)
	var d := track.dir_at(-22.0)
	rival.sim.place(track.point_at(-22.0) + Vector2(-d.y, d.x) * 4.0, d.angle())
	hud.lobby_start.visible = net.is_host()
	hud.lobby_l.text = "Gegner fährt: %s\nStrecke: %s" % [Catalog.TRUCKS[rival.kind].name, track.map.name]
	if not net.is_host():
		hud.lobby_l.text += "\nWarte, bis der andere Spieler startet …"
	if _args.has("--host"):
		get_tree().create_timer(1.0).timeout.connect(net.send_start)

func _line_up(side: float, s := START_S) -> void:
	var d := track.dir_at(s)
	me.sim.place(track.point_at(s) + Vector2(-d.y, d.x) * side, d.angle())
	last_s = fposmod(s, track.length)
	progress = s
	cam_yaw = d.angle()
	_camera(1.0)

func _begin() -> void:
	if _want_map >= 0:
		_load_map(_want_map)
	paused = false
	state = S.COUNT
	t_count = 3.99
	_last_count = 9
	t_race = 0.0
	my_time = 0.0
	rival_time = 0.0
	track.reset_posts()
	_line_up(0.0 if not net.active else (-2.4 if net.is_host() else 2.4))
	hud.best_l.text = "Bestzeit " + Hud.fmt(best) if best > 0.0 else ""
	hud.show_panel("")

func _pause() -> void:
	paused = true
	hud.panels["pause"].find_child("Neu", true, false).visible = not net.active or net.is_host()
	hud.show_panel("pause")

func _reset_truck() -> void:
	if state != S.RACE:
		return
	var s := maxf(progress - 4.0, START_S)
	var d := track.dir_at(s)
	me.sim.place(track.point_at(s), d.angle())
	last_s = fposmod(s, track.length)
	progress = s
	stuck = 0.0

## Fährt der Ideallinie nach: Menü-Hintergrund und automatische Tests.
func _bot() -> Vector3:
	var sm := me.sim
	var loc := track.locate(sm.p1)
	if loc.x < 0.0:
		return Vector3(0.4, 0, 0)
	var look := 7.0 + maxf(sm.speed, 0.0) * 0.75
	var aim := track.dir_at(loc.x + look)
	var lane := 0.0 if not net.active else (-2.3 if net.is_host() else 2.3)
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
	return Vector3(clampf(-over, 0, 1), clampf(over * 0.4, 0, 1), clampf(want / top, -1, 1))

func _physics_process(dt: float) -> void:
	if paused and not net.active:
		return
	var thr := 0.0
	var brk := 0.0
	var st := 0.0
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
				thr = 1.0 if hud.gas or Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W) else 0.0
				brk = 1.0 if hud.brake or Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S) else 0.0
				st = hud.steer
				if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
					st = -1.0
				if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
					st = 1.0
	me.quiet = state in [S.MENU, S.LOBBY]
	if state not in [S.COUNT, S.MENU, S.LOBBY]:
		me.sim.parked = state == S.DONE
		me.drive(dt, thr, brk, st)
	if state == S.RACE:
		_track_progress(dt, thr)
	_shake = maxf(_shake * 0.88, minf(me.sim.hit * 0.09, 0.8))
	_tick += 1
	if _tick % 3 == 0 and state != S.MENU and state != S.LOBBY:
		net.send_state(me.state())
	_hud_update()
	if _args.has("--log") and _tick % 120 == 0:
		print("t=%.0f s=%.0f v=%.0f km/h knick=%.0f grad slip=%.2f abstand=%.1f" % [t_race, progress, me.sim.speed * 3.6, rad_to_deg(me.sim.fold()), me.sim.slip, track.locate(me.sim.p1).y])
		if rival:
			print("   Gegner bei s=%.0f v=%.0f km/h" % [track.locate(rival.sim.p1).x, rival.sim.speed * 3.6])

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
	my_time = t_race
	var record := best <= 0.0 or my_time < best
	if _args.has("--bot"):
		print("ZIEL %.2f s, Laenge %.0f m" % [my_time, track.length])
	elif record:
		best = my_time
		bests[track.map.id] = best
		_save(track.map.id, {"zeit": best})
	hud.hint_l.text = ""
	net.send_finish(my_time)
	hud.res_t.text = "Neue Bestzeit!" if record else "Im Ziel"
	_show_result()

func _show_result() -> void:
	var t := "Deine Zeit: " + Hud.fmt(my_time)
	if net.active:
		if rival_time > 0.0:
			hud.res_t.text = "Gewonnen!" if my_time < rival_time else ("Verloren" if my_time > rival_time else "Unentschieden")
			t += "\nGegner: " + Hud.fmt(rival_time)
		else:
			t += "\nDein Gegner fährt noch …"
	elif best > 0.0:
		t += "\nBestzeit: " + Hud.fmt(best)
	hud.res_l.text = t
	hud.res_again.visible = not net.active or (net.is_host() and rival_time > 0.0)
	hud.show_panel("result")

func _hud_update() -> void:
	hud.time_l.text = Hud.fmt(my_time if state == S.DONE else t_race)
	hud.speed_l.text = str(int(absf(me.sim.speed) * 3.6))
	hud.gear_l.text = "km/h\n" + ("R" if me.sim.speed < -0.8 else "Gang %d" % me.gear)
	hud.dots = [[me.sim.p1, Catalog.PAINTS[paint_i]]]
	if rival:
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
		elif state != S.MENU:
			_menu()
		else:
			get_tree().quit()
	elif what == NOTIFICATION_APPLICATION_PAUSED and state in [S.COUNT, S.RACE] and not net.active:
		_pause()
