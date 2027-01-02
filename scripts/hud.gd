class_name Hud
extends CanvasLayer
## Menüs, Anzeigen und Touch-Steuerung.

signal solo
signal duo
signal campaign
signal bump(on: bool)
signal scan
signal scan_stop
signal lobby
signal pick_stage(i: int)
signal go_stage
signal brief_back
signal gearbox(manual: bool)
signal shift(d: int)
signal pick_truck(i: int)
signal pick_paint(i: int)
signal pick_map(i: int)
signal host
signal host_online
signal join_online(code: String)
signal search
signal join(ip: String)
signal cancel
signal rename(to: String)
signal start_race
signal reset
signal pause
signal resume
signal to_menu
signal again
signal mute(on: bool)
signal vibrate(on: bool)
signal notch(k: int)     # Lenkregler rastet: -4..4

const INK := Color("16211f")
const CREAM := Color("f6f0e2")
const RED := Color("c5402e")
const ONLINE_TEXT := "Eröffne einen Raum und schick den Code weiter. Oder gib den Code ein, den du bekommen hast."

var steer := 0.0
var gas := false
var brake := false
var drift := false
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
var load_l: Label
var rpm_c := Control.new()
var rpm := 0.0
var manual := false
var gear_hint: Label
var shift_box := VBoxContainer.new()
var web := OS.has_feature("web")
var keys := not OS.has_feature("mobile")   # PC: Tastatur statt Touch-Knöpfe
var chap := 0
var stars: Array = []
var chap_name: Label
var chap_text: Label
var chap_stars: Label
var stage_btns: Array[Button] = []
var camp_info: Label
var brief_t: Label
var brief_l: Label
var brief_goal: Label
var brief_go: Button
var brief_back_b: Button
var res_stars := Control.new()
var res_star_n := -1
var res_next: Button
var lobby_camp: Button
var lobby_scan: Button
var lobby_bt: Label
var lobby_bump: Button
var lobby_back: Button
var lobby_copy: Button
var room := ""            # Raumcode, solange online
var map_card: Control
var linked := false      # in der Lobby mit jemandem verbunden
var bump_b: Button
var bump_on := true
var qr_card := PanelContainer.new()
var qr_c := Control.new()
var qr_m := PackedByteArray()
var scan_pic := TextureRect.new()
var scan_l: Label
var big_l: Label
var hint_l: Label
var note_l: Label
var reset_b: Button
var version_l: Label
var lobby_t: Label
var lobby_l: Label
var ip_box: HBoxContainer
var ip_edit: LineEdit
var code_edit: LineEdit
var code_pad: PanelContainer   # Tasten zum Antippen, im Browser klappt die Handytastatur nicht auf
var name_pad: PanelContainer
var name_edit: LineEdit
var name_bs: Array[Button] = []
var _name_back := "duo"
var online_l: Label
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
var _steering := false    # eigener Merker, weil Safari auch negative Fingernummern vergibt
var _steer_id := 0
var _steer_from := Vector2.ZERO
var _notch := 0           # zuletzt gemeldete Raste, 99 = dazwischen
var vib_on := true
var vib_b: Button
var _fingers := {}
var _note_until := 0.0

