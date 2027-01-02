class_name Net
extends Node
## Verbindung zweier Geräte über WLAN/Hotspot (ENet), Bluetooth (BtPeer) oder online
## (ENet über den Vermittlungsserver in server/, gefunden per Raumcode). Ist ein Browser dabei,
## läuft es online über WebSocket (WebLink): Ein Gastgeber in der App wartet auf beiden Wegen.
## Der Gastgeber bietet beides gleichzeitig an, der Gast sucht über beides,
## und was zuerst klappt, wird genommen. Danach merkt das Spiel keinen Unterschied.

signal connected
signal lost(for_good: bool)   # true = der andere hat bewusst getrennt
signal where_in(state: int)
signal ask_in(stage: int)
signal failed(msg: String)
signal hint(msg: String)
signal room_in(code: String)   # Online-Raum ist offen
signal state_in(s: PackedFloat32Array)
signal start_in(stage: int)
signal brief_in(stage: int)
signal profile_in(truck: int, paint: int, map: int, bump: bool)
signal finish_in(time: float, cargo: float, drift: float)

const PORT := 47110
const FIND_PORT := 47111
const HELLO := "HOLZLASTER?%d"      # mit Netzversion
const REPLY := "HOLZLASTER!%d"

## Adresse des Vermittlungsservers. Steckt in jeder installierten App: Zieht der Server um,
## nur den DNS-Eintrag ändern, nicht den Namen.
static var server := "truckracer.nicolas-iot.eu"
static var server_port := PORT
const TELL := "HLR1 "
const LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"   # im Raumcode, ohne I, O, 0, 1
static var web_url := "wss://truckracer.nicolas-iot.eu"

var active := false
var online := false        # Spiel läuft über den Vermittlungsserver
var code := ""             # Raumcode
var _key := ""             # weist den Gastgeber gegenüber dem Server aus
var names := Rufname.new()
var stages := Etappenzahl.new()
var web_only := OS.has_feature("web")   # Browser dürfen kein UDP
var web := WebLink.new()
var _by_web := false       # Gast: Der Raum ist nur per WebSocket zu erreichen
var _web_at := 0.0         # nächster Versuch, die WebSocket-Leitung aufzubauen
var _polled := 0.0
var _ctl: PacketPeerUDP    # Fragen an den Server
var _srv_ip := ""
var _dns := -1
var _tell_at := 0.0
var _heard := 0.0          # wann zuletzt etwas vom anderen kam
var _beat_at := 0.0
var bt: Object = BtLink.new()
var no_lan := false        # nur für Tests: WLAN stilllegen
var bt_id := 0             # Kennung des Spiels, steht auch im QR-Code
var over_bt := false       # aktuelle Verbindung läuft über Bluetooth
var bt_note := ""          # Zustand für die Lobby
var _bt_want := ""         # "host" oder "scan", solange Bluetooth gebraucht wird
var _bt_asked := {}        # jede Nachfrage nur einmal je Spielstart
var _bt_check := 0.0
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
	names.name = "Rufname"   # Teil des RPC-Pfads, muss bei beiden gleich sein
	add_child(names)
	stages.name = "Etappenzahl"
	add_child(stages)
	web.answer.connect(_web_answer)
	multiplayer.peer_connected.connect(_on_peer)
	# Verzögert: Die Verbindung darf nicht aufgelöst werden, während Godot sie
	# gerade noch verarbeitet, sonst stürzt das Spiel beim Verlassen ab.
	multiplayer.peer_disconnected.connect(func(_id: int) -> void: _on_lost.call_deferred())
	multiplayer.server_disconnected.connect(func() -> void: _on_lost.call_deferred())
	multiplayer.connection_failed.connect(func() -> void: _fail.call_deferred("Verbindung fehlgeschlagen."))

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _on_peer(id: int) -> void:
	_heard = _now()
	active = true
	stages.theirs = Etappenzahl.OLD
	_bye_seen = false
	_retry_until = 0.0
	_others.clear()
	_stop_udp()
	_bt_want = ""
	over_bt = multiplayer.multiplayer_peer is BtPeer and not online
	if not over_bt:
		bt.stop()
	# Tote Verbindung nach höchstens 9 s erkennen statt nach einer halben Minute
	var e := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if e and e.get_peer(id):
		e.get_peer(id).set_timeout(0, 4000, 9000)
	connected.emit()

