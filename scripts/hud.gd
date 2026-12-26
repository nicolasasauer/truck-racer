class_name Hud
extends CanvasLayer
## Menüs, Anzeigen und Touch-Steuerung.

signal solo
signal duo
signal pick_truck(i: int)
signal pick_paint(i: int)
signal pick_map(i: int)
signal host
signal search
signal join(ip: String)
signal cancel
signal start_race
signal reset
signal pause
signal resume
signal to_menu
signal again
signal mute(on: bool)

const INK := Color("16211f")
const CREAM := Color("f6f0e2")
const RED := Color("c5402e")

var steer := 0.0
var gas := false
var brake := false
var touch_on := false

var _bold: Font = load("res://fonts/bold.woff2")
var _reg: Font = load("res://fonts/regular.woff2")
var root := Control.new()
var race := Control.new()
var pad := Control.new()
var map := Control.new()
var panels := {}
var time_l: Label
var best_l: Label
var speed_l: Label
var gear_l: Label
var big_l: Label
var hint_l: Label
var note_l: Label
var lobby_t: Label
var lobby_l: Label
var ip_box: HBoxContainer
var ip_edit: LineEdit
var lobby_start: Button
var res_t: Label
var res_l: Label
var res_again: Button
var side := VBoxContainer.new()     # Auswahl rechts im Hauptmenü
var sel := [0, 0, 0]                # LKW, Farbe, Strecke
var truck_name: Label
var truck_text: Label
var bars := Control.new()
var swatches: Array[Button] = []
var map_name: Label
var map_text: Label
var map_pic := Control.new()
var _outlines := {}
var track: Track
var dots: Array = []
var _map_pts := PackedVector2Array()
var _steer_id := -1
var _steer_from := Vector2.ZERO
var _fingers := {}
var _note_until := 0.0

func _ready() -> void:
	var th := Theme.new()
	th.default_font = _reg
	th.default_font_size = 28
	for st: Array in [["normal", CREAM], ["hover", CREAM], ["pressed", Color("dccfb2")], ["disabled", Color(CREAM, 0.4)]]:
		th.set_stylebox(st[0], "Button", _box(st[1], 10, 26, 13))
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for c: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		th.set_color(c, "Button", INK)
	th.set_stylebox("normal", "LineEdit", _box(Color(CREAM, 0.95), 10, 18, 12))
	th.set_stylebox("focus", "LineEdit", StyleBoxEmpty.new())
	th.set_color("font_color", "LineEdit", INK)
	th.set_color("caret_color", "LineEdit", INK)
	th.set_color("font_placeholder_color", "LineEdit", Color(INK, 0.55))
	root.theme = th
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_race()
	_build_panels()
	get_viewport().size_changed.connect(_safe)
	_safe()

func _box(c: Color, r: int, px: int, py: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(r)
	s.content_margin_left = px
	s.content_margin_right = px
	s.content_margin_top = py
	s.content_margin_bottom = py
	return s

func _safe() -> void:
	# Kameraloch und runde Ecken freihalten
	if not OS.has_feature("mobile"):
		return
	var win := Vector2(DisplayServer.window_get_size())
	var r := DisplayServer.get_display_safe_area()
	var k := get_viewport().get_visible_rect().size.x / maxf(win.x, 1.0)
	root.offset_left = maxf(r.position.x * k, 0.0)
	root.offset_right = -maxf((win.x - r.end.x) * k, 0.0)

func _label(p: Node, txt: String, size: int, col := CREAM, bold := true) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_override("font", _bold if bold else _reg)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if col == CREAM:
		l.add_theme_color_override("font_shadow_color", Color(INK, 0.55))
		l.add_theme_constant_override("shadow_offset_y", 2)
		l.add_theme_constant_override("shadow_offset_x", 0)
		l.add_theme_color_override("font_outline_color", Color(INK, 0.8))
		l.add_theme_constant_override("outline_size", 0 if p is VBoxContainer else 10)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	return l

func _button(p: Node, txt: String, cb: Callable, main := false) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	if main:
		b.add_theme_stylebox_override("normal", _box(RED, 10, 26, 13))
		b.add_theme_stylebox_override("hover", _box(RED, 10, 26, 13))
		b.add_theme_stylebox_override("pressed", _box(RED.darkened(0.2), 10, 26, 13))
		for c: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(c, Color.WHITE)
	b.pressed.connect(cb)
	p.add_child(b)
	return b

func _at(c: Control, ax: float, ay: float, x: float, y: float, w: float, h: float) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = x
	c.offset_top = y
	c.offset_right = x + w
	c.offset_bottom = y + h

func _build_race() -> void:
	race.set_anchors_preset(Control.PRESET_FULL_RECT)
	race.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(race)
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.draw.connect(_draw_pad)
	race.add_child(pad)
	time_l = _label(race, "0:00,00", 58)
	_at(time_l, 0, 0, 32, 14, 300, 70)
	best_l = _label(race, "", 26)
	_at(best_l, 0, 0, 34, 78, 340, 34)
	big_l = _label(race, "", 150)
	_at(big_l, 0.5, 0.5, -400, -300, 800, 190)
	big_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_l = _label(race, "", 32)
	_at(hint_l, 0.5, 0, -300, 110, 600, 44)
	hint_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	speed_l = _label(race, "0", 66)
	_at(speed_l, 0, 0, 32, 112, 120, 80)
	gear_l = _label(race, "", 28)
	_at(gear_l, 0, 0, 122, 120, 160, 70)
	map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_at(map, 1, 0, -236, 16, 210, 170)
	map.draw.connect(_draw_map)
	race.add_child(map)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	_at(bar, 1, 0, -620, 16, 360, 60)
	bar.alignment = BoxContainer.ALIGNMENT_END
	race.add_child(bar)
	_button(bar, "Pause", func() -> void: pause.emit())
	_button(bar, "Auf die Strecke", func() -> void: reset.emit())

func _panel(id: String, left := false) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _box(Color(INK, 0.86), 16, 38, 30))
	pc.set_anchors_preset(Control.PRESET_CENTER_LEFT if left else Control.PRESET_CENTER)
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	pc.grow_horizontal = Control.GROW_DIRECTION_END if left else Control.GROW_DIRECTION_BOTH
	if left:
		pc.offset_left = 56
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.custom_minimum_size.x = 400
	pc.add_child(v)
	root.add_child(pc)
	panels[id] = pc
	pc.hide()
	return v