func _ready() -> void:
	set_process_input(web or not keys)   # am PC bleibt es bei der Tastatur
	if web:   # Startwert, danach entscheidet die erste echte Eingabe
		keys = not bool(JavaScriptBridge.eval("matchMedia('(pointer: coarse)').matches", true))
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
	load_l = _label(race, "", 28)
	_at(load_l, 0, 0, 34, 190, 340, 40)
	rpm_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_at(rpm_c, 0, 0, 34, 232, 210, 16)
	rpm_c.draw.connect(func() -> void:
		if not manual:
			return
		rpm_c.draw_rect(Rect2(0, 0, 200, 14), Color(INK, 0.7))
		rpm_c.draw_rect(Rect2(110, 0, 71, 14), Color("3f7f5f", 0.8))
		rpm_c.draw_rect(Rect2(181, 0, 19, 14), Color(RED, 0.9))
		rpm_c.draw_rect(Rect2(clampf(rpm / 1.05, 0, 1) * 194.0, -4, 6, 22), CREAM))
	race.add_child(rpm_c)
	# Hoch/Runter für Touch bei Handschaltung
	_at(shift_box, 0, 1, 24, -400, 90, 180)
	shift_box.add_theme_constant_override("separation", 12)
	race.add_child(shift_box)
	for d: int in [1, -1]:
		var b := _button(shift_box, "+" if d > 0 else "–", func() -> void: shift.emit(d))
		b.name = "GangHoch" if d > 0 else "GangRunter"
		b.custom_minimum_size = Vector2(84, 80)
		b.add_theme_font_size_override("font_size", 44)
	map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_at(map, 1, 0, -236, 16, 210, 170)
	map.draw.connect(_draw_map)
	race.add_child(map)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	_at(bar, 1, 0, -700, 16, 440, 60)
	bar.alignment = BoxContainer.ALIGNMENT_END
	race.add_child(bar)
	_button(bar, "Pause", func() -> void: pause.emit())
	reset_b = _button(bar, "Auf die Strecke", func() -> void: reset.emit())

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
	_button(v, "Kampagne", func() -> void: campaign.emit())
	_button(v, "Zu zweit", func() -> void: duo.emit())
	var gb := _button(v, "Automatik", func() -> void: gearbox.emit(not manual))
	gb.name = "Schaltung"
	gear_hint = _label(v, "", 24, CREAM, false)
	gear_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sr := HBoxContainer.new()
	v.add_child(sr)
	var tb := _button(sr, "Ton: an", func() -> void: mute.emit(cb_text_toggle()))
	tb.name = "Ton"
	tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vib_b = _button(sr, "Vibration: an", func() -> void: vibrate.emit(not vib_on))
	vib_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vib_b.visible = OS.has_feature("mobile")
	_build_choice()

	v = _panel("duo", true)
	_label(v, "Zu zweit", 56)
	var info := _label(v, "Nebeneinander per WLAN, Hotspot oder Bluetooth, sonst online über das Internet. Wer eröffnet, bestimmt Strecke und Kollision.", 27, CREAM, false)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(v, "Spiel eröffnen", func() -> void: host.emit(), true)
	_button(v, "Spiel beitreten", func() -> void: search.emit())
	_button(v, "Online fahren", func() -> void: show_online(ONLINE_TEXT))
	bump_b = _button(v, "Kollision: an", func() -> void: bump.emit(not bump_on))
	_name_button(v)
	_button(v, "Zurück", func() -> void: cancel.emit())

	v = _panel("online", true)
	_label(v, "Online fahren", 56)
	online_l = _label(v, "", 27, CREAM, false)
	online_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(v, "Raum eröffnen", func() -> void: host_online.emit(), true)
	var cb := HBoxContainer.new()
	v.add_child(cb)
	code_edit = LineEdit.new()
	code_edit.placeholder_text = "Code"
	code_edit.max_length = 8
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.text_submitted.connect(func(t: String) -> void: join_online.emit(t))
	cb.add_child(code_edit)
	_button(cb, "Beitreten", func() -> void: join_online.emit(code_edit.text))
	_name_button(v)
	_button(v, "Zurück", func() -> void:
		if web: cancel.emit()
		else: duo.emit())

	v = _panel("lobby", true)
	lobby_t = _label(v, "", 48)
	lobby_l = _label(v, "", 27, CREAM, false)
	lobby_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby_bt = _label(v, "", 24, Color("9cc3e6"), false)
	lobby_start = _button(v, "Rennen starten", func() -> void: start_race.emit(), true)
	lobby_bump = _button(v, "Kollision: an", func() -> void: bump.emit(not bump_on))
	lobby_camp = _button(v, "Kampagne zu zweit", func() -> void: campaign.emit())
	lobby_scan = _button(v, "QR-Code scannen", func() -> void: scan.emit(), true)
	ip_box = HBoxContainer.new()
	v.add_child(ip_box)
	ip_edit = LineEdit.new()
	ip_edit.placeholder_text = "IP des anderen Geräts"
	ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	ip_box.add_child(ip_edit)
	_button(ip_box, "Verbinden", func() -> void: join.emit(ip_edit.text.strip_edges().replace(",", ".")))
	lobby_copy = _button(v, "Code kopieren", func() -> void:
		DisplayServer.clipboard_set(room)
		lobby_copy.text = "Kopiert")
	lobby_back = _button(v, "Zurück", func() -> void: cancel.emit())

	v = _panel("pause")
	_label(v, "Pause", 56)
	_button(v, "Weiter", func() -> void: resume.emit(), true)
	_button(v, "Neu starten", func() -> void: again.emit()).name = "Neu"
	_button(v, "Zur Lobby", func() -> void: lobby.emit()).name = "Lobby"
	_button(v, "Zum Menü", func() -> void: to_menu.emit()).name = "Raus"

	v = _panel("result")
	res_t = _label(v, "", 56)
	res_stars.custom_minimum_size = Vector2(0, 62)
	res_stars.draw.connect(func() -> void: _draw_stars(res_stars, res_star_n, 27.0))
	v.add_child(res_stars)
	res_l = _label(v, "", 32, CREAM, false)
	res_next = _button(v, "Weiter", func() -> void: campaign.emit(), true)
	res_again = _button(v, "Nochmal", func() -> void: again.emit(), true)
	_button(v, "Zur Lobby", func() -> void: lobby.emit()).name = "Lobby"
	_button(v, "Zum Menü", func() -> void: to_menu.emit()).name = "Raus"

	# QR-Code des Gastgebers, rechts groß im Bild
	qr_card.add_theme_stylebox_override("panel", _box(Color.WHITE, 16, 28, 28))
	qr_card.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	qr_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	qr_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	qr_card.offset_right = -60
	var qv := VBoxContainer.new()
	qr_card.add_child(qv)
	qr_c.custom_minimum_size = Vector2(420, 420)
	qr_c.draw.connect(func() -> void:
		var u := 20.0
		for i in qr_m.size():
			if qr_m[i]:
				qr_c.draw_rect(Rect2((i % QR.N) * u, (i / QR.N) * u, u + 0.5, u + 0.5), Color.BLACK))
	qv.add_child(qr_c)
	var ql := _label(qv, "Mit dem anderen Handy scannen", 28, INK, true)
	ql.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(qr_card)
	qr_card.hide()
	_build_name()
	_build_pads()
	v = _panel("scan")
	v.custom_minimum_size.x = 640
	scan_l = _label(v, "", 28, CREAM, false)
	scan_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scan_pic.custom_minimum_size = Vector2(640, 440)
	scan_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scan_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	v.add_child(scan_pic)
	_button(v, "Zurück", func() -> void: scan_stop.emit())
	_build_campaign()

	version_l = _label(root, "Version %s · Build %d · %s" % [BuildInfo.VERSION, BuildInfo.BUILD, BuildInfo.DATE], 22, CREAM, false)
	_at(version_l, 0.5, 1, -250, -38, 500, 30)
	version_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_l = _label(root, "", 28)
	_at(note_l, 0.5, 1, -400, -150, 800, 40)
	note_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