func _on_lost() -> void:
	if not active:
		return
	active = false
	if online and multiplayer.multiplayer_peer is BtPeer:   # alte Leitung samt Resten verwerfen
		web.stop()
	_web_at = 0.0
	if _mode == "host":   # Spiel bleibt offen, der andere kann jederzeit zurück
		_tell_at = 0.0
		if online and web_only:   # wartet an der WebSocket-Leitung weiter
			multiplayer.multiplayer_peer = null
		elif (over_bt or online) and not _open_server():
			_drop()
		if not online:
			_listen()
			_seek_bt("host")
		lost.emit(_bye_seen)
		return
	_drop()
	if not _bye_seen:
		_retry_until = _now() + 40.0
		_next_try = _now() + 0.5
		_mode = "retry"
		if not online:
			_seek_bt("scan")
	lost.emit(_bye_seen)

func _fail(m: String) -> void:
	if _others.size() > 0:
		join_any(_others)
		return
	if _mode == "join" and bt_id != 0 and _bt_want == "scan" and bt.ready() == BtLink.OK:
		_drop()
		_mode = "bt"
		_until = _now() + 20.0
		return
	if _now() < _retry_until:
		_drop()
		_mode = "retry"
		_next_try = _now() + 1.0
		return
	var was := online
	close()
	online = was   # damit die Anzeige weiß, wohin sie zurück muss
	failed.emit(m)

## Läuft gerade eine Sitzung (auch wenn der andere kurz weg ist)?
func session() -> bool:
	return active or _mode in ["host", "retry", "raum"] or _retry_until > 0.0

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
	if bt_id == 0:
		bt_id = randi_range(1, 4095)
	if not _open_server():
		_fail("Spiel konnte nicht eröffnet werden.")
		return
	_mode = "host"
	_listen()
	_seek_bt("host")

func _open_server() -> bool:
	var p := ENetMultiplayerPeer.new()
	if p.create_server(0 if online else PORT, 1) != OK:
		return false
	_use_peer(p)
	return true

## Raum auf dem Server anlegen. Der Code kommt über room_in.
func host_online() -> void:
	_go_online("raum")

func join_online(c: String) -> void:
	c = clean_code(c)
	if c.length() != 5:
		online = true
		_fail("Der Code hat 5 Zeichen.")
		return
	_go_online("frage")
	code = c

## Klein geschrieben, mit Leerzeichen oder verwechselbar getippt: trotzdem verstehen
static func clean_code(c: String) -> String:
	var out := ""
	for x in c.to_upper():
		if x in LETTERS:
			out += x
	return out

func _go_online(what: String) -> void:
	close()
	online = true
	_mode = what
	_until = _now() + 8.0
	_tell_at = 0.0
	_web_at = 0.0
	_by_web = web_only
	if web_only:
		return
	_ctl = PacketPeerUDP.new()
	_srv_ip = server if server.is_valid_ip_address() else ""
	if _srv_ip == "":
		_dns = IP.resolve_hostname_queue_item(server, IP.TYPE_IPV4)

static func _wrap(t: String) -> PackedByteArray:
	return (TELL + t).rpad(64).to_ascii_buffer()

func _poll_online(now: float) -> void:
	# ENet merkt einen Abriss bei langer Laufzeit erst nach bis zu 20 s, deshalb selbst mitzählen
	if active and _leave_at == 0.0:
		if now > _beat_at:
			_beat_at = now + 1.0
			_beat.rpc()
		if web_only and now - _polled > 1.5:   # Tab war im Hintergrund, Pakete liegen noch im Puffer
			_heard = now
		if now - _heard > 7.0:
			_on_lost()
			return
	_polled = now
	_poll_web(now)
	if _dns >= 0 and IP.get_resolve_item_status(_dns) != IP.RESOLVER_STATUS_WAITING:
		_srv_ip = IP.get_resolve_item_address(_dns)
		IP.erase_resolve_item(_dns)
		_dns = -1
	if _mode in ["raum", "frage"]:
		if now > _until:
			_fail("Der Online-Server antwortet nicht. Hast du Internet?")
			return
		if _srv_ip == "" or _by_web:
			return
		if now > _tell_at:
			_tell_at = now + 1.5
			_ctl.set_dest_address(_srv_ip, server_port)
			_ctl.put_packet(_wrap("NEU %d" % BuildInfo.NET if _mode == "raum" else "FRAGE %s %d WEB" % [code, BuildInfo.NET]))
		while _ctl and _ctl.get_available_packet_count() > 0:
			_answer(_ctl.get_packet().get_string_from_ascii().trim_prefix(TELL).split(" "))
		return
	# Regelmäßig melden: hält den Raum offen und überlebt einen Wechsel der eigenen Adresse
	var e := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if e and e.host and now > _tell_at:
		if _mode == "host":
			_tell_at = now + 2.0
			e.host.socket_send(_srv_ip, server_port, _wrap("GASTGEBER %s %s" % [code, _key]))
		elif _mode == "join" and not active:
			_tell_at = now + 0.7
			e.host.socket_send(_srv_ip, server_port, _wrap("GAST " + code))

