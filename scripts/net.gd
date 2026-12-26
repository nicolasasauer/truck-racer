class_name Net
extends Node
## Verbindung zweier Handys im selben WLAN oder Hotspot.
## Das Spiel nutzt nur Godots MultiplayerPeer: Für Bluetooth wird später
## ausschließlich _use_peer() mit einem Bluetooth-Peer gefüttert.

signal connected
signal lost
signal failed(msg: String)
signal state_in(s: PackedFloat32Array)
signal start_in
signal profile_in(truck: int, paint: int, map: int)
signal finish_in(time: float)

const PORT := 47110
const FIND_PORT := 47111
const HELLO := "HOLZLASTER2?"
const REPLY := "HOLZLASTER2!"

var active := false
var _udp: PacketPeerUDP
var _mode := ""
var _next_scan := 0.0
var _until := 0.0

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer)
	multiplayer.peer_disconnected.connect(func(_id: int) -> void: _on_lost())
	multiplayer.server_disconnected.connect(_on_lost)
	multiplayer.connection_failed.connect(func() -> void: _fail("Verbindung fehlgeschlagen."))

func _on_peer(_id: int) -> void:
	active = true
	_stop_udp()
	connected.emit()

func _on_lost() -> void:
	if active:
		close()
		lost.emit()

func _fail(m: String) -> void:
	close()
	failed.emit(m)

func is_host() -> bool:
	return active and multiplayer.is_server()

func _use_peer(p: MultiplayerPeer) -> void:
	multiplayer.multiplayer_peer = p

static func local_ips() -> PackedStringArray:
	var out := PackedStringArray()
	for ip in IP.get_local_addresses():
		if ip.begins_with("192.168.") or ip.begins_with("10.") or (ip.begins_with("172.") and int(ip.get_slice(".", 1)) in range(16, 32)):
			out.append(ip)
	return out

func host() -> void:
	close()
	var p := ENetMultiplayerPeer.new()
	if p.create_server(PORT, 1) != OK:
		_fail("Spiel konnte nicht eröffnet werden.")
		return
	_use_peer(p)
	_udp = PacketPeerUDP.new()
	_udp.bind(FIND_PORT)
	_mode = "host"

func search() -> void:
	close()
	_udp = PacketPeerUDP.new()
	_udp.bind(0)
	_mode = "search"
	_next_scan = 0.0
	_until = Time.get_ticks_msec() / 1000.0 + 15.0

func join(ip: String) -> void:
	close()
	if not ip.is_valid_ip_address():
		_fail("Das ist keine gültige IP-Adresse.")
		return
	var p := ENetMultiplayerPeer.new()
	if p.create_client(ip, PORT) != OK:
		_fail("Verbindung fehlgeschlagen.")
		return
	_use_peer(p)
	_mode = "join"
	_until = Time.get_ticks_msec() / 1000.0 + 8.0

func close() -> void:
	active = false
	_mode = ""
	_stop_udp()
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null

func _stop_udp() -> void:
	if _udp:
		_udp.close()
		_udp = null

func _process(_dt: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _mode == "join" and not active and now > _until:
		_fail("Kein Spiel unter dieser Adresse gefunden.")
	if _udp == null:
		return
	if _mode == "search":
		if now > _until:
			_fail("Kein Spiel gefunden. Sind beide im selben WLAN oder Hotspot?")
			return
		if now >= _next_scan:
			_next_scan = now + 1.5
			# Jede Adresse direkt fragen: Broadcasts filtert Android oft weg.
			for ip in local_ips() + PackedStringArray(["127.0.0.1"]):
				var base := ip.get_slice(".", 0) + "." + ip.get_slice(".", 1) + "." + ip.get_slice(".", 2) + "."
				for i in (range(1, 255) if ip != "127.0.0.1" else [1]):
					_udp.set_dest_address(base + str(i), FIND_PORT)
					_udp.put_packet(HELLO.to_utf8_buffer())
	while _udp and _udp.get_available_packet_count() > 0:
		var msg := _udp.get_packet().get_string_from_utf8()
		var from := _udp.get_packet_ip()
		if _mode == "host" and msg == HELLO:
			_udp.set_dest_address(from, _udp.get_packet_port())
			_udp.put_packet(REPLY.to_utf8_buffer())
		elif _mode == "search" and msg == REPLY:
			join(from)

func send_state(s: PackedFloat32Array) -> void:
	if active:
		_state.rpc(s)

func send_profile(truck: int, paint: int, map: int) -> void:
	if active:
		_profile.rpc(truck, paint, map)

func send_start() -> void:
	if is_host():
		_start.rpc()

func send_finish(t: float) -> void:
	if active:
		_finish.rpc(t)

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _state(s: PackedFloat32Array) -> void:
	state_in.emit(s)

@rpc("any_peer", "call_remote", "reliable")
func _profile(truck: int, paint: int, map: int) -> void:
	profile_in.emit(truck, paint, map)

@rpc("authority", "call_local", "reliable")
func _start() -> void:
	start_in.emit()

@rpc("any_peer", "call_remote", "reliable")
func _finish(t: float) -> void:
	finish_in.emit(t)
