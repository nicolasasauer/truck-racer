class_name WebLink
extends RefCounted
## WebSocket-Leitung zum Vermittlungsserver, für Räume mit einem Browser (dort gibt es kein UDP).
## Für BtPeer sieht sie aus wie BtLink: state(), send(), take(), stop(). Das Protokoll steht oben
## in server/src/main.rs.

signal answer(words: PackedStringArray)   # alles außer GAST und WEG

const ALIVE := 3000        # ms zwischen Lebenszeichen, der Server trennt nach 20 s Stille
const JAM := 2048          # Bytes Rückstau, ab dann fallen LKW-Positionen weg statt sich zu verspäten

var partner := false       # der andere ist auf dieser Leitung da
var _ws: WebSocketPeer
var _hello := ""
var _inbox := PackedByteArray()
var _said := 0
var _closing: Array = []   # zu schließende Leitungen brauchen noch ein paar Aufrufe von poll()

func open(url: String, hello: String) -> void:
	stop()
	_hello = hello
	_ws = WebSocketPeer.new()
	if _ws.connect_to_url(url) != OK:
		_ws = null

## Leitung steht oder wird gerade aufgebaut
func busy() -> bool:
	return _ws != null

func state() -> int:
	return BtLink.CONNECTED if partner else BtLink.LOST

func stop() -> void:
	partner = false
	_inbox.clear()
	if _ws:
		_ws.close()
		_closing.append([_ws, Time.get_ticks_msec() + 2000])
		_ws = null

## Auflegen, als Gastgeber auch den Raum schließen
func end_room() -> void:
	if _ws and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text("ENDE")
	stop()

func send(data: PackedByteArray, droppable: bool) -> void:
	if partner and _ws and not (droppable and _ws.get_current_outbound_buffered_amount() > JAM):
		_said = Time.get_ticks_msec()
		_ws.send(data)

## Wie BtLink: Pakete hintereinander, vor jedem zwei Byte Länge
func take() -> PackedByteArray:
	poll()
	var b := _inbox
	_inbox = PackedByteArray()
	return b

func poll() -> void:
	for c: Array in _closing.duplicate():
		c[0].poll()
		if c[0].get_ready_state() == WebSocketPeer.STATE_CLOSED or Time.get_ticks_msec() > c[1]:
			_closing.erase(c)
	if _ws == null:
		return
	_ws.poll()
	var open_now := _ws.get_ready_state() == WebSocketPeer.STATE_OPEN
	if open_now and _hello != "":
		if not OS.has_feature("web"):   # Browser machen das von selbst
			_ws.set_no_delay(true)
		_ws.send_text(_hello)
		_hello = ""
		_said = Time.get_ticks_msec()
	if open_now and Time.get_ticks_msec() - _said > ALIVE:
		_said = Time.get_ticks_msec()
		_ws.send_text("LEBT")
	while _ws and _ws.get_available_packet_count() > 0:
		var p := _ws.get_packet()
		if not _ws.was_string_packet():
			_inbox.append_array([p.size() >> 8, p.size() & 255])
			_inbox.append_array(p)
			continue
		var w := p.get_string_from_utf8().split(" ")
		if w[0] == "GAST" or w[0] == "WEG":   # Reste vom vorigen Gast gehören nicht zum neuen
			partner = w[0] == "GAST"
			_inbox.clear()
		else:
			answer.emit(w)
	if _ws and _ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_ws = null
		partner = false