## WebSocket-Leitung aufbauen, halten und benutzen, sobald der andere darüber da ist
func _poll_web(now: float) -> void:
	if web.partner and not active and _mode in ["host", "frage"] and _leave_at == 0.0:
		var server := _mode == "host"
		if multiplayer.multiplayer_peer is ENetMultiplayerPeer:   # nur der Socket, der Raum bleibt offen
			multiplayer.multiplayer_peer.close()
		_mode = "host" if server else "join"
		_until = now + 8.0
		_use_peer(BtPeer.new().setup(web, server))
		return
	if web.busy() or active or now < _web_at:
		return
	_web_at = now + 2.0
	if _mode == "raum" and web_only:
		web.open(web_url, "NEU %d" % BuildInfo.NET)
	elif _mode == "host":
		web.open(web_url, "GASTGEBER %s %s" % [code, _key])
	elif _mode == "frage" and _by_web:
		web.open(web_url, "GAST %s %d" % [code, BuildInfo.NET])

func _web_answer(w: PackedStringArray) -> void:
	if _mode == "host" and w[0] == "FEHLT":   # Raum abgelaufen, per UDP meldet sich der Server nicht
		web.stop()
		if web_only:
			_fail("Der Raum ist abgelaufen. Eröffne einen neuen.")
	elif _mode == "raum" and web_only:
		_answer(w)
	elif _mode == "frage" and _by_web:
		if w[0] == "DA":
			web.partner = true
			return
		web.stop()
		_web_at = _now() + 1.5
		_answer(w)

func _answer(w: PackedStringArray) -> void:
	if _mode == "raum" and w.size() == 3 and w[0] == "RAUM":
		code = w[1]
		_key = w[2]
		if not web_only and not _open_server():
			_fail("Spiel konnte nicht eröffnet werden.")
			return
		_mode = "host"
		_tell_at = 0.0
		room_in.emit(code)
	elif _mode == "frage":
		match w[0]:
			"OFFEN": _enter_room()
			"WEB": _by_web = true   # Gastgeber spielt im Browser
			"WARTE":   # Gastgeber verbindet sich gerade neu oder seine App kann noch keinen WebSocket
				if _now() > _until - 2.0:
					_fail("Der Gastgeber ist nicht erreichbar. Hat er die neueste Version der App?")
			"VOLL":
				# Kann auch der eigene alte Platz sein, der nach 5 s frei wird
				if _now() > _until - 2.0:
					_fail("Der Raum ist schon voll.")
			"VERSION": _fail("Ihr habt verschiedene Spielversionen. Beide brauchen dieselbe.")
			"FEHLT": _fail("Diesen Raum gibt es nicht. Stimmt der Code?")

func _enter_room() -> void:
	_drop()
	var p := ENetMultiplayerPeer.new()
	if p.create_client(_srv_ip, server_port) != OK:
		_fail("Verbindung fehlgeschlagen.")
		return
	# Muss vor dem ersten Verbindungspaket beim Server sein
	p.host.socket_send(_srv_ip, server_port, _wrap("GAST " + code))
	_tell_at = _now() + 0.7
	_use_peer(p)
	_mode = "join"
	_until = _now() + 8.0

## Bluetooth im Hintergrund mitlaufen lassen. Fehlt die Erlaubnis oder ist es aus,
## wird einmal gefragt und dann gewartet, WLAN läuft derweil weiter.
func _seek_bt(what: String) -> void:
	_bt_want = what
	_bt_check = 0.0
	if bt.state() != BtLink.IDLE:
		bt.stop()