## Karte mit Tasten für ein Textfeld
func _build_pad(title: String, e: LineEdit, letters: String, cols: int, type: Callable) -> PanelContainer:
	var v := _card(root)
	var pc: PanelContainer = v.get_parent()
	pc.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	pc.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	pc.offset_right = -36
	pc.hide()
	_label(v, title, 32)
	var g := GridContainer.new()
	g.columns = cols
	v.add_child(g)
	for c in letters:
		_code_key(g, c, func() -> void: type.call(c))
	_button(v, "Löschen", func() -> void:
		e.text = e.text.left(-1)
		e.caret_column = 99)
	return pc

func _build_pads() -> void:
	code_pad = _build_pad("Code antippen", code_edit, Net.LETTERS, 8, func(c: String) -> void:
		if code_edit.text.length() < 5:
			code_edit.text += c
			code_edit.caret_column = 9)
	_label(code_pad.get_child(0), "I, O, 0 und 1 kommen in Codes nicht vor.", 24, CREAM, false)
	name_pad = _build_pad("Name antippen", name_edit, "ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÜß0123456789- ", 9, func(c: String) -> void:
		var t := name_edit.text
		if t.length() < Rufname.LONGEST:   # Wortanfänge groß, der Rest klein
			name_edit.text += c if t == "" or t.right(1) in " -" else c.to_lower()
			name_edit.caret_column = 99)   # falls danach auf einer echten Tastatur weitergetippt wird

