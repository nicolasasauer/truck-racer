class_name Net
extends Node
## Verbindung zweier Handys im selben WLAN oder Hotspot.
## Das Spiel nutzt nur Godots MultiplayerPeer: Für Bluetooth wird später
## ausschließlich _use_peer() mit einem Bluetooth-Peer gefüttert.

signal connected
signal lost(for_good: bool)   # true = der andere hat bewusst getrennt
signal where_in(state: int)
signal ask_in(stage: int)
signal failed(msg: String)
signal hint(msg: String)
signal state_in(s: PackedFloat32Array)
signal start_in(stage: int)
signal brief_in(stage: int)
signal profile_in(truck: int, paint: int, map: int, bump: bool)
signal finish_in(time: float, cargo: float, drift: float)

const PORT := 47110
const FIND_PORT := 47111
const HELLO := "HOLZLASTER?%d"      # mit Netzversion
const REPLY := "HOLZLASTER!%d"

var active := false
var last_ip := ""
var _udp: PacketPeerUDP
var _mode := ""
var _queue := PackedStringArray()   # noch zu fragende Adressen
var _others := PackedStringArray()  # weitere Adressen aus dem QR-Code
var _until := 0.0
var _retry_until := 0.0   # so lange verbindet sich der Gast von selbst neu
var _next_try := 0.0
var _bye_seen := false
var _leave_at := 0.0
var round_id := 0          # verhindert, dass ein altes Ergebnis in die neue Runde rutscht

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer)
	# Verzögert: Die Verbindung darf nicht aufgelöst werden, während Godot sie
	# gerade noch verarbeitet, sonst stürzt das Spiel beim Verlassen ab.
	multiplayer.peer_disconnected.connect(func(_id: int) -> void: _on_lost.call_deferred())
	multiplayer.server_disconnected.connect(func() -> void: _on_lost.call_deferred())
	multiplayer.connection_failed.connect(func() -> void: _fail.call_deferred("Verbindung fehlgeschlagen."))

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _on_peer(id: int) -> void:
	active = true
	_bye_seen = false
	_retry_until = 0.0
	_others.clear()
	_stop_udp()
	# Tote Verbindung nach höchstens 9 s erkennen statt nach einer halben Minute
	var e := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if e and e.get_peer(id):
		e.get_peer(id).set_timeout(0, 4000, 9000)
	connected.emit()

func _on_lost() -> void:
	if not active:
		return
	active = false
	if _mode == "host":   # Spiel bleibt offen, der andere kann jederzeit zurück
		_listen()
		lost.emit(_bye_seen)
		return
	_drop()
	if not _bye_seen:
		_retry_until = _now() + 40.0
		_next_try = _now() + 0.5
		_mode = "retry"
	lost.emit(_bye_seen)

func _fail(m: String) -> void:
	if _others.size() > 0:
		join_any(_others)
		return
	if _now() < _retry_until:
		_drop()
		_mode = "retry"
		_next_try = _now() + 1.0
		return
	close()
	failed.emit(m)

## Läuft gerade eine Sitzung (auch wenn der andere kurz weg ist)?
func session() -> bool:
	return active or _mode in ["host", "retry"] or _retry_until > 0.0

func hosting() -> bool:
	return _mode == "host"

func is_host() -> bool:
	return active and multiplayer.is_server()

func _use_peer(p: MultiplayerPeer) -> void:
	multiplayer.multiplayer_peer = p

## Eigene Adressen, WLAN und Hotspot zuerst. Mobilfunk und VPN werden übersprungen:
## Dort sucht man vergeblich und verstopft die Leitung für die richtigen Anfragen.
static func local_ips() -> PackedStringArray:
	var good := PackedStringArray()
	var rest := PackedStringArray()
	for i in IP.get_local_interfaces():
		var n := String(i.name).to_lower() + " " + String(i.friendly).to_lower()
		var skip := false
		for bad: String in ["rmnet", "ccmni", "pdp", "tun", "ppp", "dummy", "v4-", "docker", "veth", "virtualbox", "vmware", "vethernet"]:
			skip = skip or n.contains(bad)
		for ip: String in i.addresses:
			var ok := ip.begins_with("192.168.") or ip.begins_with("10.") or (ip.begins_with("172.") and int(ip.get_slice(".", 1)) in range(16, 32))
			if not ok or skip:
				continue
			if n.contains("wlan") or n.contains("ap") or n.contains("wi-fi") or n.contains("wifi"):
				good.append(ip)
			else:
				rest.append(ip)
	good.append_array(rest)
	return good

func host() -> void:
	close()
	var p := ENetMultiplayerPeer.new()
	if p.create_server(PORT, 1) != OK:
		_fail("Spiel konnte nicht eröffnet werden.")
		return
	_use_peer(p)
	_mode = "host"
	_listen()

func _listen() -> void:
	_stop_udp()
	_udp = PacketPeerUDP.new()
	_udp.bind(FIND_PORT)

func search() -> void:
	close()
	_udp = PacketPeerUDP.new()
	_udp.bind(0)
	_mode = "search"
	_udp.set_broadcast_enabled(true)
	_queue.clear()
	_until = _now() + 20.0

func join(ip: String) -> void:
	_drop()
	if not ip.is_valid_ip_address():
		_fail("Das ist keine gültige IP-Adresse.")
		return
	var p := ENetMultiplayerPeer.new()
	if p.create_client(ip, PORT) != OK:
		_fail("Verbindung fehlgeschlagen.")
		return
	last_ip = ip
	_use_peer(p)
	_mode = "join"
	_until = _now() + (4.0 if _now() < _retry_until else 8.0)