func _build_panels() -> void:
	var v := _panel("menu", true)
	var t := _label(v, "Holzlaster\nRallye", 72)
	t.add_theme_constant_override("line_spacing", -16)
	v.custom_minimum_size.x = 300
	_button(v, "Solo fahren", func() -> void: solo.emit(), true)
	_button(v, "Zu zweit", func() -> void: duo.emit())
	_button(v, "Ton: an", func() -> void: mute.emit(cb_text_toggle())).name = "Ton"
	_build_choice()

	v = _panel("duo", true)
	_label(v, "Zu zweit", 56)
	var info := _label(v, "Verbindet beide Handys mit demselben WLAN oder einem Hotspot. Wer eröffnet, bestimmt die Strecke.", 27, CREAM, false)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(v, "Spiel eröffnen", func() -> void: host.emit(), true)
	_button(v, "Spiel beitreten", func() -> void: search.emit())
	_button(v, "Zurück", func() -> void: cancel.emit())

	v = _panel("lobby", true)
	lobby_t = _label(v, "", 48)
	lobby_l = _label(v, "", 27, CREAM, false)
	lobby_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby_start = _button(v, "Rennen starten", func() -> void: start_race.emit(), true)
	ip_box = HBoxContainer.new()
	v.add_child(ip_box)
	ip_edit = LineEdit.new()
	ip_edit.placeholder_text = "IP des anderen Handys"
	ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	ip_box.add_child(ip_edit)
	_button(ip_box, "Verbinden", func() -> void: join.emit(ip_edit.text.strip_edges().replace(",", ".")))
	_button(v, "Zurück", func() -> void: cancel.emit())

	v = _panel("pause")
	_label(v, "Pause", 56)
	_button(v, "Weiter", func() -> void: resume.emit(), true)
	_button(v, "Neu starten", func() -> void: again.emit()).name = "Neu"
	_button(v, "Zum Menü", func() -> void: to_menu.emit())

	v = _panel("result")
	res_t = _label(v, "", 56)
	res_l = _label(v, "", 32, CREAM, false)
	res_again = _button(v, "Nochmal", func() -> void: again.emit(), true)
	_button(v, "Zum Menü", func() -> void: to_menu.emit())

	note_l = _label(root, "", 28)
	_at(note_l, 0.5, 1, -400, -150, 800, 40)
	note_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _card(p: Node) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _box(Color(INK, 0.86), 16, 22, 16))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	pc.add_child(v)
	p.add_child(pc)
	return v