func _show_pads() -> void:
	var touch := web and not keys
	code_pad.visible = touch and panels["online"].visible
	name_pad.visible = touch and panels["name"].visible

func _name_button(v: Node) -> void:
	name_bs.append(_button(v, "", func() -> void:
		_name_back = "online" if panels["online"].visible else "duo"
		show_panel("name")))

func show_name(t: String) -> void:
	name_edit.text = t
	for b in name_bs:
		b.text = "Name: " + t if t != "" else "Name eingeben"

func _build_name() -> void:
	var v := _panel("name", true)
	# Oben statt mittig, sonst verdeckt die Handytastatur das Feld
	var pc := panels["name"] as PanelContainer
	pc.set_anchors_preset(Control.PRESET_TOP_LEFT)
	pc.grow_vertical = Control.GROW_DIRECTION_END
	pc.offset_top = 36
	_label(v, "Dein Name", 56)
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Ohne Namen"
	name_edit.max_length = Rufname.LONGEST
	v.add_child(name_edit)
	var done := func(_t := "") -> void:
		rename.emit(name_edit.text)
		show_panel(_name_back)
	name_edit.text_submitted.connect(done)
	_button(v, "Fertig", done, true)
	var l := _label(v, "Freiwillig. Nur dein Mitfahrer sieht ihn.", 27, CREAM, false)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _code_key(p: Node, t: String, cb: Callable) -> void:
	var b := _button(p, t if t != " " else "Leer", cb)
	b.name = "Taste" + t
	if t == " ":
		b.add_theme_font_size_override("font_size", 22)
	b.custom_minimum_size = Vector2(62, 72)
	for st: String in ["normal", "hover", "pressed"]:   # schmaler als normale Knöpfe
		b.add_theme_stylebox_override(st, _box(Color("dccfb2") if st == "pressed" else CREAM, 10, 4, 4))

func _draw_stars(c: Control, n: int, r: float) -> void:
	for i in 3:
		var o := Vector2(r + i * r * 2.3, c.size.y / 2)
		var p := PackedVector2Array()
		for k in 10:
			p.append(o + Vector2.UP.rotated(k * TAU / 10) * (r if k % 2 == 0 else r * 0.45))
		c.draw_colored_polygon(p, Color("e0a52c") if i < n else Color(CREAM, 0.22))

