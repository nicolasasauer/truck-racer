class_name BtPeer
extends MultiplayerPeerExtension
## Macht aus einer Bluetooth- oder WebSocket-Verbindung (BtLink, WebLink) einen Godot-MultiplayerPeer für genau zwei
## Spieler (Gastgeber = 1, Gast = 2). Das restliche Spiel merkt keinen Unterschied zu WLAN.
## Vor jedem Paket steht 1 Byte: Kanal (obere 6 Bit) und Übertragungsart (untere 2).

const SILENCE := 9000

var link: Object
var _last := 0
var _server := false
var _status := MultiplayerPeer.CONNECTION_CONNECTED
var _greeted := false
var _inbox: Array[PackedByteArray] = []
var _channel := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _refuse := false
var _heard := 0          # letzte Lebenszeichen in ms
var _said := 0

func setup(l: Object, server: bool) -> BtPeer:
	link = l
	_server = server
	return self

func _other() -> int:
	return 2 if _server else 1

func _poll() -> void:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	if not _greeted:
		_greeted = true
		_heard = Time.get_ticks_msec()
		_said = _heard
		peer_connected.emit(_other())
	var b: PackedByteArray = link.take()
	var at := 0
	while at + 2 <= b.size():
		var n := (b[at] << 8) | b[at + 1]
		if n > 1:   # 1 Byte allein ist nur ein Lebenszeichen
			_inbox.append(b.slice(at + 2, at + 2 + n))
		at += 2 + n
	var now := Time.get_ticks_msec()
	if b.size() > 0 or now - _last > 1500:   # nach eigener Pause dem anderen Zeit geben
		_heard = now
	_last = now
	if now - _said > 2000:
		_said = now
		link.send(PackedByteArray([0]), true)
	# Die Leitung selbst hält die Verbindung auch, wenn die App des anderen schläft
	if now - _heard > SILENCE:
		link.stop()
	if link.state() != BtLink.CONNECTED and _inbox.is_empty():
		_status = MultiplayerPeer.CONNECTION_DISCONNECTED
		peer_disconnected.emit(_other())

func _get_available_packet_count() -> int:
	return _inbox.size()

func _get_packet_script() -> PackedByteArray:
	return _inbox.pop_front().slice(1)

func _put_packet_script(p: PackedByteArray) -> Error:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	var f := PackedByteArray([(_channel << 2) | _mode])
	f.append_array(p)
	_said = Time.get_ticks_msec()
	link.send(f, _mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE)
	return OK

func _get_packet_channel() -> int:
	return _inbox[0][0] >> 2

func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return (_inbox[0][0] & 3) as MultiplayerPeer.TransferMode

func _get_packet_peer() -> int:
	return _other()

func _get_max_packet_size() -> int:
	return 50000

func _set_transfer_channel(c: int) -> void:
	_channel = c

func _get_transfer_channel() -> int:
	return _channel

func _set_transfer_mode(m: MultiplayerPeer.TransferMode) -> void:
	_mode = m

func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode

func _set_target_peer(_id: int) -> void:
	pass   # es gibt nur einen anderen

func _is_server() -> bool:
	return _server

func _is_server_relay_supported() -> bool:
	return false

func _get_unique_id() -> int:
	return 1 if _server else 2

func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status

func _set_refuse_new_connections(on: bool) -> void:
	_refuse = on

func _is_refusing_new_connections() -> bool:
	return _refuse

func _disconnect_peer(_id: int, _force: bool) -> void:
	_close()

func _close() -> void:
	if _status != MultiplayerPeer.CONNECTION_DISCONNECTED:
		_status = MultiplayerPeer.CONNECTION_DISCONNECTED
		link.stop()
	_inbox.clear()