## Zeile mit großen Pfeilen: ‹ Name ›
func _picker(v: Node, id: String, cb: Callable) -> Label:
	var h := HBoxContainer.new()
	v.add_child(h)
	var names := ["Zurueck", "Weiter"]
	var l: Label
	for k in 2:
		var b := _button(h, "", cb.bind(-1 if k == 0 else 1))
		b.name = id + names[k]
		b.custom_minimum_size = Vector2(68, 64)
		b.draw.connect(func() -> void:
			var c := b.size / 2
			var q := -1.0 if k == 0 else 1.0
			b.draw_colored_polygon(PackedVector2Array([c + Vector2(11 * q, 0), c + Vector2(-8 * q, -14), c + Vector2(-8 * q, 14)]), INK))
		if k == 0:
			l = _label(h, "", 40)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _build_choice() -> void:
	side.add_theme_constant_override("separation", 14)
	side.custom_minimum_size.x = 400
	side.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	side.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	side.grow_vertical = Control.GROW_DIRECTION_BOTH
	side.offset_right = -36
	root.add_child(side)
	var v := _card(side)
	truck_name = _picker(v, "LKW", func(d: int) -> void: pick_truck.emit(posmod(sel[0] + d, Catalog.TRUCKS.size())))
	truck_text = _label(v, "", 25, CREAM, false)
	truck_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	truck_text.custom_minimum_size.y = 62
	bars.custom_minimum_size = Vector2(0, 112)
	bars.draw.connect(_draw_bars)
	v.add_child(bars)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 4)
	v.add_child(h)
	for i in Catalog.PAINTS.size():
		var b := _button(h, "", func() -> void: pick_paint.emit(i))
		b.name = "Farbe%d" % i
		b.custom_minimum_size = Vector2(56, 56)
		for st: String in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		b.draw.connect(func() -> void:
			if sel[1] == i:
				b.draw_circle(b.size / 2, 26.0, CREAM)
				b.draw_circle(b.size / 2, 22.0, INK)
			b.draw_circle(b.size / 2, 18.0, Catalog.PAINTS[i]))
		swatches.append(b)
	v = _card(side)
	map_name = _picker(v, "Strecke", func(d: int) -> void: pick_map.emit(posmod(sel[2] + d, Catalog.MAPS.size())))
	h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	map_pic.custom_minimum_size = Vector2(150, 116)
	map_pic.draw.connect(_draw_outline)
	h.add_child(map_pic)
	map_text = _label(h, "", 25, CREAM, false)
	map_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	side.hide()

func show_choice(t: int, p: int, m: int, best: float) -> void:
	sel = [t, p, m]
	truck_name.text = Catalog.TRUCKS[t].name
	truck_text.text = Catalog.TRUCKS[t].text
	map_name.text = Catalog.MAPS[m].name
	map_text.text = Catalog.MAPS[m].text + "\n" + ("Bestzeit " + fmt(best) if best > 0.0 else "Noch keine Bestzeit")
	bars.queue_redraw()
	map_pic.queue_redraw()
	for b in swatches:
		b.queue_redraw()