## Bewusst verlassen: dem anderen Bescheid geben, damit er nicht vergeblich wartet
func leave() -> void:
	if not active:
		close()
		return
	_bye.rpc()
	active = false
	_mode = ""
	_others.clear()
	_retry_until = 0.0
	_stop_udp()
	_leave_at = _now() + 0.35   # erst schließen, wenn die Nachricht angekommen ist

func close() -> void:
	_others.clear()
	_retry_until = 0.0
	_drop()

func _drop() -> void:
	_leave_at = 0.0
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
	var now := _now()
	if _leave_at > 0.0:
		if now > _leave_at:
			_drop()
		return
	if _mode == "retry":
		if now > _retry_until:
			_retry_until = 0.0
			_fail("Die Verbindung ließ sich nicht wiederherstellen.")
		elif now > _next_try:
			join(last_ip)
		return
	if _mode == "join" and not active and now > _until and _others.size() > 0:
		join_any(_others)
		return
	if _mode == "join" and not active and now > _until:
		_fail("Kein Spiel unter dieser Adresse gefunden.")
	if _udp == null:
		return
	if _mode == "search":
		if now > _until:
			_until = now + 20.0   # weitersuchen, nur einen Hinweis geben
			hint.emit("Noch kein Spiel gefunden, ich suche weiter. Sind beide im selben WLAN oder Hotspot?")
		if _queue.is_empty():
			_fill_queue()
		# Nur wenige Pakete je Bild: Bei allen 254 auf einmal läuft der Sendepuffer
		# voll und Android verwirft den Rest ohne Meldung.
		for k in 6:
			if _queue.is_empty():
				break
			_udp.set_dest_address(_queue[0], FIND_PORT)
			_queue.remove_at(0)
			_udp.put_packet((HELLO % BuildInfo.NET).to_utf8_buffer())
	while _udp and _udp.get_available_packet_count() > 0:
		var msg := _udp.get_packet().get_string_from_utf8()
		var from := _udp.get_packet_ip()
		if _mode == "host" and msg.begins_with("HOLZLASTER?"):
			_udp.set_dest_address(from, _udp.get_packet_port())
			_udp.put_packet((REPLY % BuildInfo.NET).to_utf8_buffer())
		elif _mode == "search" and msg.begins_with("HOLZLASTER!"):
			if msg == REPLY % BuildInfo.NET:
				join(from)
			else:
				_fail("Spiel gefunden, aber mit anderer Version. Installiert beide dieselbe APK.")

## Reihenfolge: zuletzt erfolgreiche Adresse, Router/Hotspot (.1), Rundruf, dann alle
func _fill_queue() -> void:
	if last_ip != "":
		_queue.append(last_ip)
	var bases := PackedStringArray()
	for ip in local_ips():
		var base := ip.get_slice(".", 0) + "." + ip.get_slice(".", 1) + "." + ip.get_slice(".", 2) + "."
		if not bases.has(base):
			bases.append(base)
	for b in bases:
		_queue.append_array([b + "1", b + "255"])
	_queue.append_array(["255.255.255.255", "127.0.0.1"])
	for b in bases:
		for i in range(2, 255):
			_queue.append(b + str(i))

## Adressen aus dem QR-Code nacheinander versuchen
func join_any(ips: PackedStringArray) -> void:
	var more := ips.slice(1)
	join(ips[0])
	_others = more
	if more.size() > 0:
		_until = _now() + 4.0

func send_state(s: PackedFloat32Array) -> void:
	if active:
		_state.rpc(s)

func send_profile(truck: int, paint: int, map: int, bump: bool) -> void:
	if active:
		_profile.rpc(truck, paint, map, bump)

## Starten darf jeder. Der Gast bittet den Gastgeber, der gibt für beide das Signal.
func send_start(stage := -1) -> void:
	if is_host():
		_start.rpc(stage, round_id + 1)
	elif active:
		_ask.rpc_id(1, stage)

func send_where(state: int) -> void:
	if active:
		_where.rpc(state)

func send_brief(stage: int) -> void:
	if is_host():
		_brief.rpc(stage)

func send_finish(t: float, cargo: float, drift: float) -> void:
	if active:
		_finish.rpc(t, cargo, drift, round_id)

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _state(s: PackedFloat32Array) -> void:
	if active:
		state_in.emit(s)

@rpc("any_peer", "call_remote", "reliable")
func _profile(truck: int, paint: int, map: int, bump: bool) -> void:
	if active:
		profile_in.emit(truck, paint, map, bump)

@rpc("authority", "call_local", "reliable")
func _start(stage: int, id: int) -> void:
	round_id = id
	if active:
		start_in.emit(stage)

@rpc("authority", "call_remote", "reliable")
func _brief(stage: int) -> void:
	if active:
		brief_in.emit(stage)

@rpc("any_peer", "call_remote", "reliable")
func _finish(t: float, cargo: float, drift: float, id: int) -> void:
	if id == round_id:
		if active:
			finish_in.emit(t, cargo, drift)

@rpc("any_peer", "call_remote", "reliable")
func _where(state: int) -> void:
	if active:
		where_in.emit(state)

@rpc("any_peer", "call_remote", "reliable")
func _ask(stage: int) -> void:
	if is_host():
		ask_in.emit(stage)

@rpc("any_peer", "call_remote", "reliable")
func _bye() -> void:
	_bye_seen = true
