extends RefCounted
## Nachbildung von BtLink für Tests: "Funk" über TCP auf dem eigenen Rechner, mit
## Verzögerung und begrenzter Bandbreite. Gleiche Methoden wie scripts/bt_link.gd.
const PORT := 47333
var ready_state := 0
var lag := 0.03
var asked := []
var _st := 0
var _info := ""
var _srv: TCPServer
var _tcp: StreamPeerTCP
var _in := PackedByteArray()
var _late: Array = []    # [Zeitpunkt, Bytes]
var _want := 0
var _hello := false
var _is_host := false
var _next := 0.0

func _t() -> float: return Time.get_ticks_msec() / 1000.0
func ready() -> int: return ready_state
func ask(w: int) -> void: asked.append(w)
func info() -> String: return _info
func host(id: int) -> void:
	stop(); _is_host = true; _want = id; _srv = TCPServer.new()
	_st = 1 if _srv.listen(PORT, "127.0.0.1") == OK else 4
func scan(id: int) -> void:
	stop(); _is_host = false; _want = id; _st = 1; _next = 0.0
func stop() -> void:
	if _srv: _srv.stop()
	if _tcp: _tcp.disconnect_from_host()
	_srv = null; _tcp = null; _st = 0; _info = ""; _in.clear(); _late.clear(); _hello = false
func state() -> int:
	_work(); return _st
func _work() -> void:
	if _st == 1 and _srv and _srv.is_connection_available():
		_tcp = _srv.take_connection(); _tcp.set_no_delay(true); _srv.stop(); _srv = null; _st = 2
		_tcp.put_data(PackedByteArray([_want >> 8, _want & 255]))   # wie das Aussenden der Kennung
		_st = 3
	elif _st == 1 and not _is_host:
		if _tcp == null and _t() > _next: _tcp = StreamPeerTCP.new(); _tcp.connect_to_host("127.0.0.1", PORT)
		if _tcp:
			_tcp.poll()
			if _tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED and _tcp.get_available_bytes() >= 2:
				var b: PackedByteArray = _tcp.get_data(2)[1]; var id := (b[0] << 8) | b[1]
				if _want != 0 and id != _want: _tcp.disconnect_from_host(); _tcp = null; _next = _t() + 1.0
				else: _tcp.set_no_delay(true); _st = 3
			elif _tcp.get_status() in [StreamPeerTCP.STATUS_ERROR, StreamPeerTCP.STATUS_NONE]: _tcp = null; _next = _t() + 0.5
	elif _st == 3:
		_tcp.poll()
		if _tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED: _st = 4; return
		while _late.size() and _late[0][0] <= _t(): _tcp.put_data(_late.pop_front()[1])
		var n := _tcp.get_available_bytes()
		if n > 0: _in.append_array(_tcp.get_data(n)[1])
func send(d: PackedByteArray, _drop: bool) -> void:
	if _st != 3: return
	var f := PackedByteArray([d.size() >> 8, d.size() & 255]); f.append_array(d)
	var at := _t() + lag + randf() * lag
	if _late.size(): at = maxf(at, _late[-1][0])
	_late.append([at, f])
func take() -> PackedByteArray:
	_work()
	var at := 0
	while at + 2 <= _in.size():
		var n := (_in[at] << 8) | _in[at + 1]
		if at + 2 + n > _in.size(): break
		at += 2 + n
	var o := _in.slice(0, at); _in = _in.slice(at); return o