func _draw_bars() -> void:
	var names := ["Tempo", "Antritt", "Wendigkeit", "Halt"]
	var vals: Array = Catalog.TRUCKS[sel[0]].bars
	for i in 4:
		var y := i * 28.0 + 14.0
		bars.draw_string(_reg, Vector2(0, y + 8), names[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 24, CREAM)
		var w := bars.size.x - 118.0
		bars.draw_rect(Rect2(118, y - 5, w, 10), Color(CREAM, 0.2))
		bars.draw_rect(Rect2(118, y - 5, w * vals[i], 10), Color("e0a52c"))

func _draw_outline() -> void:
	var m: int = sel[2]
	if not _outlines.has(m):
		var src: Array = Catalog.MAPS[m].points
		var line := PackedVector2Array()
		var n := src.size()
		for i in n:
			for k in 6:
				var c: Vector2 = src[i]
				var q := c.cubic_interpolate(src[(i + 1) % n], src[posmod(i - 1, n)], src[(i + 2) % n], k / 6.0)
				line.append(Vector2((q.x + 350.0) / 700.0 * 150.0, (q.y + 270.0) / 540.0 * 116.0))
		line.append(line[0])
		_outlines[m] = line
	map_pic.draw_polyline(_outlines[m], CREAM, 4.0, true)
	map_pic.draw_circle(_outlines[m][0], 6.0, RED)

func cb_text_toggle() -> bool:
	var b: Button = panels["menu"].find_child("Ton", true, false)
	var off := b.text == "Ton: an"
	b.text = "Ton: aus" if off else "Ton: an"
	return off

func show_panel(id: String) -> void:
	for k: String in panels:
		panels[k].visible = k == id
	side.visible = id == "menu"
	race.visible = id in ["", "pause", "result"]
	pad.visible = id == ""
	touch_on = id == ""
	if not touch_on:
		_fingers.clear()
		_steer_id = -1
		_update_touch()

func note(txt: String, sec := 4.0) -> void:
	note_l.text = txt
	_note_until = Time.get_ticks_msec() / 1000.0 + sec

func set_track(t: Track) -> void:
	track = t
	_map_pts.clear()
	for i in range(0, t.pts.size(), 8):
		_map_pts.append(_map_xy(t.pts[i]))
	_map_pts.append(_map_pts[0])

func _map_xy(p: Vector2) -> Vector2:
	return Vector2((p.x + 345.0) / 700.0 * 210.0, (p.y + 270.0) / 540.0 * 162.0 + 4.0)

func _draw_map() -> void:
	if _map_pts.size() < 3:
		return
	map.draw_polyline(_map_pts, Color(INK, 0.6), 9.0, true)
	map.draw_polyline(_map_pts, CREAM, 4.0, true)
	map.draw_circle(_map_pts[0], 5.0, INK)
	for d: Array in dots:
		map.draw_circle(_map_xy(d[0]), 9.0, CREAM)
		map.draw_circle(_map_xy(d[0]), 7.0, d[1])

static func fmt(t: float) -> String:
	var c := int(round(t * 100.0))
	return "%d:%02d,%02d" % [c / 6000, (c / 100) % 60, c % 100]

func _process(_dt: float) -> void:
	if note_l.text != "" and Time.get_ticks_msec() / 1000.0 > _note_until:
		note_l.text = ""
	if race.visible:
		map.queue_redraw()
		pad.queue_redraw()

# --- Touch ------------------------------------------------------------------

func _gas_c() -> Vector2:
	return Vector2(pad.size.x - 128, pad.size.y - 138)

func _brake_c() -> Vector2:
	return Vector2(pad.size.x - 330, pad.size.y - 112)

func _steer_c() -> Vector2:
	return Vector2(236, pad.size.y - 120)

func _draw_pad() -> void:
	var c := _steer_c()
	pad.draw_line(c - Vector2(130, 0), c + Vector2(130, 0), Color(INK, 0.35), 84.0)
	for s: float in [-1.0, 1.0]:
		pad.draw_circle(c + Vector2(130 * s, 0), 42.0, Color(INK, 0.35))
		var q := c + Vector2(146 * s, 0)
		pad.draw_colored_polygon(PackedVector2Array([q + Vector2(14 * s, 0), q + Vector2(-8 * s, -17), q + Vector2(-8 * s, 17)]), CREAM)
	pad.draw_circle(c + Vector2(steer * 110, 0), 50.0, CREAM if _steer_id >= 0 else Color(CREAM, 0.8))
	for b: Array in [[_gas_c(), 98.0, gas, "Gas", Color("3f7f5f")], [_brake_c(), 76.0, brake, "Bremse", RED]]:
		pad.draw_circle(b[0], b[1] + 5.0, Color(CREAM, 0.75))
		pad.draw_circle(b[0], b[1], b[4] if b[2] else Color(b[4].darkened(0.08), 0.92))
		var w := _bold.get_string_size(b[3], HORIZONTAL_ALIGNMENT_LEFT, -1, 36).x
		pad.draw_string(_bold, b[0] + Vector2(-w / 2, 12), b[3], HORIZONTAL_ALIGNMENT_LEFT, -1, 36, Color.WHITE)

func _unhandled_input(e: InputEvent) -> void:
	if not touch_on:
		return
	var off := root.get_global_rect().position
	if e is InputEventScreenTouch:
		var p: Vector2 = e.position - off
		if e.pressed:
			if p.x < pad.size.x * 0.45 and _steer_id < 0:
				_steer_id = e.index
				_steer_from = p
			elif p.x >= pad.size.x * 0.45:
				_fingers[e.index] = p
		else:
			_fingers.erase(e.index)
			if e.index == _steer_id:
				_steer_id = -1
				steer = 0.0
	elif e is InputEventScreenDrag:
		var p: Vector2 = e.position - off
		if e.index == _steer_id:
			# Mitwandern, damit Gegenlenken sofort greift
			var dx := clampf(p.x - _steer_from.x, -125.0, 125.0)
			_steer_from.x = p.x - dx
			steer = dx / 125.0
		elif _fingers.has(e.index):
			_fingers[e.index] = p
	_update_touch()

func _update_touch() -> void:
	gas = false
	brake = false
	if _steer_id < 0:
		steer = 0.0
	for p: Vector2 in _fingers.values():
		if p.distance_to(_gas_c()) - 98.0 < p.distance_to(_brake_c()) - 76.0:
			gas = true
		else:
			brake = true