func _build_campaign() -> void:
	var v := _panel("campaign")
	v.custom_minimum_size.x = 860
	v.add_theme_constant_override("separation", 10)
	chap_name = _picker(v, "Kapitel", func(d: int) -> void: show_campaign(posmod(chap + d, Campaign.CHAPTERS.size()), stars))
	chap_text = _label(v, "", 28, CREAM, false)
	chap_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chap_text.custom_minimum_size.y = 72
	# Oben fest, damit die Pfeile bei mehr Etappen nicht verrutschen
	var pc := panels["campaign"] as PanelContainer
	pc.set_anchors_preset(Control.PRESET_CENTER_TOP)
	pc.grow_vertical = Control.GROW_DIRECTION_END
	pc.offset_top = 24
	for k in 5:
		var b := _button(v, "", func() -> void: pick_stage.emit(Campaign.of(chap)[k]))
		b.name = "Etappe%d" % k
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 72
		b.draw.connect(func() -> void:
			if b.disabled:
				return
			var n: int = stars[Campaign.of(chap)[k]]
			for i in 3:
				var o := Vector2(b.size.x - 130 + i * 46, b.size.y / 2)
				var p := PackedVector2Array()
				for q in 10:
					p.append(o + Vector2.UP.rotated(q * TAU / 10) * (19.0 if q % 2 == 0 else 8.5))
				b.draw_colored_polygon(p, Color("d08f12") if i < n else Color(INK, 0.18)))
		stage_btns.append(b)
	camp_info = _label(v, "", 26, CREAM, false)
	_button(v, "Zurück", func() -> void: brief_back.emit()).name = "KampagneZurueck"
	v = _panel("brief")
	v.custom_minimum_size.x = 680
	brief_t = _label(v, "", 52)
	brief_l = _label(v, "", 30, CREAM, false)
	brief_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief_goal = _label(v, "", 30, Color("f0c25a"), false)
	brief_go = _button(v, "Los geht’s", func() -> void: go_stage.emit(), true)
	brief_back_b = _button(v, "Zurück", func() -> void: campaign.emit())

func unlocked(c: int) -> bool:
	if c == 0:
		return true
	var n := 0
	for i in Campaign.of(c - 1):
		n += int(stars[i])
	return n >= Campaign.NEED and unlocked(c - 1)

func show_campaign(c: int, st: Array) -> void:
	chap = c
	stars = st
	var ch: Dictionary = Campaign.CHAPTERS[c]
	var open := unlocked(c)
	chap_name.text = "%s · %s" % [ch.year, ch.title]
	chap_text.text = ch.text if open else "Noch verschlossen. Sammle im vorigen Kapitel %d Sterne." % Campaign.NEED
	var sum := 0
	for s in st:
		sum += int(s)
	camp_info.text = "%d von %d Sternen" % [sum, st.size() * 3]
	var all := Campaign.of(c)
	for k in 5:
		stage_btns[k].visible = k < all.size()
		if k >= all.size():
			continue
		var i := all[k]
		var s: Dictionary = Campaign.stage(i)
		stage_btns[k].custom_minimum_size.y = 72 if all.size() < 5 else 56
		var wait := i == Campaign.SELBST and not Campaign.record_ok()
		stage_btns[k].disabled = not open or wait
		stage_btns[k].text = "%d.  %s   (%s)" % [k + 1, s.title, Campaign.goal_name(i) if not wait or not open else "erst Etappe %d mit 2 Sternen" % k]
		stage_btns[k].queue_redraw()
	show_panel("campaign")

func show_qr(text: String) -> void:
	qr_m = QR.encode(text)
	qr_c.queue_redraw()
	qr_card.show()

func show_brief(i: int, can_start: bool) -> void:
	var s: Dictionary = Campaign.stage(i)
	brief_t.text = s.title
	brief_l.text = s.text + "\n\n%s%s · %s · %s" % [Catalog.MAPS[s.map].name, " rückwärts" if s.rev else "", {"klar": "klares Wetter", "nebel": "Nebel", "regen": "eisig und rutschig" if Catalog.MAPS[s.map].theme == "winter" else "nass und rutschig", "nacht": "Nacht", "abend": "Abendsonne"}[s.sky], Catalog.TRUCKS[s.truck].name]
	brief_goal.text = Campaign.goal_text(i)
	brief_go.visible = can_start
	brief_back_b.visible = can_start
	show_panel("brief")

func show_bt(t: String) -> void:
	lobby_bt.visible = t != "" and OS.has_feature("android")
	lobby_bt.text = "Bluetooth: " + t