func _poll_bt(now: float) -> void:
	if _bt_want == "" or active:
		return
	var st: int = bt.state()
	if st == BtLink.CONNECTED:
		var server := _bt_want == "host"
		_bt_want = ""
		_stop_udp()
		if multiplayer.multiplayer_peer is ENetMultiplayerPeer:   # angefangene WLAN-Verbindung aufgeben
			multiplayer.multiplayer_peer.close()
		_mode = "host" if server else "join"
		_until = now + 8.0
		_others.clear()
		_use_peer(BtPeer.new().setup(bt, server))
		return
	if now < _bt_check:
		return
	_bt_check = now + 0.7
	if st == BtLink.WAITING or st == BtLink.CONNECTING:
		if bt.info() == "version":
			bt_note = "Spiel gefunden, aber mit anderer Version"
		return
	var r: int = bt.ready()
	bt_note = ["bereit", "auf diesem Gerät nicht möglich", "Erlaubnis fehlt", "ausgeschaltet"][r]
	if r == BtLink.OK:
		if st == BtLink.LOST and bt.info() != "":
			bt_note = bt.info()
			_bt_check = now + 2.5
		if _bt_want == "host":
			bt.host(bt_id)
		else:
			bt.scan(bt_id)
	elif r != BtLink.NO and not _bt_asked.has(r):
		_bt_asked[r] = true
		bt.ask(r)

func _listen() -> void:
	_stop_udp()
	_udp = PacketPeerUDP.new()
	_udp.bind(FIND_PORT)

func search() -> void:
	close()
	bt_id = 0   # irgendein Spiel in der Nähe
	_seek_bt("scan")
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
	online = false
	code = ""
	if _dns >= 0:
		IP.erase_resolve_item(_dns)
		_dns = -1
	if _ctl:
		_ctl.close()
		_ctl = null
	_others.clear()
	_retry_until = 0.0
	_bt_want = ""
	_drop()
	bt.stop()

func _drop() -> void:
	web.end_room()   # als Gast nur auflegen, den Raum kann nur der Gastgeber schließen
	var e := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if online and e and e.host and _srv_ip != "":   # Platz im Raum sofort freigeben
		for p in e.host.get_peers():
			p.peer_disconnect_now(0)
		for i in 3:   # UDP: einzelne Pakete dürfen verloren gehen
			e.host.socket_send(_srv_ip, server_port, _wrap("WEG"))
	_leave_at = 0.0
	active = false
	_mode = ""
	_stop_udp()
	over_bt = false
	if multiplayer.multiplayer_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null

func _stop_udp() -> void:
	if _udp:
		_udp.close()
		_udp = null

func _process(_dt: float) -> void:
	var now := _now()
	web.poll()
	if _leave_at > 0.0:
		if now > _leave_at:
			_drop()
		return
	if online:
		_poll_online(now)
	_poll_bt(now)
	if _mode == "retry":
		if now > _retry_until:
			_retry_until = 0.0
			_fail("Die Verbindung ließ sich nicht wiederherstellen.")
		elif now > _next_try and _by_web:
			_mode = "frage"
			_until = now + 8.0
		elif now > _next_try and online:
			_enter_room()
		elif now > _next_try and last_ip != "":
			join(last_ip)
		return
	if _mode == "join" and not active and now > _until and _others.size() > 0:
		join_any(_others)
		return
	if _mode == "join" and not active and now > _until:
		_fail("Der Gastgeber antwortet nicht." if online else "Kein Spiel unter dieser Adresse gefunden.")
	if _mode == "bt" and now > _until:
		_fail("Kein Spiel gefunden. Liegen die Handys nah beieinander und ist Bluetooth an?")
	if _udp == null:
		return
	if _mode == "search":
		if now > _until:
			_until = now + 20.0   # weitersuchen, nur einen Hinweis geben
			hint.emit("Noch kein Spiel gefunden, ich suche weiter. Beide brauchen dasselbe WLAN, einen Hotspot oder Bluetooth.")
		if no_lan:
			return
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

## Inhalt eines QR-Codes: gleichzeitig Bluetooth mit Kennung und die WLAN-Adressen
func join_code(id: int, ips: PackedStringArray) -> void:
	close()
	bt_id = id
	last_ip = ""
	_seek_bt("scan")
	# Ohne eigenes WLAN gleich nur Bluetooth, sofern das hier überhaupt geht
	if ips.is_empty() or (local_ips().is_empty() and bt.ready() != BtLink.NO):
		_mode = "bt"
		_until = _now() + 25.0
	else:
		join_any(ips)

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
	_heard = _now()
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
	# Online kann das Trennen selbst verloren gehen, dann nicht auf den Zeitablauf warten
	if online:
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			if active and _bye_seen:
				_on_lost())
	_bye_seen = true

@rpc("any_peer", "call_remote", "unreliable")
func _beat() -> void:
	_heard = _now()
