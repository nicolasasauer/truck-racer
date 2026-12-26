class_name Scanner
extends Node
## Liest QR-Codes mit der Handykamera. Bild -> kleiner Viewport -> QR.decode im Hintergrund.

signal found(id: int, ips: PackedStringArray)
signal trouble(msg: String)

var view := SubViewport.new()     # auch als Vorschau nutzbar
var _pic := TextureRect.new()
var _tex := CameraTexture.new()
var _feed: CameraFeed
var _on := false
var _task := -1
var _result := ""
var _wait := 0.0
var _asked := false
var _retry := 0.0
var _since := 0.0
var _run := 0          # alte Ergebnisse früherer Scans verwerfen
var _dead := 0.0       # Sekunden ohne lebendes Bild

func _ready() -> void:
	view.size = Vector2i(560, 420)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.transparent_bg = false
	add_child(view)
	_pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_SCALE
	var sh := Shader.new()   # nur Helligkeit (Y-Ebene) anzeigen
	sh.code = "shader_type canvas_item;\nvoid fragment() { COLOR = vec4(vec3(texture(TEXTURE, UV).r), 1.0); }"
	var m := ShaderMaterial.new()
	m.shader = sh
	_pic.material = m
	view.add_child(_pic)

static func possible() -> bool:
	return OS.has_feature("android")

func start() -> void:
	_on = true
	_asked = false
	_retry = 0.0
	_since = 0.0
	_result = ""
	_run += 1
	_dead = 0.0
	_wait = 0.3
	CameraServer.monitoring_feeds = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS

func stop() -> void:
	_on = false
	_run += 1
	_close()
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _close() -> void:
	_pic.texture = null
	if _feed:
		_feed.feed_is_active = false
		_feed = null

func _open() -> void:
	if not OS.get_granted_permissions().has("android.permission.CAMERA"):
		if not _asked:
			_asked = true
			OS.request_permission("android.permission.CAMERA")
		elif _since > 25.0:
			trouble.emit("Ohne Kamera-Erlaubnis geht es nicht. Gib stattdessen die IP ein.")
			stop()
		return
	var pick: CameraFeed
	for f in CameraServer.feeds():
		if pick == null or (f.get_position() == CameraFeed.FEED_BACK and pick.get_position() != CameraFeed.FEED_BACK):
			pick = f
	if pick == null:
		if _since > 25.0:
			trouble.emit("Keine Kamera gefunden. Gib stattdessen die IP ein.")
			stop()
		return
	var best := -1
	var score := 1e9
	var fm := pick.get_formats()
	for i in fm.size():
		var w: float = fm[i].width
		var h: float = fm[i].height
		if w < 480 or h < 360:
			continue
		var s := absf(w * h - 800.0 * 600.0) + (0.0 if String(fm[i].format).to_upper().contains("YUV") else 1e8)
		if s < score:
			score = s
			best = i
	if best < 0:
		return
	view.size = Vector2i(560, int(560.0 * fm[best].height / fm[best].width))
	pick.set_format(best, {})
	pick.feed_is_active = true
	if pick.feed_is_active:
		_feed = pick
		_tex = CameraTexture.new()   # frische Textur, sonst bleibt beim zweiten Scan das alte Bild stehen
		_tex.camera_feed_id = pick.get_id()
		_tex.which_feed = CameraServer.FEED_Y_IMAGE
		_tex.camera_is_active = true
		_pic.texture = _tex

func _process(dt: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		var code := QR.unpack(_result)
		if _on and code.size() > 0:
			stop()
			found.emit(code[0], code[1])
			return
	if not _on:
		return
	_since += dt
	if _feed == null:
		_retry -= dt
		if _retry <= 0.0:
			_retry = 0.5
			_open()
		return
	_wait -= dt
	if _wait <= 0.0 and _task < 0:
		_wait = 0.12
		var im := view.get_texture().get_image()
		# Liefert die Kamera nur eine leere Fläche, neu öffnen
		_dead = _dead + 0.12 if _flat(im) else 0.0
		if _dead > 2.5:
			_dead = 0.0
			_retry = 0.4
			_close()
			return
		scan(im)

func scan(im: Image) -> void:
	if im == null or im.is_empty():
		return
	im.convert(Image.FORMAT_L8)
	var px := im.get_data()
	var w := im.get_width()
	var h := im.get_height()
	var run := _run
	_task = WorkerThreadPool.add_task(func() -> void:
		var s := QR.decode(px, w, h)
		if run == _run:
			_result = s)

static func _flat(im: Image) -> bool:
	if im == null or im.is_empty():
		return true
	var lo := 1.0
	var hi := 0.0
	for y in 6:
		for x in 8:
			var v := im.get_pixel(im.get_width() * (x * 2 + 1) / 16, im.get_height() * (y * 2 + 1) / 12).r
			lo = minf(lo, v)
			hi = maxf(hi, v)
	return hi - lo < 0.012