func show_penalty(s: int) -> void:
	reset_b.text = "Auf die Strecke +%d s" % s

func show_bump(on: bool) -> void:
	bump_on = on
	bump_b.text = "Kollision: an" if on else "Kollision: aus"
	lobby_bump.text = bump_b.text

## Knöpfe in Pause und Ergebnis: Mit laufender Sitzung bleibt man zusammen
func show_session(on: bool) -> void:
	for id: String in ["pause", "result"]:
		panels[id].find_child("Lobby", true, false).visible = on
		panels[id].find_child("Raus", true, false).text = "Verbindung trennen" if on else "Zum Menü"

func show_online(msg: String) -> void:
	online_l.text = msg
	show_panel("online")

## Lobby je nach Lage: wartend/suchend (linked = false) oder verbunden
func show_lobby(is_linked: bool, is_host: bool, can_scan: bool) -> void:
	linked = is_linked
	lobby_start.visible = linked
	lobby_camp.visible = linked and is_host
	lobby_bump.visible = linked and is_host
	lobby_scan.visible = not linked and can_scan
	ip_box.visible = not linked and not is_host and room == ""
	lobby_scan.visible = lobby_scan.visible and room == ""
	lobby_copy.visible = not linked and is_host and room != ""
	lobby_copy.text = "Code kopieren"
	lobby_back.text = "Verbindung trennen" if linked else "Zurück"
	map_card.visible = not linked or is_host
	show_panel("lobby")
	if linked:
		qr_card.hide()

func show_gearbox(m: bool) -> void:
	manual = m
	panels["menu"].find_child("Schaltung", true, false).text = "Handschaltung" if m else "Automatik"
	gear_hint.text = "Mehr Kraft, wenn du gut schaltest" if m else "Schaltet früh und fährt entspannt"
	_show_pad()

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
	map_card = v.get_parent()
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

func show_vibration(on: bool) -> void:
	vib_on = on
	vib_b.text = "Vibration: an" if on else "Vibration: aus"

## Meldet, wenn der Regler über eine Raste (alle 25 %) gezogen wird. Die Lenkung selbst
## bleibt stufenlos. Dieselbe Raste klickt erst wieder, wenn er deutlich weg war.
func _click(from: float, to: float) -> void:
	if absf(to * 4.0 - _notch) > 0.4:
		_notch = 99
	var k := int(floorf(to * 4.0 + 0.001)) if to > from else int(ceilf(to * 4.0 - 0.001))
	if to != from and k != _notch and (k - from * 4.0) * signf(to - from) >= -0.001:
		_notch = k
		notch.emit(k)

func show_panel(id: String) -> void:
	for k: String in panels:
		panels[k].visible = k == id
	if id == "menu":
		map_card.show()
	side.visible = id == "menu" or (id == "lobby" and linked)
	version_l.visible = id in ["menu", "duo", "online", "name", "lobby"]
	if id != "lobby":
		qr_card.hide()
	_show_pads()
	if web and id in ["online", "name"]:   # mit echter Tastatur gleich lostippen
		(code_edit if id == "online" else name_edit).edit()
	race.visible = id in ["", "pause", "result"]
	touch_on = id == ""
	_show_pad()
	if not touch_on:
		_fingers.clear()
		_steering = false
		_update_touch()

func _show_pad() -> void:
	pad.visible = touch_on and not keys
	shift_box.visible = manual and touch_on and not keys

## Im Browser lässt sich nicht verlässlich erfragen, ob Handy oder PC (iPads melden sich als
## Mac). Also zeigt es die Eingabe: Finger = Touch-Knöpfe, Taste oder Controller = keine.
## Im Menü gilt das nur im Browser, in der App meldet sich auch die Handytastatur als Taste.
func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.device != InputEvent.DEVICE_ID_EMULATION:
		use_keys(false)
	elif e is InputEventKey and (touch_on or web) and e.keycode not in [KEY_VOLUMEUP, KEY_VOLUMEDOWN, KEY_VOLUMEMUTE, KEY_BACK]:
		use_keys(true)
	elif touch_on and (e is InputEventJoypadButton or e is InputEventJoypadMotion and absf(e.axis_value) > 0.5 and e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]):
		use_keys(true)

func use_keys(on: bool) -> void:
	if keys != on:
		keys = on
		_show_pad()
		_show_pads()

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
		rpm_c.queue_redraw()
		pad.queue_redraw()

# --- Touch ------------------------------------------------------------------

func _gas_c() -> Vector2:
	return Vector2(pad.size.x - 128, pad.size.y - 138)

func _brake_c() -> Vector2:
	return Vector2(pad.size.x - 330, pad.size.y - 112)

func _drift_c() -> Vector2:
	return Vector2(pad.size.x - 116, pad.size.y - 330)

func _steer_c() -> Vector2:
	return Vector2(236, pad.size.y - 120)

func _draw_pad() -> void:
	var c := _steer_c()
	pad.draw_line(c - Vector2(130, 0), c + Vector2(130, 0), Color(INK, 0.35), 84.0)
	for s: float in [-1.0, 1.0]:
		pad.draw_circle(c + Vector2(130 * s, 0), 42.0, Color(INK, 0.35))
		var q := c + Vector2(146 * s, 0)
		pad.draw_colored_polygon(PackedVector2Array([q + Vector2(14 * s, 0), q + Vector2(-8 * s, -17), q + Vector2(-8 * s, 17)]), CREAM)
	# Rasten: gefüllt bis dorthin, wo der Regler gerade steht
	for k in range(-4, 5):
		var on := k == 0 or (steer * signi(k) >= absi(k) * 0.25 - 0.001)
		var from := c + Vector2(k * 27.5, -58)
		var to := c + Vector2(k * 27.5, -72 if k % 4 else -80)
		pad.draw_line(from + Vector2(0, 3), to - Vector2(0, 3), Color(INK, 0.75), 13.0)
		pad.draw_line(from, to, Color("f0a830") if on else CREAM, 7.0)
	pad.draw_circle(c + Vector2(steer * 110, 0), 50.0, CREAM if _steering else Color(CREAM, 0.8))
	for b: Array in [[_gas_c(), 98.0, gas, "Gas", Color("3f7f5f")], [_brake_c(), 76.0, brake, "Bremse", RED], [_drift_c(), 74.0, drift, "Drift", Color("c98a1e")]]:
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
			if p.x < pad.size.x * 0.45 and not _steering:
				_steering = true
				_steer_id = e.index
				_steer_from = p
				_notch = 0
			elif p.x >= pad.size.x * 0.45:
				_fingers[e.index] = p
		else:
			_fingers.erase(e.index)
			if _steering and e.index == _steer_id:
				_steering = false
				steer = 0.0
	elif e is InputEventScreenDrag:
		var p: Vector2 = e.position - off
		if _steering and e.index == _steer_id:
			# Mitwandern, damit Gegenlenken sofort greift
			var dx := clampf(p.x - _steer_from.x, -125.0, 125.0)
			_steer_from.x = p.x - dx
			var was := steer
			steer = dx / 125.0
			_click(was, steer)
		elif _fingers.has(e.index):
			_fingers[e.index] = p
	_update_touch()

func _update_touch() -> void:
	gas = false
	brake = false
	drift = false
	if not _steering:
		steer = 0.0
	for p: Vector2 in _fingers.values():
		var g := p.distance_to(_gas_c()) - 98.0
		var b := p.distance_to(_brake_c()) - 76.0
		var d := p.distance_to(_drift_c()) - 74.0
		if d < g and d < b:   # Drift gibt gleichzeitig Gas: ein Daumen reicht
			drift = true
			gas = true
		elif g < b:
			gas = true
		else:
			brake = true
